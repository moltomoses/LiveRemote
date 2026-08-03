import SwiftUI
import Network

/// Wi-Fi/network reachability for the setup assistant — the one signal
/// the connection engines don't already expose.
@Observable
final class NetworkPathObserver {
    var satisfied = true
    @ObservationIgnored private let monitor = NWPathMonitor()

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async { self?.satisfied = path.status == .satisfied }
        }
        monitor.start(queue: DispatchQueue(label: "setup-path"))
    }

    deinit { monitor.cancel() }
}

/// Where a first-run user actually is, derived live from the engines —
/// the roadmapped SetupPhase machine. The checklist rows light up as
/// each condition becomes true; nothing is a static instruction card.
enum SetupPhase {
    case noNetwork          // no Wi-Fi at all
    case needHost           // nothing configured yet
    case dialingMIDI        // host set, network MIDI not connected
    case midiOKOSCSilent    // MIDI up, AbletonOSC not answering
    case connected          // everything green

    @MainActor
    static func current(live: LiveController, midi: MIDIEngine,
                        network: NetworkPathObserver) -> SetupPhase {
        if !network.satisfied { return .noNetwork }
        if live.isConnected { return .connected }
        // Host before MIDI: the natural top-down order does step 1 on the
        // Mac first, auto-connecting MIDI — without this ordering the
        // assistant would never point at the one field OSC can't dial
        // without.
        if live.host.isEmpty { return .needHost }
        if !midi.connectedHosts.isEmpty { return .midiOKOSCSilent }
        return .dialingMIDI
    }

    var headline: String {
        switch self {
        case .noNetwork: return "Connect to Wi-Fi"
        case .needHost: return "Let's find your Mac"
        case .dialingMIDI: return "Looking for your Mac…"
        case .midiOKOSCSilent: return "Almost there — one script"
        case .connected: return "You're connected"
        }
    }

    var subtitle: String {
        switch self {
        case .noNetwork:
            return "This device and your Mac need to be on the same Wi-Fi network."
        case .needHost:
            return "Three one-time steps on the Mac, and this device plays Ableton Live."
        case .dialingMIDI:
            return "If this hangs: check the network session on the Mac (step 2), and allow Local Network access if iOS asks."
        case .midiOKOSCSilent:
            return "MIDI is flowing. Install AbletonOSC below and pick it as a Control Surface in Live, and the lights go green."
        case .connected:
            return "Arm a track in Live and hit the pads. Enjoy."
        }
    }
}

/// First-run setup assistant: a live checklist that walks a new owner
/// from silence to sound. Presented full-screen on first launch, and
/// any time from Settings. Skippable — the app works as a look-around
/// even before the Mac side exists.
struct OnboardingView: View {
    @Environment(LiveController.self) private var live
    @Environment(MIDIEngine.self) private var midi
    @Environment(\.dismiss) private var dismiss
    @AppStorage("hasCompletedOnboarding") private var completed = false
    @State private var network = NetworkPathObserver()
    @State private var hostField = ""

