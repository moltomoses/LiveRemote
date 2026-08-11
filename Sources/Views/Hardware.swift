import SwiftUI

/// The studio-hardware material kit (Carbon design system): machined chassis
/// panels, keycap buttons, inset LED displays. Every color flows from the
/// theme, so all palettes share the same physical construction — Carbon is
/// the reference (amber on graphite).
///
/// Vocabulary (from the design handoff):
/// - Keycap: raised control, vertical sheen, 1px black edge, top highlight.
/// - LED well: near-black inset display with a faint accent border; values
///   render in SF Mono accent with an optional glow.
/// - Panel: large flat chassis section (rails, bezels, strips).
/// - Micro-label: 9pt bold tracked-out uppercase section header at 45%.

// MARK: - Micro-label

struct MicroLabel: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 9, weight: .bold))
            .tracking(1.6)
            // Warm ink in metal palettes; .primary elsewhere so light
            // themes keep their dark labels.
            .foregroundStyle(ThemeStore.shared.current.dimInk == nil
                             ? AnyShapeStyle(.primary.opacity(0.45))
                             : AnyShapeStyle(Color.wvuDimInk.opacity(0.5)))
            .lineLimit(1)
    }
}

// MARK: - Keycap

/// Keycap chrome — use as a `.background` behind any control content.
struct KeycapSurface: View {
    var active = false
    var corner: CGFloat = 7

    var body: some View {
        // Light chassis: machined edges and shadows drop to roughly half
        // weight — hard 60% black outlines read as ink on pale keycaps.
        let light = ThemeStore.shared.current.isLight
        RoundedRectangle(cornerRadius: corner)
            .fill(Color.wvuSurface)
            .brightness(active ? (light ? -0.04 : 0.07) : 0)
            .overlay(
                RoundedRectangle(cornerRadius: corner)
                    .fill(LinearGradient(
                        colors: [.white.opacity(0.07), .clear,
                                 .black.opacity(light ? 0.08 : 0.16)],
                        startPoint: .top, endPoint: .bottom))
            )
            .overlay(
                RoundedRectangle(cornerRadius: corner)
                    .strokeBorder(Color.black.opacity(light ? 0.28 : 0.6), lineWidth: 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: corner)
                    .inset(by: 1)
                    .strokeBorder(LinearGradient(
                        colors: [.white.opacity(light ? 0.5 : 0.14), .clear],
                        startPoint: .top, endPoint: .center), lineWidth: 1)
            )
            .shadow(color: .black.opacity(light ? 0.22 : 0.4), radius: 2, y: 2)
    }
}

/// Button chrome: keycap background + push-in press feedback. The visual
/// can be smaller than 44pt — give the *label frame* the full hit area.
struct KeycapButtonStyle: ButtonStyle {
    var active = false
    var corner: CGFloat = 7

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(KeycapSurface(active: active || configuration.isPressed, corner: corner))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

// MARK: - Auto-repeat key

/// A key that fires once on press and then auto-repeats while held.
///
/// `onStep` gets the step index — 0 for the initial press, then 1, 2, … for
/// each repeat — and returns `false` to stop repeating (the value hit a
/// limit, so there is nothing left to send). Passing the index rather than
/// just re-firing lets callers accumulate from a baseline captured at
/// touch-down instead of re-reading a value the network may have overwritten
/// underneath them.
///
/// The repeat rate is capped at 10 steps/s on purpose. AbletonOSC drains its
/// socket once per Live tick (100 ms), so a faster repeat buys no extra
/// resolution and just doubles the echoes and the synchronous log writes on
/// Live's control-surface thread.
///
/// Touch comes from a zero-distance DragGesture rather than
/// `onLongPressGesture`, matching FillKey — a long-press recognizer swallows
/// holds elsewhere in this app.
struct HoldRepeatKey<Label: View>: View {
    /// Quiet window before the repeat starts, so a normal tap stays one step.
    var initialDelay: TimeInterval = 0.45
    var interval: TimeInterval = 0.15
    var fastInterval: TimeInterval = 0.1
    var stepsBeforeFast = 8
    var onStep: (Int) -> Bool
    var onRelease: () -> Void = {}
    @ViewBuilder var label: (Bool) -> Label

