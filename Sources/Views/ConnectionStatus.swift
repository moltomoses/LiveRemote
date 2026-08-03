import SwiftUI

/// Live-connection indicator. Two modes:
/// - `pulses: true` (Setup, empty states): green when connected, pulsing
///   orange while searching — an active "looking for Live" affordance.
/// - `pulses: false` (the gear badge): a stationary status LED where only
///   the color matters — green connected, red not.
struct ConnectionDot: View {
    @Environment(LiveController.self) private var live
    var size: CGFloat = 7
    var pulses = true
    @State private var pulsing = false

    private var color: Color {
        live.isConnected ? .green : (pulses ? .orange : .red)
    }

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .opacity(pulses && pulsing ? 0.3 : 1)
            // Keyed on the value, not started once in onAppear: an unrelated
            // un-animated state change (the first reply flipping the color)
            // would cancel a one-shot repeatForever and leave the dot
            // permanently static on the next dropout.
            .animation(pulses && pulsing
                ? .easeInOut(duration: 0.7).repeatForever(autoreverses: true)
                : .easeInOut(duration: 0.2),
                value: pulsing)
            .onAppear { pulsing = pulses && !live.isConnected }
            .onChange(of: live.isConnected) { _, connected in
                pulsing = pulses && !connected
            }
    }
}

/// Floating pill shown over the content when a previously synced session
/// loses Live. Hit-transparent so it never blocks playing.
struct ReconnectingPill: View {
    var body: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text("Reconnecting to Live…")
                .font(.caption.bold())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.orange.opacity(0.5)))
        .allowsHitTesting(false)
    }
}

/// One diagnosis, three data sources: the OSC socket state says whether the
/// Mac is routable, the MIDI session says whether the Mac is actually there,
/// and reply liveness says whether AbletonOSC is running. Their combination
/// pinpoints the fix instead of a generic "not connected".
enum ConnectionDiagnosis {
    @MainActor
    static func hint(live: LiveController, midi: MIDIEngine) -> String {
        if live.host.isEmpty {
            return "Enter your Mac's hostname or IP in Setup (gear icon) to connect. You can find it on the Mac under System Settings → General → Sharing (e.g. “MyMac.local”)."
        }
        if live.socketState == .waiting {
            return "Can't reach “\(live.host)” on the network. Check that this device and the Mac are on the same Wi-Fi and the hostname is right."
        }
        if !midi.connectedHosts.isEmpty {
            return "Your Mac is reachable (MIDI is connected), but AbletonOSC isn't answering. In Live: Settings → Link/Tempo/MIDI → set a Control Surface slot to AbletonOSC — Live updates can quietly reset this. Not installed yet? The download link is in Setup (gear icon)."
        }
        return "Retrying automatically. Make sure the Mac is awake, Ableton Live is running, and AbletonOSC is set as a Control Surface (Live Settings → Link/Tempo/MIDI). First time here? Setup (gear icon) has the install guide."
    }
}

/// Status-aware empty state for the Session and Mixer grids: distinguishes
/// "still looking for Live" (with the pinpointed fix) from "connected to a
/// set with no tracks yet".
struct LiveEmptyState: View {
    @Environment(LiveController.self) private var live
    @Environment(MIDIEngine.self) private var midi
    let title: String
    let icon: String

    var body: some View {
        if live.isConnected {
            ContentUnavailableView {
                Label(title, systemImage: icon)
            } description: {
                Text("Connected to Live — this set has no tracks yet.")
            } actions: {
                Button("Add MIDI Track") {
                    Haptics.tick()
                    live.createMidiTrack()
                }
                .buttonStyle(.borderedProminent)
            }
        } else {
            ContentUnavailableView {
                Label {
                    Text("Looking for Ableton Live…")
                } icon: {
                    ConnectionDot(size: 12)
                }
            } description: {
                Text(ConnectionDiagnosis.hint(live: live, midi: midi))
            }
        }
    }
}
