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

    // MARK: Hardware input state

    /// Local MIDI inputs (USB / Bluetooth controllers) currently feeding us.
    var inputSources: [String] = []
    /// Notes a hardware controller is holding right now (post-mapping) —
    /// Pads and Keys read this to light the matching on-screen control.
    var externallyActive: Set<Int> = []
    /// Count of learned pad remaps (Settings badge; the map stays private).
    var padMapCount = 0
    /// Count of controller notes bound to chord pads (Settings badge).
    var chordTriggerCount = 0
    /// The Pads tab parks its MIDI Learn sink here while a pad is armed;
    /// called on the main thread with each note-on's RAW controller note.
    var learnCapture: ((Int) -> Void)?
    /// The Keys tab's chord-trigger Learn sink. While this is non-nil the
    /// incoming note binds instead of playing — otherwise arming a pad on a
    /// key that already triggers a chord would fire that chord at you.
    /// Not observed: the receive thread reads the mirrored flag below, and
    /// SwiftUI has no reason to re-render when a closure is parked here.
    @ObservationIgnored var chordLearnCapture: ((Int) -> Void)? {
        didSet {
            mapLock.lock()
            chordLearnArmed = chordLearnCapture != nil
            mapLock.unlock()
        }
    }
    /// Master switch for hardware input (persisted). Sources stay connected
    /// while off — events are just dropped — so re-enabling is instant.
    var inputEnabled = UserDefaults.standard.object(forKey: "midiInputEnabled") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(inputEnabled, forKey: "midiInputEnabled")
            if !inputEnabled { externallyActive.removeAll() }
        }
    }

    // MARK: Output channel routing

    /// Per-track MIDI channel designations (0-based), keyed by the track's
    /// index in Live. Set from the mixer strips; persisted. Main-thread
    /// only — the play paths read the resolved mirror below instead.
    private var trackChannelStorage: [Int: UInt8] = [:]
    /// The designated channel for the currently selected track, resolved
    /// ahead of time so the play paths (main thread, sequencer/arp queues,
    /// CoreMIDI's receive thread) just read it under `mapLock`. nil = no
    /// designation: app controls send on channel 1 and hardware input
    /// passes through on the controller's own channel.
    @ObservationIgnored private var designatedChannelStorage: UInt8?
    /// The channel notes currently go out on (1-based, for UI badges);
    /// nil = the selected track has no designation.
    var currentChannel: Int?
    /// The resolved selected track — LiveRemoteApp mirrors
    /// LiveController.resolvedSelectedTrack here so the engine follows
    /// selection without a reference back into the controller.
    var activeTrack: Int = -1 {
        didSet { if activeTrack != oldValue { recomputeChannel() } }
    }

    private var inPort = MIDIPortRef()
    private var connectedSourceIDs: Set<MIDIUniqueID> = []
    /// Guards padMapStorage and the chord-trigger tables: written on the main
    /// thread (learn / reset / bank edits), read per-event on CoreMIDI's
    /// receive thread.
    private let mapLock = NSLock()
    private var padMapStorage: [UInt8: UInt8] = [:]

    /// Controller note → chord pad slot (0..<ChordBank.slots).
    private var chordTriggerStorage: [UInt8: Int] = [:]
    /// Slot → the notes it fires. Cached from the chord bank so the receive
    /// thread never decodes UserDefaults in the play path.
    private var chordNotesStorage: [Int: [UInt8]] = [:]
    /// What each held trigger actually sounded, and on which channel. The
    /// note-off releases THIS, not the current bank contents — editing a
    /// chord (or switching the designated channel) mid-hold would otherwise
    /// strand whatever the press sounded.
    private var heldChordNotes: [UInt8: (channel: UInt8, notes: [UInt8])] = [:]
    /// How many held triggers are sounding each note. Two chords sharing a
    /// note must not cut each other off when the first one is released.
    private var chordNoteRefs: [UInt8: Int] = [:]

    init() {
        mach_timebase_info(&timebase)
        MIDIClientCreateWithBlock("LiveRemote" as CFString, &client) { [weak self] _ in
            self?.refreshConnections()
            self?.rescanInputSources()   // controllers plugged / unplugged
        }
        MIDIOutputPortCreate(client, "LiveRemote Out" as CFString, &outPort)
        padMapStorage = Self.loadPadMap()
        padMapCount = padMapStorage.count
        chordTriggerStorage = Self.loadChordTriggers()
        chordTriggerCount = chordTriggerStorage.count
        trackChannelStorage = Self.loadTrackChannels()
        cacheChordNotes(ChordBank.load())
        // Input port for hardware controllers. Protocol 1.0 to match the out
        // port — the UMP words parse the same in both directions.
        MIDIInputPortCreateWithProtocol(client, "LiveRemote In" as CFString, ._1_0, &inPort) { [weak self] eventList, _ in
            self?.receive(eventList)
        }

        let session = MIDINetworkSession.default()
        session.isEnabled = true
        session.connectionPolicy = .anyone

        startBrowsing()
        refreshConnections()
        rescanInputSources()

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

    /// The channel a send goes out on when the caller didn't pick one:
    /// the selected track's mixer designation, else channel 1.
    private var resolvedChannel: UInt8 {
        mapLock.lock(); defer { mapLock.unlock() }
        return designatedChannelStorage ?? 0
    }

    func noteOn(_ note: UInt8, velocity: UInt8, channel: UInt8? = nil) {
        let ch = channel ?? resolvedChannel
        sendChannelVoice(status: 0x90 | (ch & 0x0F), data1: note, data2: velocity)
    }

    /// `at` is a CoreMIDI host timestamp (mach ticks); 0 means deliver now.
    /// A future timestamp lets RTP-MIDI schedule the off on the receiver,
    /// absorbing Wi-Fi delivery jitter.
    func noteOff(_ note: UInt8, channel: UInt8? = nil, at hostTime: MIDITimeStamp = 0) {
        let ch = channel ?? resolvedChannel
        sendChannelVoice(status: 0x80 | (ch & 0x0F), data1: note, data2: 0, at: hostTime)
    }

    /// Sends several note-ons in a single packet so simultaneous hits (a
    /// drum step's kick+snare+hat, or a chord) leave together with no
    /// per-packet skew. `at` is a host timestamp (0 = now); a future value
    /// schedules precise playback regardless of arrival jitter.
    func noteOnBatch(_ notes: [(note: UInt8, velocity: UInt8)], channel: UInt8? = nil,
                     at hostTime: MIDITimeStamp = 0) {
        guard !notes.isEmpty else { return }
        let status = 0x90 | ((channel ?? resolvedChannel) & 0x0F)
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

    func controlChange(_ controller: UInt8, value: UInt8, channel: UInt8? = nil) {
        let ch = channel ?? resolvedChannel
        sendChannelVoice(status: 0xB0 | (ch & 0x0F), data1: controller, data2: value)
    }

    /// MIDI panic: silence anything still sounding on every channel
    /// (All Sound Off cuts tails immediately, All Notes Off releases
    /// anything a synth is still holding).
    func panic() {
        // Anything a chord trigger was holding is about to be silenced by the
        // All-Notes-Off below; drop the bookkeeping too or the refcounts stay
        // stuck and the next press of those triggers sounds nothing.
        mapLock.lock()
        heldChordNotes.removeAll()
        chordNoteRefs.removeAll()
        mapLock.unlock()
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

    // MARK: - Mixer channel designation

    /// The designated channel for a track (1-based for display); nil = none.
    func channel(forTrack track: Int) -> Int? {
        mapLock.lock(); defer { mapLock.unlock() }
        return trackChannelStorage[track].map { Int($0) + 1 }
    }

    /// Designates the MIDI channel (1-based; nil clears) that notes target
    /// while `track` is the selected track.
    func setChannel(_ channel: Int?, forTrack track: Int) {
        mapLock.lock()
        if let channel, (1...16).contains(channel) {
            trackChannelStorage[track] = UInt8(channel - 1)
        } else {
            trackChannelStorage.removeValue(forKey: track)
        }
        let store = trackChannelStorage
        mapLock.unlock()
        Self.saveTrackChannels(store)
        recomputeChannel()
    }

    /// Re-resolves the outgoing channel from the selected track's
    /// designation. Anything still held across the switch gets an All Notes
    /// Off where it's actually ringing — its note-off would otherwise go
    /// out on the new channel and strand the note.
    private func recomputeChannel() {
        mapLock.lock()
        let old = designatedChannelStorage
        let designated = trackChannelStorage[activeTrack]
        designatedChannelStorage = designated
        mapLock.unlock()
        currentChannel = designated.map { Int($0) + 1 }
        guard old != designated else { return }
        if let old {
            // Everything (app controls + retargeted hardware) went out on
            // the old designation — one All Notes Off covers it.
            controlChange(123, value: 0, channel: old)
        } else {
            // Passthrough mode: app notes went to channel 1, but hardware
            // notes kept the controller's own channel — sweep them all.
            for channel: UInt8 in 0..<16 {
                controlChange(123, value: 0, channel: channel)
            }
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

    // MARK: - Hardware input (USB / Bluetooth controllers)

    /// Connects every local MIDI source to the input port — hardware only:
    /// the network session's source is the Mac itself, and listening to it
    /// would loop our own notes (and Live's echo) straight back out.
    func rescanInputSources() {
        guard inPort != 0 else { return }
        let networkSource = MIDINetworkSession.default().sourceEndpoint()
        var names: [String] = []
        var seen: Set<MIDIUniqueID> = []
        for i in 0..<MIDIGetNumberOfSources() {
            let source = MIDIGetSource(i)
            guard source != 0, source != networkSource else { continue }
            var uid: MIDIUniqueID = 0
            MIDIObjectGetIntegerProperty(source, kMIDIPropertyUniqueID, &uid)
            seen.insert(uid)
            if !connectedSourceIDs.contains(uid) {
                MIDIPortConnectSource(inPort, source, nil)
            }
            names.append(Self.displayName(of: source))
        }
        connectedSourceIDs = seen
        let list = names.sorted()
        DispatchQueue.main.async {
            if self.inputSources != list {
                self.inputSources = list
                // A vanished controller can't send its note-offs.
                self.externallyActive.removeAll()
            }
        }
    }

    private static func displayName(of endpoint: MIDIEndpointRef) -> String {
        var name: Unmanaged<CFString>?
        MIDIObjectGetStringProperty(endpoint, kMIDIPropertyDisplayName, &name)
        return name?.takeRetainedValue() as String? ?? "MIDI Controller"
    }

    /// Runs on CoreMIDI's receive thread. Notes are remapped and forwarded
    /// to the Mac right here — no main-thread hop in the play path.
    private func receive(_ eventList: UnsafePointer<MIDIEventList>) {
        guard inputEnabled else { return }
        for packet in eventList.unsafeSequence() {
            let wordCount = Int(packet.pointee.wordCount)
            withUnsafeBytes(of: packet.pointee.words) { raw in
                let words = raw.bindMemory(to: UInt32.self)
                for i in 0..<min(wordCount, words.count) {
                    handleInputWord(words[i])
                }
            }
        }
    }

    /// The channel hardware input is forwarded on: the mixer designation
    /// when one is active, else the controller's own channel untouched.
    private func forwardChannel(_ incoming: UInt8) -> UInt8 {
        mapLock.lock(); defer { mapLock.unlock() }
        return designatedChannelStorage ?? incoming
    }

    private func handleInputWord(_ word: UInt32) {
        // UMP message type 2: MIDI 1.0 channel voice — everything a
        // controller sends that matters. Clock and active sensing drop here.
        guard word >> 28 == 0x2 else { return }
        let status = UInt8((word >> 16) & 0xFF)
        let data1 = UInt8((word >> 8) & 0x7F)
        let data2 = UInt8(word & 0x7F)
        // Retarget everything at the designated channel (when the mixer set
        // one) so a hardware controller plays the same instrument as the
        // on-screen keys, whatever channel it transmits on.
        let outStatus = (status & 0xF0) | forwardChannel(status & 0x0F)
        switch status & 0xF0 {
        case 0x90 where data2 > 0:
            // Binding a chord trigger swallows the strike outright — no note
            // through to Live, no chord fired.
            if chordLearnIsArmed {
                DispatchQueue.main.async { self.chordLearnCapture?(Int(data1)) }
                return
            }
            if let notes = fireChordTrigger(data1, channel: outStatus & 0x0F, velocity: data2) {
                // The trigger note itself never reaches Live — you'd hear the
                // key underneath the chord.
                DispatchQueue.main.async {
                    for n in notes { self.externallyActive.insert(Int(n)) }
                }
                return
            }
            let note = mapped(data1)
            sendChannelVoice(status: outStatus, data1: note, data2: data2)
            DispatchQueue.main.async {
                self.externallyActive.insert(Int(note))
                self.learnCapture?(Int(data1))
            }
        case 0x80, 0x90:   // note off (including 0x90 at velocity 0)
            if chordLearnIsArmed { return }
            if let released = releaseChordTrigger(data1) {
                DispatchQueue.main.async {
                    for n in released { self.externallyActive.remove(Int(n)) }
                }
                return
            }
            let note = mapped(data1)
            sendChannelVoice(status: outStatus, data1: note, data2: data2)
            DispatchQueue.main.async { self.externallyActive.remove(Int(note)) }
        default:
            // CC (sustain, mod), pitch bend, aftertouch, program — through
            // unchanged apart from the channel retarget, so a keyboard
            // controller's expression all reaches Live.
            sendChannelVoice(status: outStatus, data1: data1, data2: data2)
        }
    }

    // MARK: Pad mapping (MIDI Learn)

    private func mapped(_ note: UInt8) -> UInt8 {
        mapLock.lock(); defer { mapLock.unlock() }
        return padMapStorage[note] ?? note
    }

    /// Binds a controller note to an on-screen pad. Identity bindings are
    /// dropped rather than stored, so the count reflects real remaps.
    func assignPad(controller: Int, to pad: Int) {
        guard (0...127).contains(controller), (0...127).contains(pad) else { return }
        mapLock.lock()
        if controller == pad {
            padMapStorage.removeValue(forKey: UInt8(controller))
        } else {
            padMapStorage[UInt8(controller)] = UInt8(pad)
        }
        let store = padMapStorage
        mapLock.unlock()
        padMapCount = store.count
        Self.savePadMap(store)
    }

    func resetPadMap() {
        mapLock.lock()
        padMapStorage.removeAll()
        mapLock.unlock()
        padMapCount = 0
        Self.savePadMap([:])
    }

    // MARK: Chord triggers

    /// Mirrors `chordLearnCapture != nil` under `mapLock` so the receive
    /// thread never touches an @Observable property.
    private var chordLearnArmed = false

    private var chordLearnIsArmed: Bool {
        mapLock.lock(); defer { mapLock.unlock() }
        return chordLearnArmed
    }

    /// Sounds the chord bound to `note`, if any, and returns what it played.
    /// nil means the note isn't a trigger and should take the normal path.
    private func fireChordTrigger(_ note: UInt8, channel: UInt8, velocity: UInt8) -> [UInt8]? {
        mapLock.lock()
        guard let slot = chordTriggerStorage[note],
              let notes = chordNotesStorage[slot], !notes.isEmpty else {
            mapLock.unlock()
            return nil
        }
        // A re-press without an intervening note-off (a stuck controller, or
        // a re-send after a dropped packet) would otherwise leak refcounts
        // and strand the chord on forever.
        let stale = heldChordNotes[note]
        var toRelease: [UInt8] = []
        if let stale {
            for n in stale.notes {
                let remaining = (chordNoteRefs[n] ?? 1) - 1
                if remaining <= 0 {
                    chordNoteRefs.removeValue(forKey: n)
                    toRelease.append(n)
                } else {
                    chordNoteRefs[n] = remaining
                }
            }
        }
        var toSound: [(note: UInt8, velocity: UInt8)] = []
        for n in notes {
            let refs = chordNoteRefs[n] ?? 0
            chordNoteRefs[n] = refs + 1
            // Already sounding under another held trigger — leave it ringing
            // rather than re-attacking and risking a note-off race.
            if refs == 0 { toSound.append((note: n, velocity: velocity)) }
        }
        heldChordNotes[note] = (channel: channel, notes: notes)
        mapLock.unlock()

        for n in toRelease where !notes.contains(n) {
            noteOff(n, channel: stale?.channel ?? channel)
        }
        noteOnBatch(toSound, channel: channel)
        return notes
    }

    /// Releases whatever `note`'s press sounded, on the channel it sounded
    /// on. Returns nil if it wasn't holding a chord.
    private func releaseChordTrigger(_ note: UInt8) -> [UInt8]? {
        mapLock.lock()
        guard let held = heldChordNotes.removeValue(forKey: note) else {
            // Still swallow the note-off if this key is a bound trigger —
            // a trigger note must never leak through to Live.
            let isTrigger = chordTriggerStorage[note] != nil
            mapLock.unlock()
            return isTrigger ? [] : nil
        }
        var toRelease: [UInt8] = []
        for n in held.notes {
            let remaining = (chordNoteRefs[n] ?? 1) - 1
            if remaining <= 0 {
                chordNoteRefs.removeValue(forKey: n)
                toRelease.append(n)
            } else {
                chordNoteRefs[n] = remaining
            }
        }
        mapLock.unlock()
        for n in toRelease { noteOff(n, channel: held.channel) }
        return held.notes
    }

    /// Binds a controller note to a chord pad. `slot` nil clears the binding.
    func assignChordTrigger(controller: Int, to slot: Int?) {
        guard (0...127).contains(controller) else { return }
        mapLock.lock()
        if let slot, (0..<ChordBank.slots).contains(slot) {
            chordTriggerStorage[UInt8(controller)] = slot
        } else {
            chordTriggerStorage.removeValue(forKey: UInt8(controller))
        }
        let store = chordTriggerStorage
        mapLock.unlock()
        chordTriggerCount = store.count
        Self.saveChordTriggers(store)
    }

    /// Drops every binding pointing at `slot` — used when a pad is cleared.
    func clearChordTriggers(forSlot slot: Int) {
        mapLock.lock()
        chordTriggerStorage = chordTriggerStorage.filter { $0.value != slot }
        let store = chordTriggerStorage
        mapLock.unlock()
        chordTriggerCount = store.count
        Self.saveChordTriggers(store)
    }

    func resetChordTriggers() {
        mapLock.lock()
        chordTriggerStorage.removeAll()
        mapLock.unlock()
        chordTriggerCount = 0
        Self.saveChordTriggers([:])
    }

    /// The controller note bound to a pad, for the pad's corner badge.
    func triggerNote(forChordSlot slot: Int) -> Int? {
        mapLock.lock(); defer { mapLock.unlock() }
        return chordTriggerStorage.first { $0.value == slot }.map { Int($0.key) }
    }

    /// Re-caches the notes each slot fires. Call after any edit to the bank —
    /// the receive thread reads this cache, never UserDefaults.
    func refreshChordNotes(_ chords: [StoredChord?]) {
        mapLock.lock()
        cacheChordNotesLocked(chords)
        mapLock.unlock()
    }

    private func cacheChordNotes(_ chords: [StoredChord?]) {
        mapLock.lock()
        cacheChordNotesLocked(chords)
        mapLock.unlock()
    }

    private func cacheChordNotesLocked(_ chords: [StoredChord?]) {
        var cache: [Int: [UInt8]] = [:]
        for (i, chord) in chords.enumerated() {
            guard let chord, !chord.notes.isEmpty else { continue }
            cache[i] = chord.notes.filter { (0...127).contains($0) }.map { UInt8($0) }
        }
        chordNotesStorage = cache
    }

    private static func loadChordTriggers() -> [UInt8: Int] {
        guard let dict = UserDefaults.standard.dictionary(forKey: "midiChordTriggers") as? [String: Int] else {
            return [:]
        }
        var out: [UInt8: Int] = [:]
        for (key, slot) in dict {
            guard let note = UInt8(key), (0..<ChordBank.slots).contains(slot) else { continue }
            out[note] = slot
        }
        return out
    }

    private static func saveChordTriggers(_ map: [UInt8: Int]) {
        var dict: [String: Int] = [:]
        for (note, slot) in map { dict[String(note)] = slot }
        UserDefaults.standard.set(dict, forKey: "midiChordTriggers")
    }

    private static func loadTrackChannels() -> [Int: UInt8] {
        guard let dict = UserDefaults.standard.dictionary(forKey: "trackMidiChannels") as? [String: Int] else {
            return [:]
        }
        var out: [Int: UInt8] = [:]
        for (key, channel) in dict {
            // Stored 1-based (human-readable in defaults); used 0-based.
            guard let track = Int(key), (1...16).contains(channel) else { continue }
            out[track] = UInt8(channel - 1)
        }
        return out
    }

    private static func saveTrackChannels(_ map: [Int: UInt8]) {
        var dict: [String: Int] = [:]
        for (track, channel) in map { dict[String(track)] = Int(channel) + 1 }
        UserDefaults.standard.set(dict, forKey: "trackMidiChannels")
    }

    private static func loadPadMap() -> [UInt8: UInt8] {
        guard let dict = UserDefaults.standard.dictionary(forKey: "midiPadMap") as? [String: Int] else { return [:] }
        var map: [UInt8: UInt8] = [:]
        for (key, value) in dict {
            if let controller = UInt8(key), (0...127).contains(value) {
                map[controller] = UInt8(value)
            }
        }
        return map
    }

    private static func savePadMap(_ map: [UInt8: UInt8]) {
        let dict = Dictionary(uniqueKeysWithValues: map.map { (String($0.key), Int($0.value)) })
        UserDefaults.standard.set(dict, forKey: "midiPadMap")
    }
}