    @State private var pressed = false
    @State private var steps = 0
    @State private var repeatTask: DispatchWorkItem?
    /// Bumped on every begin/end so a tick already queued on the main queue
    /// can't chain a new one after release — the same guard the engines use.
    @State private var generation = 0
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        label(pressed)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in if !pressed { begin() } }
                    .onEnded { _ in end() }
            )
            // A cancelled touch or a torn-down layout never delivers onEnded,
            // and a surviving task would keep stepping forever.
            .onDisappear { end() }
            .onChange(of: scenePhase) { _, phase in if phase != .active { end() } }
            .accessibilityAddTraits(.isButton)
    }

    private func begin() {
        pressed = true
        steps = 0
        generation &+= 1
        if onStep(0) { schedule(after: initialDelay) }
    }

    private func schedule(after delay: TimeInterval) {
        let token = generation
        let work = DispatchWorkItem {
            guard token == generation, pressed else { return }
            steps += 1
            guard onStep(steps) else { return }
            schedule(after: steps >= stepsBeforeFast ? fastInterval : interval)
        }
        repeatTask = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func end() {
        guard pressed else { return }
        generation &+= 1
        repeatTask?.cancel()
        repeatTask = nil
        pressed = false
        steps = 0
        onRelease()
    }
}

// MARK: - LED display

/// Inset display background — use as a `.background` behind LEDText.
struct LEDWell: View {
    var corner: CGFloat = 7

    var body: some View {
        // Titanium Brushed display spec: brighter border + an outer amber
        // glow around every well; Carbon keeps the quiet 0.18 border.
        let hot = ThemeStore.shared.current.hotLEDs
        RoundedRectangle(cornerRadius: corner)
            .fill(Color.wvuLED)
            .overlay(
                // Inner shadow: blurred stroke clipped to the well
                RoundedRectangle(cornerRadius: corner)
                    .stroke(Color.black.opacity(0.8), lineWidth: 4)
                    .blur(radius: 4)
                    .clipShape(RoundedRectangle(cornerRadius: corner))
            )
            .overlay(
                RoundedRectangle(cornerRadius: corner)
                    .strokeBorder(Color.wvuLEDInk.opacity(Bloom.opacity(hot ? 0.45 : 0.18)), lineWidth: 1)
            )
            .shadow(color: hot ? Color.wvuLEDInk.opacity(Bloom.opacity(0.3)) : .clear,
                    radius: hot ? Bloom.radius(10) : 0)
    }
}

/// A value on an LED display: SF Mono, accent-colored, optional glow.
struct LEDText: View {
    let text: String
    var size: CGFloat = 13
    var weight: Font.Weight = .semibold
    var glow = false
    var dim = false

    init(_ text: String, size: CGFloat = 13, weight: Font.Weight = .semibold,
         glow: Bool = false, dim: Bool = false) {
        self.text = text
        self.size = size
        self.weight = weight
        self.glow = glow
        self.dim = dim
    }

    var body: some View {
        let hot = ThemeStore.shared.current.hotLEDs
        Text(text)
            .font(.system(size: size, weight: weight, design: .monospaced))
            .foregroundStyle(dim ? Color.wvuGoldDimLED : Color.wvuLEDInk)
            .shadow(color: glow ? Color.wvuLEDInk.opacity(Bloom.opacity(hot ? 0.9 : 0.5)) : .clear,
                    radius: glow ? Bloom.radius(hot ? 9 : 6) : 0)
            .lineLimit(1)
    }
}

