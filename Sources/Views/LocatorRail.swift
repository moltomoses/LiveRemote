import SwiftUI

extension HelpInfo {
    static let locatorRail = HelpInfo(
        title: "Locator Rail",
        tap: "Every arrangement locator by name — the lit one is where the playhead is. Tap a name to jump there. Add or delete locators from the next-locator key's hold menu.")
}

/// The transport bridge's locator rail: every arrangement locator by name
/// in one LED-well strip, tap to jump. The current section (the last
/// locator at or before the playhead) glows full ink and auto-centers when
/// it changes. Names never wrap — when they overflow the rail scrolls
/// behind 12 pt edge fades.
struct LocatorRail: View {
    @Environment(LiveController.self) private var live
    /// Send gate carried over from the ribbon's scrub throttle: rapid taps
    /// across names would machine-gun playback restarts while Live plays.
    @State private var lastSend = Date.distantPast

    /// The locator the playhead is inside: last cue at/before the beat.
    private var currentID: Int? {
        live.cuePoints.last { $0.time <= Float(live.currentBeat) }?.id
    }

    var body: some View {
        Group {
            if live.cuePoints.isEmpty {
                // The empty rail stays on the bar — it teaches the feature.
                // Scale, never wrap: the squeezed 11"-portrait rail is
                // narrower than the label at full size.
                Text("NO LOCATORS")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .tracking(0.4)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(Color.wvuGoldDimLED)
                    .padding(.horizontal, 4)
                    .frame(maxWidth: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 2) {
                            ForEach(live.cuePoints) { cue in
                                railName(cue, current: cue.id == currentID)
                            }
                        }
                        .padding(.horizontal, 8)
                        .frame(minHeight: 40)
                    }
                    .mask {
                        HStack(spacing: 0) {
                            LinearGradient(colors: [.clear, .black],
                                           startPoint: .leading, endPoint: .trailing)
                                .frame(width: 12)
                            Color.black
                            LinearGradient(colors: [.black, .clear],
                                           startPoint: .leading, endPoint: .trailing)
                                .frame(width: 12)
                        }
                    }
                    .onChange(of: currentID) { _, id in
                        guard let id else { return }
                        withAnimation(.easeInOut(duration: 0.25)) {
                            proxy.scrollTo(id, anchor: .center)
                        }
                    }
                    .onAppear {
                        if let id = currentID { proxy.scrollTo(id, anchor: .center) }
                    }
                }
            }
        }
        .frame(height: 40)
        .background(LEDWell(corner: 8))
        .helpTap(.locatorRail)
    }

    private func railName(_ cue: LiveController.CuePoint, current: Bool) -> some View {
        Button {
            let now = Date()
            guard now.timeIntervalSince(lastSend) > 0.08 else { return }
            lastSend = now
            Haptics.tick()
            live.setSongPosition(cue.time)
        } label: {
            Text(cue.name.uppercased())
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(current ? Color.wvuLEDInk : Color.wvuGoldDimLED)
                .shadow(color: current ? Color.wvuLEDInk.opacity(0.8) : .clear,
                        radius: current ? 5 : 0)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .overlay {
                    if current {
                        RoundedRectangle(cornerRadius: 5)
                            .strokeBorder(Color.wvuLEDInk.opacity(0.45), lineWidth: 1)
                    }
                }
        }
        .buttonStyle(.plain)
        .id(cue.id)
    }
}
