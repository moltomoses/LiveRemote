import SwiftUI

struct ContentView: View {
    @Environment(LiveController.self) private var live
    @State private var selectedTab =
        Int(ProcessInfo.processInfo.environment["START_TAB"] ?? "0") ?? 0
    /// First launch opens the setup assistant instead of silent pads.
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @State private var showOnboarding = false

    var body: some View {
        VStack(spacing: 0) {
            TransportBar(activeTab: selectedTab)
            Divider()
            // Hardware tab strip replaces the system tab bar: a chassis
            // rack row between the transport and the page.
            HardwareTabStrip(selection: $selectedTab,
                             items: ["Pads", "Keys", "Seq", "Session", "Mixer", "Perf", "Cmds"])
                .padding(.vertical, 6)
            // Hand-rolled pager, not TabView: UIKit caps a tab bar at five
            // items on iPhone and exiles the sixth into a "More" navigation
            // controller — floating back button and all — even with the bar
            // hidden. A ZStack keeps every page mounted (so per-tab @State
            // survives switching, like TabView) with only the selected one
            // visible and hit-testable. Each page carries its own gradient —
            // a different glow anchor per tab makes the backdrop appear to
            // shift as you move through the app.
            // A ZStack sizes itself to the UNION of its children, so one
            // over-wide page would inflate every page's GeometryReader
            // (TabView hard-clamped pages to its own size). Propose each
            // page the exact container size to restore that isolation.
            GeometryReader { geo in
                ZStack {
                    page(0) { PadsView() }
                    page(1) { KeysView() }
                    page(2) { SequencerView() }
                    page(3) { SessionView() }
                    page(4) { MixerView() }
                    page(5) { PerformView() }
                    page(6) { CommandsView() }
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Brushed themes: soft amber bloom over the upper content —
            // the LED wash bleeding onto the chassis (handoff spec draws
            // it above content, hit-transparent).
            .overlay {
                if ThemeStore.shared.current.texture == .brushed {
                    GeometryReader { geo in
                        RadialGradient(
                            stops: [
                                .init(color: Color.wvuGold.opacity(0.10), location: 0),
                                .init(color: .clear, location: 0.58),
                            ],
                            center: UnitPoint(x: 0.5, y: 0.34),
                            startRadius: 0,
                            endRadius: max(geo.size.width, geo.size.height) * 0.7)
                    }
                    .allowsHitTesting(false)
                }
            }
            // Dropout pill: only once a session has synced (tracks exist) —
            // before that, the empty states carry the message. Overlaid, not
            // inserted, so the layout never shifts mid-performance.
            .overlay(alignment: .top) {
                if !live.isConnected && !live.tracks.isEmpty {
                    ReconnectingPill()
                        .padding(.top, 10)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.snappy, value: live.isConnected)
        }
        .background(Color.wvuNavy)
        // Theme-driven: light palettes flip the whole color scheme
        .preferredColorScheme(ThemeStore.shared.current.isLight ? .light : .dark)
        .tint(.wvuGold)
        .onAppear {
            if !hasCompletedOnboarding { showOnboarding = true }
        }
        .fullScreenCover(isPresented: $showOnboarding) {
            OnboardingView()
        }
    }

    @ViewBuilder
    private func page<Content: View>(_ index: Int,
                                     @ViewBuilder content: () -> Content) -> some View {
        content()
            .background(WVUBackground(tab: index))
            .opacity(selectedTab == index ? 1 : 0)
            .allowsHitTesting(selectedTab == index)
            .accessibilityHidden(selectedTab != index)
    }
}

/// Compact LED chip naming the resolved selected track — the destination
/// everything the play surfaces send lands on. Colored swatch = the
/// track's Live color; tap for a track menu. Shared by Pads, Keys, Seq.
struct SelectedTrackBadge: View {
    @Environment(LiveController.self) private var live

    var body: some View {
        let resolved = live.resolvedSelectedTrack
        let track = live.tracks.first(where: { $0.id == resolved })
        Menu {
            ForEach(live.tracks) { t in
                Button {
                    Haptics.tick()
                    if live.selectedTrack != t.id {
                        live.selectTrack(t.id)
                    }
                } label: {
                    if t.id == resolved {
                        Label(name(t), systemImage: "checkmark")
                    } else {
                        Text(name(t))
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(track?.color ?? Color.gray.opacity(0.4))
                    .frame(width: 8, height: 8)
                LEDText(track.map { name($0).uppercased() } ?? "NO TRACK",
                        size: 11, weight: .bold, dim: track == nil)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 9)
            .frame(height: 32)
            .frame(maxWidth: 170)
            .background(LEDWell(corner: 6))
        }
        .buttonStyle(.plain)
        .helpTap(.trackBadge)
    }

    private func name(_ t: TrackState) -> String {
        t.name.isEmpty ? "Track \(t.id + 1)" : t.name
    }
}