/// 7pt micro-caption under an LED value (POS, BPM, QNT·C-IN).
struct LEDCaption: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 7, weight: .bold))
            .tracking(1)
            .foregroundStyle(Color.wvuGoldDimLED)
            .lineLimit(1)
    }
}

// MARK: - Panel

/// Chassis section (rails, device panel, tab strip, keyboard bezel) —
/// use as a `.background`.
struct PanelSurface: View {
    var corner: CGFloat = 12
    /// Repeated panels inside scroll rows should pass false — a strip of
    /// drop-shadow filters re-rendering per scrolled frame is the classic
    /// SwiftUI perf trap; the black edge + top highlight separate fine.
    var shadowed = true

    var body: some View {
        // Light chassis: panel edges soften the same way keycaps do.
        let light = ThemeStore.shared.current.isLight
        let base = RoundedRectangle(cornerRadius: corner)
            .fill(Color.wvuPanel)
            .overlay(
                RoundedRectangle(cornerRadius: corner)
                    .strokeBorder(Color.black.opacity(light ? 0.25 : 0.7), lineWidth: 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: corner)
                    .inset(by: 1)
                    .strokeBorder(LinearGradient(
                        colors: [.white.opacity(light ? 0.45 : 0.05), .clear],
                        startPoint: .top, endPoint: .center), lineWidth: 1)
            )
        if shadowed {
            base.shadow(color: .black.opacity(light ? 0.18 : 0.4), radius: 12, y: 5)
        } else {
            base
        }
    }
}

// MARK: - Toggle group

/// Segmented-control replacement: options sit in an LED well; the active
/// one is a raised keycap with accent text.
struct HardwareToggle<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(value: Value, label: String)]
    var textSize: CGFloat = 11

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { i in
                let option = options[i]
                let isOn = selection == option.value
                Button {
                    Haptics.tick()
                    selection = option.value
                } label: {
                    Text(option.label.uppercased())
                        .font(.system(size: textSize, weight: .bold))
                        .tracking(0.5)
                        // Fixed-light ink: the LED well is near-black in
                        // EVERY palette, so .primary (black in light themes)
                        // would vanish on it.
                        .foregroundStyle(isOn ? Color.wvuGold : Color.wvuDimInk.opacity(0.45))
                        .lineLimit(1)
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                        .background {
                            if isOn { KeycapSurface(active: true, corner: 5) }
                        }
                }
            }
        }
        .padding(2)
        .background(LEDWell(corner: 7))
    }
}

/// Icon variant of HardwareToggle — SF Symbols instead of text labels, for
/// tight compact headers (Pads drum/chord mode) where text would overflow.
struct HardwareIconToggle<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(value: Value, icon: String)]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { i in
                let option = options[i]
                let isOn = selection == option.value
                Button {
                    Haptics.tick()
                    selection = option.value
                } label: {
                    Image(systemName: option.icon)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(isOn ? Color.wvuGold : Color.wvuDimInk.opacity(0.45))
                        .frame(width: 34, height: 26)
                        .background {
                            if isOn { KeycapSurface(active: true, corner: 5) }
                        }
                }
            }
        }
        .padding(2)
        .background(LEDWell(corner: 7))
    }
}

// MARK: - Faders

/// Horizontal LED fader with a keycap thumb — drag anywhere, value tracks
/// the finger. `range` maps the 0…1 track to the value domain.
struct HardwareHFader: View {
    @Binding var value: Double
    var range: ClosedRange<Double> = 1...127
    var thumbWidth: CGFloat = 22

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let span = range.upperBound - range.lowerBound
            let frac = CGFloat((min(max(value, range.lowerBound), range.upperBound) - range.lowerBound) / span)
            ZStack(alignment: .leading) {
                LEDTrack(level: Double(frac), thickness: 8)
                KeycapThumb(width: thumbWidth, height: 26, vertical: false)
                    .offset(x: (w - thumbWidth) * frac)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        let f = Double(g.location.x / max(w, 1))
                        value = (range.lowerBound + f * span)
                            .rounded()
                            .clamped(to: range)
                    }
            )
        }
        .frame(height: 32)
    }
}

