import Foundation
import Network

/// Sends OSC messages to AbletonOSC (port 11000 on the Mac) and listens
/// for replies on port 11001.
///
/// All socket state is confined to `queue`; the public API is safe to call
/// from any thread. Callbacks fire on `queue`.
final class OSCClient {
    /// Network-level health of the send socket. `.waiting` means there is no
    /// viable route to the Mac (different Wi-Fi, Mac asleep, bad hostname) —
    /// distinct from "route is fine but AbletonOSC never replies", which is
    /// what the reply-timeout in LiveController detects.
    enum SocketState {
        case ready, waiting, failed
    }

    private var connection: NWConnection?
    private var listener: NWListener?
    private var replyConnections: [NWConnection] = []
    private let queue = DispatchQueue(label: "osc.client")
    private var host: String?

    var onMessage: ((OSCMessage) -> Void)?
    var onSocketState: ((SocketState) -> Void)?

    static let sendPort: UInt16 = 11000
    static let receivePort: UInt16 = 11001

    func connect(host: String) {
        queue.async {
            self.teardown()
            self.host = host
            self.openConnection()
            self.startListener()
        }
    }

    func disconnect() {
        queue.async {
            self.teardown()
            self.host = nil
        }
    }

    func send(_ address: String, _ args: [OSCValue] = []) {
        let data = OSCMessage(address, args).encode()
        queue.async {
            self.connection?.send(content: data, completion: .contentProcessed { _ in })
        }
    }

    // MARK: - Socket lifecycle (all on `queue`)
    // Staleness is identity-based: every handler checks that its socket is
    // still the current one, so callbacks from a torn-down or replaced
    // socket can't act on the live one.

    private func teardown() {
        connection?.cancel()
        connection = nil
        listener?.cancel()
        listener = nil
        replyConnections.forEach { $0.cancel() }
        replyConnections.removeAll()
    }

    private func openConnection() {
        guard let host else { return }
        connection?.cancel()
        let endpoint = NWEndpoint.hostPort(
            host: NWEndpoint.Host(host),
            port: NWEndpoint.Port(rawValue: Self.sendPort)!
        )
        // AbletonOSC binds IPv4 only; without this, .local hostnames can
        // resolve to IPv6 first and messages silently go nowhere.
        let params = NWParameters.udp
        if let ip = params.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options {
            ip.version = .v4
        }
        let conn = NWConnection(to: endpoint, using: params)
        conn.stateUpdateHandler = { [weak self, weak conn] state in
            guard let self, let conn, conn === self.connection else { return }
            switch state {
            case .ready:
                self.onSocketState?(.ready)
            case .waiting:
                // NWConnection keeps retrying by itself as the path changes;
                // just report it so Setup can point at the network.
                self.onSocketState?(.waiting)
            case .failed:
                // A failed UDP socket never recovers on its own — rebuild it
                // after a short backoff.
                self.onSocketState?(.failed)
                self.queue.asyncAfter(deadline: .now() + 2) { [weak self, weak conn] in
                    guard let self, let conn, conn === self.connection else { return }
                    self.openConnection()
                }
            default:
                break
            }
        }
        connection = conn
        conn.start(queue: queue)
    }

    private func startListener() {
        let params = NWParameters.udp
        params.allowLocalEndpointReuse = true
        guard let listener = try? NWListener(
            using: params,
            on: NWEndpoint.Port(rawValue: Self.receivePort)!
        ) else { return }
        self.listener = listener
        listener.newConnectionHandler = { [weak self] conn in
            guard let self else { return }
            self.replyConnections.append(conn)
            conn.start(queue: self.queue)
            self.receive(on: conn)
        }
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            guard let self, let listener, listener === self.listener else { return }
            // Port 11001 taken (another app instance) or transient failure:
            // retry so replies resume once the port frees up.
            if case .failed = state {
                self.queue.asyncAfter(deadline: .now() + 2) { [weak self, weak listener] in
                    guard let self, let listener, listener === self.listener else { return }
                    listener.cancel()
                    self.startListener()
                }
            }
        }
        listener.start(queue: queue)
    }

    private func receive(on conn: NWConnection) {
        conn.receiveMessage { [weak self] data, _, _, error in
            guard let self else { return }
            if let data, !data.isEmpty {
                for message in OSCMessage.decode(data) {
                    self.onMessage?(message)
                }
            }
            if error == nil {
                self.receive(on: conn)
            } else {
                conn.cancel()
                self.replyConnections.removeAll { $0 === conn }
            }
        }
    }
}
