import Foundation
import CoreMIDI
import Network
import Observation

/// Sends MIDI notes to the Mac over Apple Network MIDI (RTP-MIDI).
/// The Mac sees this device as a source on its "Session 1" network session,
/// so Ableton receives notes like any MIDI keyboard.
@Observable
final class MIDIEngine {
    private var client = MIDIClientRef()
    private var outPort = MIDIPortRef()
    private var browser: NWBrowser?
    private var timebase = mach_timebase_info_data_t()

    var discoveredHosts: [String] = []
    var connectedHosts: [String] = []

    init() {
        mach_timebase_info(&timebase)
        MIDIClientCreateWithBlock("LiveRemote" as CFString, &client) { [weak self] _ in
            self?.refreshConnections()
        }
        MIDIOutputPortCreate(client, "LiveRemote Out" as CFString, &outPort)

        let session = MIDINetworkSession.default()
        session.isEnabled = true
        session.connectionPolicy = .anyone

        startBrowsing()
        refreshConnections()

        // MIDI active sensing pulse: keeps the Wi-Fi radio out of power-save.
        // iPad Wi-Fi PSM naps after ~50-100 ms idle and each wake adds a
        // 50-250 ms delivery burst — audible as late/missing sequencer notes.
        // 50 ms traffic holds the radio awake continuously; a dedicated
        // queue keeps the pulse immune to main-thread UI stalls. Receivers
        // ignore 0xFE.
        let timer = DispatchSource.makeTimerSource(
            queue: DispatchQueue(label: "midi.keepalive", qos: .userInteractive))
        timer.schedule(deadline: .now(), repeating: .milliseconds(50), leeway: .milliseconds(10))
        timer.setEventHandler { [weak self] in self?.sendActiveSensing() }
        timer.resume()
        keepAliveTimer = timer
    }

    private var keepAliveTimer: DispatchSourceTimer?

    private func sendActiveSensing() {
        let destination = MIDINetworkSession.default().destinationEndpoint()
        guard destination != 0 else { return }
        var eventList = MIDIEventList()
        let packet = MIDIEventListInit(&eventList, ._1_0)
        // UMP system real-time message: active sensing (0xFE)
        MIDIEventListAdd(&eventList, 1024, packet, 0, 1, [0x10FE_0000])
        MIDISendEventList(outPort, destination, &eventList)
    }

    // MARK: - Sending

    func noteOn(_ note: UInt8, velocity: UInt8, channel: UInt8 = 0) {
        sendChannelVoice(status: 0x90 | (channel & 0x0F), data1: note, data2: velocity)
    }

    /// `at` is a CoreMIDI host timestamp (mach ticks); 0 means deliver now.
    /// A future timestamp lets RTP-MIDI schedule the off on the receiver,
    /// absorbing Wi-Fi delivery jitter.
    func noteOff(_ note: UInt8, channel: UInt8 = 0, at hostTime: MIDITimeStamp = 0) {
        sendChannelVoice(status: 0x80 | (channel & 0x0F), data1: note, data2: 0, at: hostTime)
    }

    /// Sends several note-ons in a single packet so simultaneous hits (a
    /// drum step's kick+snare+hat, or a chord) leave together with no
    /// per-packet skew. `at` is a host timestamp (0 = now); a future value
    /// schedules precise playback regardless of arrival jitter.
    func noteOnBatch(_ notes: [(note: UInt8, velocity: UInt8)], channel: UInt8 = 0,
                     at hostTime: MIDITimeStamp = 0) {
        guard !notes.isEmpty else { return }
        let status = 0x90 | (channel & 0x0F)
        let words = notes.map { n -> UInt32 in
            0x2000_0000
                | (UInt32(status) << 16)
                | (UInt32(n.note) << 8)
                | UInt32(n.velocity)
        }
        sendWords(words, at: hostTime)
    }

    /// Converts a `DispatchTime.uptimeNanoseconds` value into a CoreMIDI host
    /// timestamp (mach_absolute_time ticks) so the sequencer can schedule a
    /// note to play at an exact grid time.
    func hostTime(uptimeNanos ns: UInt64) -> MIDITimeStamp {
        let numer = UInt64(timebase.numer == 0 ? 1 : timebase.numer)
        let denom = UInt64(timebase.denom == 0 ? 1 : timebase.denom)
        return ns * denom / numer
    }

    func controlChange(_ controller: UInt8, value: UInt8, channel: UInt8 = 0) {
        sendChannelVoice(status: 0xB0 | (channel & 0x0F), data1: controller, data2: value)
    }

    /// MIDI panic: silence anything still sounding on every channel
    /// (All Sound Off cuts tails immediately, All Notes Off releases
    /// anything a synth is still holding).
    func panic() {
        for channel: UInt8 in 0..<16 {
            controlChange(120, value: 0, channel: channel)
            controlChange(123, value: 0, channel: channel)
        }
        // The sequencer and arp send note-ons stamped up to 250 ms in the
        // future; any already in flight will sound AFTER an immediate panic
        // (bad on backgrounding — the app is suspended before it could send
        // their offs). Chase with a second panic stamped past the largest
        // lookahead so it lands last on the Mac.
        let chase = hostTime(uptimeNanos: DispatchTime.now().uptimeNanoseconds + 320_000_000)
        for channel: UInt8 in 0..<16 {
            sendChannelVoice(status: 0xB0 | channel, data1: 120, data2: 0, at: chase)
            sendChannelVoice(status: 0xB0 | channel, data1: 123, data2: 0, at: chase)
        }
    }