private extension Double {
    func clamped(to r: ClosedRange<Double>) -> Double {
        min(max(self, r.lowerBound), r.upperBound)
    }
}

// MARK: - Tab strip

/// Hardware tab strip replacing the system tab bar: a panel of tracked-out
/// labels; the active one sits in an LED well with a glowing underline.
struct HardwareTabStrip: View {
    @Binding var selection: Int
    let items: [String]
    @Environment(\.horizontalSizeClass) private var hSizeClass

    var body: some View {
        // Full-size metrics measure ~390pt for five items — wider than a
        // 375pt iPhone portrait — so compact widths get tighter type.
        let compact = hSizeClass == .compact
        HStack(spacing: 3) {
            ForEach(items.indices, id: \.self) { i in
                let isOn = selection == i
                Button {
                    Haptics.tick()
                    selection = i
                } label: {
                    VStack(spacing: 3) {
                        Text(items[i].uppercased())
                            .font(.system(size: compact ? 11 : 13, weight: .bold))
                            .tracking(compact ? 0.8 : 1.5)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Rectangle()
                            .fill(Color.wvuLEDInk)
                            .frame(width: 22, height: 2)
                            .shadow(color: Color.wvuLEDInk.opacity(Bloom.opacity(ThemeStore.shared.current.hotLEDs ? 1 : 0.9)),
                                    radius: Bloom.radius(ThemeStore.shared.current.hotLEDs ? 7 : 3))
                            .opacity(isOn ? 1 : 0)
                    }
                    .foregroundStyle(isOn ? Color.wvuLEDInk : .primary.opacity(0.55))
                    .padding(.horizontal, compact ? 8 : 14)
                    .padding(.vertical, 5)
                    .background {
                        if isOn { LEDWell(corner: 8) }
                    }
                }
            }
        }
        .padding(3)
        .background(PanelSurface(corner: 10))
    }
}

// MARK: - Fader

/// Inset accent-filled track for faders and meters. Horizontal or vertical;
/// `level` is 0...1. Draw thumbs at call sites (they vary per surface).
struct LEDTrack: View {
    var level: Double
    var vertical = false
    var thickness: CGFloat = 8

    var body: some View {
        GeometryReader { geo in
            let frac = max(0, min(level, 1))
            ZStack(alignment: vertical ? .bottom : .leading) {
                Capsule()
                    .fill(Color.wvuLED)
                    .overlay(Capsule().strokeBorder(Color.black.opacity(0.7), lineWidth: 1))
                Capsule()
                    .fill(LinearGradient(
                        colors: [.wvuLEDInk, .wvuLEDInkBright],
                        startPoint: vertical ? .bottom : .leading,
                        endPoint: vertical ? .top : .trailing))
                    .frame(width: vertical ? nil : geo.size.width * frac,
                           height: vertical ? geo.size.height * frac : nil)
                    .shadow(color: Color.wvuLEDInk.opacity(Bloom.opacity(ThemeStore.shared.current.hotLEDs ? 0.95 : 0.6)),
                            radius: Bloom.radius(ThemeStore.shared.current.hotLEDs ? 5 : 3))
            }
        }
        .frame(width: vertical ? thickness : nil, height: vertical ? nil : thickness)
    }
}

/// A keycap fader thumb with a center grip line.
struct KeycapThumb: View {
    var width: CGFloat = 28
    var height: CGFloat = 16
    var vertical = false   // grip line orientation follows travel axis

    var body: some View {
        KeycapSurface(corner: 4)
            .overlay(
                RoundedRectangle(cornerRadius: 1)
                    .fill(Color.wvuGold.opacity(0.8))
                    .frame(width: vertical ? width * 0.5 : 2,
                           height: vertical ? 2 : height * 0.5)
            )
            .frame(width: width, height: height)
    }
}
