import SwiftUI

extension HelpInfo {
    static let ribbon = HelpInfo(
        title: "Arrangement Ribbon",
        tap: "The song at a glance: named locators, the loop region, and the playhead. Tap to jump — it snaps to a locator when you tap near one, otherwise to the bar.",
        hold: "Drag to scrub the arrangement playhead.")
}

/// The transport bridge's song overview: an inset LED strip showing named
/// locator ticks, the arrangement loop region, and a glowing playhead.
/// Tap to jump (locator-snapped within 12 pt, else bar-quantized), drag to
/// scrub. Position granularity is one beat — the playhead advances with the
/// beat listener, which is exactly the resolution a stage glance needs.
struct ArrangementRibbon: View {
    @Environment(LiveController.self) private var live
    @State private var dragStartX: CGFloat?
    @State private var lastSentBeat = -1
    /// Rate limit on scrub sends: on long songs one pixel spans several
    /// beats, so the per-beat gate alone passes nearly every touch event —
    /// 60–120 seeks/sec machine-guns playback restarts while Live plays.
    @State private var lastScrubSend = Date.distantPast
    /// Domain frozen at first touch. Scrubbing optimistically moves
    /// currentBeat, which feeds endBeats — computing against the live
    /// domain let a hold at the right edge ratchet the position outward
    /// forever (each send grew the domain, which moved the next send).
    @State private var dragDomain: Float?

    /// Ribbon domain in beats: the song's own extent, padded so the
    /// playhead never pins to the right edge; 64-beat floor for fresh sets.
    private var endBeats: Float {
        let lastCue = live.cuePoints.map(\.time).max() ?? 0
        let loopEnd = live.loopStart + live.loopLength
        return max(live.songLength, lastCue + 16, loopEnd + 16,
                   Float(live.currentBeat) + 16, 64)
    }

    private var beatsPerBar: Float {
        4 * Float(live.sigNumerator) / Float(max(live.sigDenominator, 1))
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let end = endBeats
            let toX: (Float) -> CGFloat = { CGFloat($0 / end) * w }

            ZStack(alignment: .topLeading) {
                // Bar grid: a hairline every 8 bars — enough structure to
                // read distance without turning the strip into a comb.
                Canvas { ctx, size in
                    let step = CGFloat(beatsPerBar * 8 / end) * size.width
                    guard step >= 6 else { return }
                    var x = step
                    while x < size.width {
                        ctx.fill(Path(CGRect(x: x, y: 0, width: 1, height: size.height)),
                                 with: .color(.white.opacity(0.06)))
                        x += step
                    }
                }

                // Arrangement loop region — brighter when the loop is on.
                if live.loopLength > 0 {
                    let x0 = toX(live.loopStart)
                    let x1 = toX(live.loopStart + live.loopLength)
                    Rectangle()
                        .fill(Color.wvuGold.opacity(live.loop ? 0.16 : 0.07))
                        .overlay(alignment: .leading) {
                            Color.wvuGold.opacity(live.loop ? 0.55 : 0.25).frame(width: 1)
                        }
                        .overlay(alignment: .trailing) {
                            Color.wvuGold.opacity(live.loop ? 0.55 : 0.25).frame(width: 1)
                        }
                        .frame(width: max(x1 - x0, 2))
                        .offset(x: x0)
                }

                // Locator ticks + names. Labels skip when they'd overlap the
                // previous one; the tick always draws.
                let labeled = labelPlan(width: w, toX: toX)
                ForEach(live.cuePoints) { cue in
                    Color.wvuGoldBright.opacity(0.45)
                        .frame(width: 1)
                        .offset(x: toX(cue.time))
                }
                ForEach(labeled, id: \.id) { item in
                    Text(item.name.uppercased())
                        .font(.system(size: 8, weight: .semibold, design: .monospaced))
                        .tracking(0.4)
                        .foregroundStyle(Color.wvuGoldBright.opacity(0.75))
                        .lineLimit(1)
                        .offset(x: item.x, y: 2)
                }

                // Playhead — the one hot element on the strip.
                Color.wvuGoldBright
                    .frame(width: 2)
                    .shadow(color: Color.wvuGoldBright.opacity(0.9), radius: 4)
                    .offset(x: toX(Float(live.currentBeat)))
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        if dragStartX == nil {
                            dragStartX = g.location.x
                            dragDomain = end   // freeze for the whole gesture
                        }
                        // A finger is a tap until it travels — don't scrub
                        // (and glitch playback) on what ends as a snap-jump.
                        guard abs(g.location.x - (dragStartX ?? 0)) > 6 else { return }
                        let domain = dragDomain ?? end
                        let beats = Float(max(0, min(g.location.x / max(w, 1), 1))) * domain
                        let now = Date()
                        if Int(beats) != lastSentBeat,
                           now.timeIntervalSince(lastScrubSend) > 0.08 {
                            lastSentBeat = Int(beats)
                            lastScrubSend = now
                            live.setSongPosition(beats)
                        }
                    }
                    .onEnded { g in
                        let domain = dragDomain ?? end
                        let scrubbed = lastSentBeat != -1
                        defer { dragStartX = nil; dragDomain = nil; lastSentBeat = -1; lastScrubSend = .distantPast }
                        // A gesture that scrubbed lands exactly where the
                        // finger lifted (the throttle may have swallowed the
                        // final events) and must not fire a second,
                        // contradictory snap-jump.
                        if scrubbed {
                            let beats = Float(max(0, min(g.location.x / max(w, 1), 1))) * domain
                            live.setSongPosition(beats)
                            return
                        }
                        guard let startX = dragStartX,
                              abs(g.location.x - startX) <= 6 else { return }
                        // Tap: snap to a locator within 12 pt, else the bar.
                        Haptics.tick()
                        if let cue = live.cuePoints.min(by: {
                            abs(toX($0.time) - startX) < abs(toX($1.time) - startX)
                        }), abs(toX(cue.time) - startX) <= 12 {
                            live.jumpToCue(cue.id)
                        } else {
                            let beats = Float(max(0, min(startX / max(w, 1), 1))) * domain
                            let bar = (beats / beatsPerBar).rounded(.down)
                            live.setSongPosition(bar * beatsPerBar)
                        }
                    }
            )
        }
        .frame(height: 26)
        .background(LEDWell(corner: 6))
        .helpTap(.ribbon)
    }

    private struct RibbonLabel {
        let id: Int
        let name: String
        let x: CGFloat
    }

    /// Which cue names fit: greedy left-to-right, monospace width estimate,
    /// dropping any label that would collide with the previous survivor.
    private func labelPlan(width: CGFloat, toX: (Float) -> CGFloat) -> [RibbonLabel] {
        var plan: [RibbonLabel] = []
        var lastEnd: CGFloat = -.infinity
        for cue in live.cuePoints {
            let x = toX(cue.time) + 4
            let estimated = CGFloat(cue.name.count) * 5.2 + 6
            guard x > lastEnd, x + estimated < width else { continue }
            plan.append(RibbonLabel(id: cue.id, name: cue.name, x: x))
            lastEnd = x + estimated
        }
        return plan
    }
}
