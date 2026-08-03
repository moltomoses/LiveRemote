import SwiftUI
import CoreAudioKit

struct SettingsView: View {
    @Environment(LiveController.self) private var live
    @Environment(MIDIEngine.self) private var midi
    @State private var hostField = ""
    @State private var showBluetoothPairing = false
    @State private var showOnboarding = false
    @AppStorage("hapticsEnabled") private var hapticsEnabled = true

    var body: some View {
        @Bindable var live = live
        @Bindable var midi = midi
        Form {
            Section("Theme") {
                ForEach(ThemePalette.all) { palette in
                    Button {
                        ThemeStore.shared.current = palette
                    } label: {
                        HStack(spacing: 12) {
                            HStack(spacing: 4) {
                                ForEach(0..<4, id: \.self) { i in
                                    Circle()
                                        .fill([palette.navy, palette.blue,
                                               palette.surface, palette.gold][i])
                                        .overlay(Circle().strokeBorder(.gray.opacity(0.4), lineWidth: 0.5))
                                        .frame(width: 16, height: 16)
                                }
                            }
                            Text(palette.id)
                                .foregroundStyle(.primary)
                            Spacer()
                            if ThemeStore.shared.current == palette {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(Color.wvuGold)
                            }
                        }
                    }
                }
            }

            Section("Feel") {
                Toggle(isOn: $hapticsEnabled) {
                    Label("Haptic Feedback", systemImage: "hand.tap")
                }
                .tint(Color.wvuGold)
            }

            Section("Ableton Live Connection") {
                HStack {
                    ConnectionDot(size: 10)
                    Text(live.isConnected ? "Connected to Live" : "Looking for Live…")
                    Spacer()
                    Button("Reconnect") {
                        live.host = hostField.trimmingCharacters(in: .whitespacesAndNewlines)
                        live.connect()
                    }
                }
                TextField("Mac hostname or IP", text: $hostField)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onSubmit {
                        live.host = hostField.trimmingCharacters(in: .whitespacesAndNewlines)
                        live.connect()
                    }
                if !live.isConnected {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(ConnectionDiagnosis.hint(live: live, midi: midi))
                            .font(.caption)
                            .foregroundStyle(.orange)
                        if let heard = live.lastHeard {
                            (Text("Last heard from Live ")
                                + Text(heard, style: .relative)
                                + Text(" ago"))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                if !live.lastError.isEmpty {
                    Text(live.lastError)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            Section("MIDI (Pads & Keys)") {
                if midi.connectedHosts.isEmpty {
                    Text("No network MIDI session connected yet")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(midi.connectedHosts, id: \.self) { host in
                        Label(host, systemImage: "pianokeys")
                    }
                }
                if !midi.discoveredHosts.isEmpty {
                    Text("Found nearby: \(midi.discoveredHosts.joined(separator: ", "))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Nothing found nearby — check Settings → Apps → Live Remote → Local Network is on, and that the Mac's Session 1 is enabled in Audio MIDI Setup.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                Button("Reconnect MIDI") {
                    midi.reconnectAll()
                }
                // Where notes go right now: everything retargets to the
                // mixer designation when the selected track has one;
                // otherwise app controls send on channel 1 and hardware
                // input keeps the controller's own channel.
                HStack {
                    Text("Output channel")
                    Spacer()
                    Text(midi.currentChannel.map { "CH \($0) · from Mixer" }
                            ?? "CH 1 · hardware thru")
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Toggle(isOn: $midi.inputEnabled) {
                    Label("Hardware MIDI Input", systemImage: "cable.connector.horizontal")
                }
                .tint(Color.wvuGold)
                if midi.inputSources.isEmpty {
                    Text("No controller detected — plug one in with USB, or pair over Bluetooth below.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(midi.inputSources, id: \.self) { source in
                        Label(source, systemImage: "slider.horizontal.3")
                    }
                }
                Button("Pair Bluetooth MIDI…") { showBluetoothPairing = true }
                if midi.padMapCount > 0 {
                    HStack {
                        Text("Learned pad mappings: \(midi.padMapCount)")
                        Spacer()
                        Button("Reset", role: .destructive) { midi.resetPadMap() }
                    }
                }
                if midi.chordTriggerCount > 0 {
                    HStack {
                        Text("Chord triggers: \(midi.chordTriggerCount)")
                        Spacer()
                        Button("Reset", role: .destructive) { midi.resetChordTriggers() }
                    }
                }
            } header: {
                Text("MIDI Controller Input")
            } footer: {
                Text("Controller notes play straight through to Live — pads default to C1 (36) and up, matching a Live drum rack, and keys are 1:1. If your controller's pads land elsewhere, use LEARN on the Pads tab. LEARN on the Keys tab binds a key to a whole chord pad instead; a bound key stops sending its own note.")
            }

            Section {
                VStack(alignment: .leading, spacing: 10) {
                    SetupStep(number: 1, text: "On your Mac, open Audio MIDI Setup → Window → Show MIDI Studio → Network. Click + under Sessions, enable Session 1, and set \"Who may connect to me\" to Anyone. Your iPhone/iPad appears in the Directory — select it and click Connect.")
                    SetupStep(number: 2, text: "Install the AbletonOSC control surface on your Mac — download it below, drop one folder into Live's Remote Scripts, and follow the two-minute guide. Then in Ableton Live → Settings → Link/Tempo/MIDI set a Control Surface slot to AbletonOSC. In the MIDI Ports list, enable Track for the Network Session 1 input.")
                    SetupStep(number: 3, text: "Arm a track in Live, and play the Pads or Keys here. Use this tab to confirm both dots are green.")
                    Link(destination: URL(string: "https://github.com/moltomoses/LiveRemote-AbletonOSC")!) {
                        Label("Get AbletonOSC for LiveRemote", systemImage: "arrow.down.circle")
                            .font(.callout.weight(.semibold))
                    }
                    .padding(.top, 2)
                }
                .padding(.vertical, 4)
            } header: {
                Text("One-Time Mac Setup")
            } footer: {
                Text("LiveRemote needs its own AbletonOSC build — the stock script connects, but search and fixed-length recording won't work. The download page walks through the install.")
            }

            Section {
                Button("Refresh Everything") {
                    live.connect()
                    midi.refreshConnections()
                }
                Button("Open Setup Assistant") {
                    showOnboarding = true
                }
            } footer: {
                Text("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?") (build \(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"))")
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.wvuNavy)
        .onAppear { hostField = live.host }
        .sheet(isPresented: $showBluetoothPairing) {
            BluetoothMIDIPairingSheet()
        }
        .fullScreenCover(isPresented: $showOnboarding) {
            OnboardingView()
        }
    }
}

/// Apple's stock Bluetooth MIDI pairing table, wrapped for SwiftUI. Pads
/// and keyboards paired here show up as input sources immediately.
private struct BluetoothMIDIPairingSheet: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UINavigationController {
        UINavigationController(rootViewController: CABTMIDICentralViewController())
    }
    func updateUIViewController(_ controller: UINavigationController, context: Context) {}
}

private struct SetupStep: View {
    let number: Int
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(number)")
                .font(.caption.bold())
                .frame(width: 22, height: 22)
                .background(Color.wvuGold)
                .foregroundStyle(.black)
                .clipShape(Circle())
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }
}