    private var phase: SetupPhase {
        SetupPhase.current(live: live, midi: midi, network: network)
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Identity + live headline
                    VStack(alignment: .leading, spacing: 6) {
                        Text("LIVEREMOTE")
                            .font(.system(size: 13, weight: .heavy, design: .monospaced))
                            .tracking(3)
                            .foregroundStyle(Color.wvuGold)
                        Text(phase.headline)
                            .font(.largeTitle.bold())
                        Text(phase.subtitle)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, 28)

                    setupRow(number: 1,
                             done: !midi.connectedHosts.isEmpty,
                             active: phase == .needHost || phase == .dialingMIDI,
                             title: "Network MIDI on the Mac",
                             detail: "Audio MIDI Setup → Window → Show MIDI Studio → Network. Click + under Sessions, enable Session 1, set \"Who may connect to me\" to Anyone — that setting is required, not optional — then select this device in the Directory and click Connect.")

                    setupRow(number: 2,
                             done: live.isConnected,
                             active: phase == .midiOKOSCSilent,
                             title: "AbletonOSC in Ableton Live",
                             detail: "Download it below, drop the AbletonOSC folder into Music → Ableton → User Library → Remote Scripts, restart Live, and pick AbletonOSC in a Control Surface slot (Settings → Link, Tempo & MIDI). Enable Track for the Network Session 1 input while you're there.") {
                        Link(destination: URL(string: "https://github.com/moltomoses/LiveRemote-AbletonOSC")!) {
                            Label("Get AbletonOSC for LiveRemote", systemImage: "arrow.down.circle")
                                .font(.callout.weight(.semibold))
                        }
                    }

                    // Step 3: the host — a real input, not an instruction
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            statusDot(done: live.isConnected,
                                      active: phase == .needHost)
                            Text("3 · Your Mac's name")
                                .font(.headline)
                        }
                        Text("System Settings → General → Sharing shows it under \"Local hostname\" — something like MyMac.local.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            TextField("MyMac.local", text: $hostField)
                                .textFieldStyle(.roundedBorder)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                                .onSubmit { applyHost() }
                            Button("Connect") { applyHost() }
                                .buttonStyle(.borderedProminent)
                                .disabled(hostField.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }
                    .padding(14)
                    .background(PanelSurface(corner: 12, shadowed: false))

                    if phase == .connected {
                        Label("Connected to Ableton Live", systemImage: "checkmark.circle.fill")
                            .font(.headline)
                            .foregroundStyle(Color.wvuGold)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                }
                .padding(.horizontal, 24)
            }

            // Exit: prominent when done, quiet skip before that
            VStack(spacing: 10) {
                Button {
                    Haptics.tick()
                    completed = true
                    dismiss()
                } label: {
                    Text(phase == .connected ? "Start Playing" : "Skip for Now")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background {
                            if phase == .connected {
                                RoundedRectangle(cornerRadius: 10).fill(Color.wvuGold)
                            } else {
                                KeycapSurface(corner: 10)
                            }
                        }
                        .foregroundStyle(phase == .connected ? Color.black.opacity(0.85)
                                                             : .primary.opacity(0.8))
                }
                .buttonStyle(.plain)
                if phase != .connected {
                    Text("Everything here is repeatable later from Setup (the gear icon).")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
        }
        .background(Color.wvuNavy.ignoresSafeArea())
        // A fullScreenCover is its own presentation and does NOT inherit
        // ContentView's color scheme — without this, a Light-appearance
        // device renders black .primary text on the near-black navy.
        .preferredColorScheme(ThemeStore.shared.current.isLight ? .light : .dark)
        .onAppear { hostField = live.host }
        .interactiveDismissDisabled()
    }

    private func applyHost() {
        // whitespacesAndNewlines, matching SettingsView: a hostname pasted
        // from Terminal arrives with a trailing newline.
        let host = hostField.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty else { return }
        Haptics.tick()
        live.host = host
        live.connect()
        midi.refreshConnections()
    }

    @ViewBuilder
    private func setupRow(number: Int, done: Bool, active: Bool,
                          title: String, detail: String,
                          @ViewBuilder accessory: () -> some View = { EmptyView() }) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                statusDot(done: done, active: active)
                Text("\(number) · \(title)")
                    .font(.headline)
            }
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            accessory()
        }
        .padding(14)
        .background(PanelSurface(corner: 12, shadowed: false))
    }

    private func statusDot(done: Bool, active: Bool) -> some View {
        Circle()
            .fill(done ? Color.green : active ? Color.wvuGold : Color.gray.opacity(0.4))
            .frame(width: 10, height: 10)
            .shadow(color: done ? Color.green.opacity(0.6)
                                : active ? Color.wvuGold.opacity(0.6) : .clear,
                    radius: 4)
    }
}