    private func sendChannelVoice(status: UInt8, data1: UInt8, data2: UInt8,
                                  at hostTime: MIDITimeStamp = 0) {
        // UMP MIDI 1.0 channel voice message (message type 2)
        let word: UInt32 = 0x2000_0000
            | (UInt32(status) << 16)
            | (UInt32(data1) << 8)
            | UInt32(data2)
        sendWords([word], at: hostTime)
    }

    /// Sends a list of pre-built UMP words in one event list / one packet.
    /// `hostTime` 0 = deliver immediately; a future host timestamp schedules
    /// playback on the receiver, which RTP-MIDI honours to absorb jitter.
    private func sendWords(_ words: [UInt32], at hostTime: MIDITimeStamp = 0) {
        let destination = MIDINetworkSession.default().destinationEndpoint()
        guard destination != 0, !words.isEmpty else { return }
        var eventList = MIDIEventList()
        var packet = MIDIEventListInit(&eventList, ._1_0)
        // Each channel-voice message is one 32-bit word; add them all so they
        // ride in a single datagram with no inter-note skew.
        for word in words {
            packet = MIDIEventListAdd(&eventList, 1024, packet, hostTime, 1, [word])
        }
        MIDISendEventList(outPort, destination, &eventList)
    }

    // MARK: - Discovery & connection

    private func startBrowsing() {
        let browser = NWBrowser(
            for: .bonjour(type: "_apple-midi._udp", domain: nil),
            using: .udp
        )
        self.browser = browser
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let names = results.compactMap { result -> String? in
                if case .service(let name, _, _, _) = result.endpoint { return name }
                return nil
            }
            DispatchQueue.main.async {
                guard let self else { return }
                let session = MIDINetworkSession.default()
                print("MIDI browse: \(names); own session '\(session.networkName)' enabled=\(session.isEnabled) port=\(session.networkPort)")
                self.discoveredHosts = names.filter { $0 != session.networkName }.sorted()
                self.autoConnect()
            }
        }
        browser.start(queue: .main)
    }

    private var resolving: Set<String> = []

    private func autoConnect() {
        let alreadyConnected = MIDINetworkSession.default().connections().map { $0.host.name }
        for name in discoveredHosts where !alreadyConnected.contains(name) && !resolving.contains(name) {
            resolveAndConnect(name)
        }
        refreshConnections()
    }

    /// Drops all MIDI connections and redials every discovered host.
    func reconnectAll() {
        let session = MIDINetworkSession.default()
        for connection in session.connections() {
            session.removeConnection(connection)
        }
        resolving.removeAll()
        autoConnect()
    }

    /// Letting CoreMIDI resolve the Bonjour name itself can pick an IPv6
    /// link-local address, which RTP-MIDI fails to dial. Resolve to an
    /// explicit IPv4 address first and connect to that.
    private func resolveAndConnect(_ name: String) {
        resolving.insert(name)
        let endpoint = NWEndpoint.service(
            name: name, type: "_apple-midi._udp", domain: "local.", interface: nil
        )
        let params = NWParameters.udp
        if let ip = params.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options {
            ip.version = .v4
        }
        let conn = NWConnection(to: endpoint, using: params)
        conn.stateUpdateHandler = { [weak self] state in
            print("MIDI resolve [\(name)] state: \(state)")
            switch state {
            case .ready:
                var address: String?
                var port = 5004
                print("MIDI resolve [\(name)] remoteEndpoint: \(String(describing: conn.currentPath?.remoteEndpoint))")
                if case let .hostPort(host, hostPort)? = conn.currentPath?.remoteEndpoint {
                    switch host {
                    // "\(v4)" can include an interface suffix ("%en0") that
                    // CoreMIDI won't parse — strip it.
                    case .ipv4(let v4): address = "\(v4)".components(separatedBy: "%").first
                    case .name(let hostname, _): address = hostname
                    default: break
                    }
                    port = Int(hostPort.rawValue)
                }
                conn.cancel()
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.resolving.remove(name)
                    guard let address else { return }
                    print("MIDI connecting to \(name) at \(address):\(port)")
                    let host = MIDINetworkHost(name: name, address: address, port: port)
                    let added = MIDINetworkSession.default().addConnection(MIDINetworkConnection(host: host))
                    print("MIDI addConnection(\(name)) -> \(added); now: \(MIDINetworkSession.default().connections().map { "\($0.host.name)@\($0.host.address):\($0.host.port)" })")
                    self.refreshConnections()
                }
            case .failed, .cancelled:
                conn.cancel()
                DispatchQueue.main.async { self?.resolving.remove(name) }
            default:
                break
            }
        }
        conn.start(queue: .main)
    }

    func refreshConnections() {
        let session = MIDINetworkSession.default()
        let names = session.connections().map { $0.host.name }
        DispatchQueue.main.async {
            self.connectedHosts = names.sorted()
        }
    }
}
