import SwiftUI

struct PadsView: View {
    @Environment(MIDIEngine.self) private var midi
    @Environment(LiveController.self) private var live
    @Environment(\.horizontalSizeClass) private var hSizeClass
    @Environment(\.verticalSizeClass) private var vSizeClass
    @AppStorage("padBank") private var bank = 0      // each bank = 16 notes, bank 0 starts at C1 (36)
    @AppStorage("padVelocity") private var velocity = 100.0
    @AppStorage("padsChordMode") private var chordMode = false   // pads play custom chords instead of drums
    @AppStorage("padsPadCount") private var padCount = 16        // pads shown: 16 or 32
    @State private var velocities: [Int: Int] = PadVelocities.load()
    @State private var editNote = 36                 // pad the slider edits — follows the last hit
    @State private var chords: [StoredChord?] = ChordBank.load()

    private var baseNote: Int { 36 + bank * 16 }
    private var topNote: Int { baseNote + (padCount == 32 ? 31 : 15) }

    /// Slider proxy for the velocity of the pad being edited.
    private var editVelocity: Binding<Double> {
        Binding(
            get: { Double(velocities[editNote] ?? Int(velocity)) },
            set: { v in
                velocities[editNote] = Int(v)
                PadVelocities.set(Int(v), for: editNote)
            }
        )
    }

    /// True on iPhone portrait (fixed header widths must shrink) AND on any
    /// compact-height layout — all landscape iPhones, including regular-width
    /// Plus/Max models, where the ~480pt control rail can't fit vertically.
    private var narrow: Bool { hSizeClass == .compact || vSizeClass == .compact }

    /// Mode toggle plus bank / pad-count controls (the compact header's
    /// first row) — hardware kit to match the iPad rail.
    @ViewBuilder private var bankControls: some View {
        // Drums hit single notes; Chords lays the 16 custom chord pads from
        // the Keys tab onto the grid.
        HardwareIconToggle(selection: $chordMode,
                           options: [(false, "square.grid.3x3.fill"),
                                     (true, "music.quarternote.3")])
            .helpTap(.padsMode)
        if chordMode {
            Text("Custom chords")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.primary.opacity(0.55))
        } else {
            Button { if baseNote - 16 >= 0 { bank -= 1 } } label: {
                Image(systemName: "chevron.left")
                    .font(.caption.bold())
                    .frame(width: 34, height: 32)
                    .foregroundStyle(.primary.opacity(0.7))
                    .background(KeycapSurface(corner: 6))
            }
            LEDText(NoteNames.name(baseNote) + "–" + NoteNames.name(topNote), size: 12)
                .minimumScaleFactor(0.7)
                .frame(width: narrow ? 92 : 116, height: 32)
                .background(LEDWell(corner: 6))
                .helpTap(.padsBank)
            Button { if baseNote + 16 + (padCount == 32 ? 31 : 15) <= 127 { bank += 1 } } label: {
                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .frame(width: 34, height: 32)
                    .foregroundStyle(.primary.opacity(0.7))
                    .background(KeycapSurface(corner: 6))
            }
            HardwareToggle(selection: $padCount, options: [(16, "16"), (32, "32")])
                .helpTap(.padsCount)
        }
    }

    /// Velocity control (the compact header's second row). In drum mode it
    /// edits the per-pad velocity of the last-hit pad; in chord mode the
    /// global one.
    @ViewBuilder private var velocityEditor: some View {
        MicroLabel("Vel")
        if !chordMode {
            // Per-pad velocity: hit a pad to target it, then adjust
            Text(live.activeDrumPads[editNote] ?? NoteNames.name(editNote))
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
                .foregroundStyle(.primary.opacity(0.7))
                .frame(maxWidth: narrow ? 90 : 130, alignment: .leading)
        }
        HardwareHFader(value: chordMode ? $velocity : editVelocity)
            .frame(maxWidth: 200)
            .helpTap(.velocity)
        LEDText("\(Int(chordMode ? velocity : editVelocity.wrappedValue))", size: 13, weight: .bold)
            .frame(width: 44, height: 32)
            .background(LEDWell(corner: 6))
    }

    /// One row when there's width (landscape / iPad); two stacked rows on a
    /// narrow compact width (iPhone portrait) so the velocity slider can't
    /// run off the right edge.
    @ViewBuilder private var header: some View {
        Group {
            if hSizeClass == .compact {
                VStack(spacing: 8) {
                    HStack { bankControls; Spacer() }
                    HStack(spacing: 8) { velocityEditor }
                    HStack(spacing: 8) {
                        ArpControlCluster(label: "Repeat", style: .repeatAll)
                        Spacer()
                    }
                }
            } else {
                HStack {
                    bankControls
                    Spacer()
                    ArpControlCluster(label: "Repeat", style: .repeatAll)
                    Spacer()
                    velocityEditor
                }
            }
        }
        .padding(.horizontal)
        .onChange(of: bank) { _, _ in editNote = baseNote }
        .onChange(of: padCount) { _, _ in
            // Keep the top pad within MIDI range when expanding to 32
            if baseNote + (padCount == 32 ? 31 : 15) > 127 { padCount = 16 }
        }
    }

    var body: some View {
        Group {
            if narrow {
                // Compact widths keep the stacked header layout — the
                // hardware rail needs room the phone doesn't have.
                VStack(spacing: 12) {
                    header
                    gridArea
                }
            } else {
                // Hardware layout: pad grid with a machined control rail
                // on the right (velocity fader, bank, pad count, mode).
                HStack(alignment: .top, spacing: 14) {
                    gridArea
                    controlRail
                        .padding(.bottom, 8)
                }
                .padding(.horizontal, 14)
            }
        }
        .padding(.top, 12)
        .background(Color.clear)
        .onChange(of: bank) { _, _ in editNote = baseNote }
        .onChange(of: padCount) { _, _ in
            // Keep the top pad within MIDI range when expanding to 32
            if baseNote + (padCount == 32 ? 31 : 15) > 127 { padCount = 16 }
        }
        .onAppear {
            live.refreshDrumPads()
            chords = ChordBank.load()   // pick up edits made on the Keys tab
            Haptics.warmUp()
        }
    }

    private var gridArea: some View {
        GeometryReader { geo in
            if chordMode {
                let spacing: CGFloat = 10
                let side = min((geo.size.width - spacing * 3 - 24) / 4,
                               (geo.size.height - spacing * 3) / 4)
                let columns = Array(repeating: GridItem(.fixed(side), spacing: spacing), count: 4)
                LazyVGrid(columns: columns, spacing: spacing) {
                    ForEach(0..<16, id: \.self) { i in
                        // Chord slots in Keys-tab reading order, top-left first
                        ChordPlayPad(chord: chords[i],
                                     velocity: UInt8(max(1, min(velocity, 127))),
                                     size: side)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                drumPadGrid(geo)
            }
        }
        .padding(.bottom, 8)
    }

    /// The right-hand hardware rail: a long-throw velocity fader that fills
    /// the panel (channel-strip style — the length buys finer control), with
    /// bank/pads/mode pinned to the bottom. Falls back to a scrolling layout
    /// when the window is too short (Stage Manager, Split View).
    private var controlRail: some View {
        ViewThatFits(in: .vertical) {
            railContent(expanding: true)
            ScrollView(.vertical, showsIndicators: false) {
                railContent(expanding: false)
            }
        }
        .frame(width: 196)
        .background(PanelSurface(corner: 12))
    }

    @ViewBuilder private func railContent(expanding: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            MicroLabel("Velocity")
            VStack(spacing: 10) {
                LEDText("\(Int(chordMode ? velocity : editVelocity.wrappedValue))",
                        size: 18, weight: .bold, glow: true)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(LEDWell(corner: 6))
                VelocityFader(value: chordMode ? $velocity : editVelocity)
                    .frame(minHeight: 160, maxHeight: expanding ? .infinity : 280)
                if !chordMode {
                    // The pad the fader edits — follows the last hit
                    Text(live.activeDrumPads[editNote] ?? NoteNames.name(editNote))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.primary.opacity(0.7))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity)

            Divider().overlay(Color.white.opacity(0.06))

            if !chordMode {
                MicroLabel("Bank")
                HStack(spacing: 5) {
                    Button { if baseNote - 16 >= 0 { bank -= 1 } } label: {
                        Image(systemName: "chevron.left")
                            .font(.caption.bold())
                            .frame(width: 34, height: 32)
                            .foregroundStyle(.primary.opacity(0.7))
                            .background(KeycapSurface(corner: 6))
                    }
                    LEDText(NoteNames.name(baseNote) + "–" + NoteNames.name(topNote), size: 11)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                        .frame(height: 32)
                        .background(LEDWell(corner: 6))
                    Button { if baseNote + 16 + (padCount == 32 ? 31 : 15) <= 127 { bank += 1 } } label: {
                        Image(systemName: "chevron.right")
                            .font(.caption.bold())
                            .frame(width: 34, height: 32)
                            .foregroundStyle(.primary.opacity(0.7))
                            .background(KeycapSurface(corner: 6))
                    }
                }

                MicroLabel("Pads")
                HardwareToggle(selection: $padCount,
                               options: [(16, "16"), (32, "32")])
            }

            MicroLabel("Mode")
            HardwareToggle(selection: $chordMode,
                           options: [(false, "Drums"), (true, "Chords")])

            MicroLabel("Repeat")
            HStack(spacing: 5) {
                ArpToggle(style: .repeatAll)
                // Bottom of the rail — the panel must open upward
                ArpRateChip(showsCycleControls: false, arrowEdge: .bottom)
            }
        }
        .padding(14)
    }

    /// 4x4 drum pad grid per visible bank — one bank, or two side by side
    /// (left = current bank, right = the next 16 notes up). Mirrors the
    /// sequencer's 32-pad layout: equal spacers share the leftover so the
    /// two banks read as one continuous 8x4 grid.
    private func drumPadGrid(_ geo: GeometryProxy) -> some View {
        Group {
            let spacing: CGFloat = 10
            let halves = padCount == 32 ? 2 : 1
            let gap: CGFloat = halves == 2 ? spacing : 0
            let cols = 4 * halves
            let side = min((geo.size.width - spacing * CGFloat(cols - halves) - gap - 24) / CGFloat(cols),
                           (geo.size.height - spacing * 3) / 4)
            let padNames = live.activeDrumPads
            let gridWidth = side * 4 + spacing * 3
            HStack(spacing: 0) {
                Spacer(minLength: spacing)
                ForEach(0..<halves, id: \.self) { half in
                    if half > 0 { Spacer(minLength: gap) }
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(side), spacing: spacing), count: 4),
                              spacing: spacing) {
                        ForEach(0..<16, id: \.self) { i in
                            // Rows top-to-bottom but pads numbered bottom-left like
                            // an MPC: the bottom row holds the lowest notes.
                            let row = 3 - i / 4
                            let note = min(baseNote + half * 16 + row * 4 + (i % 4), 127)
                            PadButton(note: note, sampleName: padNames[note],
                                      instrumentName: padNames.isEmpty ? live.activeInstrumentName : nil,
                                      velocity: UInt8(max(1, min(velocities[note] ?? Int(velocity), 127))),
                                      isEditTarget: editNote == note,
                                      size: side) {
                                editNote = note
                            }
                        }
                    }
                    .frame(width: gridWidth)
                }
                Spacer(minLength: spacing)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct PadButton: View {
    @Environment(MIDIEngine.self) private var midi
    @Environment(ArpEngine.self) private var arp
    let note: Int
    let sampleName: String?
    /// Shown instead of a sample name on non-drum tracks — the instrument
    /// the pads are playing; the note label identifies the pad.
    var instrumentName: String?
    let velocity: UInt8
    let isEditTarget: Bool
    let size: CGFloat
    let onPlay: () -> Void
    @State private var pressed = false
    @State private var noteOnTime: Date?
    /// Whether this press was routed to note repeat — the release must take
    /// the same route even if the toggle flipped mid-hold.
    @State private var routedToArp = false

    private func fire() {
        onPlay()
        Haptics.pad(intensity: CGFloat(velocity) / 127)
        routedToArp = arp.padRepeatOn
        if routedToArp {
            arp.noteOn(UInt8(note), velocity: velocity, style: .repeatAll)
        } else {
            midi.noteOn(UInt8(note), velocity: velocity)
        }
        noteOnTime = Date()
    }

    /// Releases with a minimum 80 ms gate so feather-light taps still give
    /// gated/choked samples something to play. (Repeat-routed hits skip the
    /// gate dance — the engine owns their note-offs.)
    private func release() {
        let elapsed = noteOnTime.map { Date().timeIntervalSince($0) } ?? 0
        noteOnTime = nil
        let n = UInt8(note)
        if routedToArp {
            arp.noteOff(n)
        } else if elapsed < 0.08 {
            DispatchQueue.main.asyncAfter(deadline: .now() + (0.08 - elapsed)) {
                midi.noteOff(n)
            }
        } else {
            midi.noteOff(n)
        }
    }

    var body: some View {
        MPCPadSurface(pressed: pressed, selected: isEditTarget, corner: 10)
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 2) {
                    if let sampleName {
                        Text(sampleName)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            // .primary, not white: light palettes have pure
                            // white pad surfaces
                            .foregroundStyle(pressed ? .black : .primary.opacity(0.9))
                    } else if let instrumentName {
                        // Non-drum track: every pad plays this instrument —
                        // quieter than a sample name so the notes lead
                        Text(instrumentName)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .foregroundStyle(pressed ? .black : .primary.opacity(0.55))
                    }
                    Text(NoteNames.name(note))
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .tracking(0.8)
                        .foregroundStyle(pressed ? .black : Color.wvuGold)
                }
                .padding(8)
            }
            .overlay(alignment: .topTrailing) {
                Text("\(velocity)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(pressed ? .black : Color.wvuGold.opacity(0.55))
                    .padding(6)
            }
            // Velocity meter: inset LED strip across the pad top — the
            // thing hardware can't draw per-pad.
            .overlay(alignment: .top) {
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.black.opacity(0.35))
                    Capsule()
                        .fill(LinearGradient(colors: [.wvuGold, .wvuGoldBright],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(3, (size - 51) * CGFloat(velocity) / 127))
                        .shadow(color: Color.wvuGold.opacity(0.6), radius: 2.5)
                }
                .frame(height: 3)
                .padding(.leading, 11)
                .padding(.trailing, 40)
                .padding(.top, 9)
                .opacity(pressed ? 0 : 1)
            }
            .frame(width: size, height: size)
            // UIKit touch layer: fires on touch-down with no gesture-system
            // latency, and never drops multi-finger hits
            .overlay(
                PressOverlay(
                    onDown: {
                        pressed = true
                        fire()
                    },
                    onUp: {
                        pressed = false
                        release()
                    }
                )
            )
    }
}

/// A custom chord on the 4x4 grid — sustains while held, instant
/// touch-down via the shared UIKit press overlay.
private struct ChordPlayPad: View {
    @Environment(MIDIEngine.self) private var midi
    @Environment(ArpEngine.self) private var arp
    let chord: StoredChord?
    let velocity: UInt8
    let size: CGFloat
    @State private var pressed = false
    @State private var noteOnTime: Date?
    /// Whether this press was routed to note repeat — the release must take
    /// the same route even if the toggle flipped mid-hold.
    @State private var routedToArp = false

    var body: some View {
        MPCPadSurface(pressed: pressed, selected: false, corner: 10)
            .opacity(chord == nil ? 0.4 : 1)
            .overlay {
                VStack(spacing: 4) {
                    if let chord {
                        Text(chord.name)
                            .font(.headline)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .foregroundStyle(pressed ? .black : Color.wvuGold)
                        Text("\(chord.notes.count) notes")
                            .font(.caption2)
                            .foregroundStyle(pressed ? .black : .secondary)
                    } else {
                        Image(systemName: "minus")
                            .foregroundStyle(.secondary)
                            .opacity(0.4)
                    }
                }
                .padding(6)
            }
            .frame(width: size, height: size)
            .overlay(
                PressOverlay(
                    onDown: {
                        guard chord != nil else { return }
                        pressed = true
                        fire()
                    },
                    onUp: {
                        guard chord != nil else { return }
                        pressed = false
                        release()
                    }
                )
            )
    }

    private func fire() {
        guard let chord else { return }
        Haptics.pad(intensity: CGFloat(velocity) / 127)
        routedToArp = arp.padRepeatOn
        if routedToArp {
            // Note repeat retriggers the whole chord each step
            for n in chord.notes {
                arp.noteOn(UInt8(min(n, 127)), velocity: velocity, style: .repeatAll)
            }
        } else {
            for n in chord.notes {
                midi.noteOn(UInt8(min(n, 127)), velocity: velocity)
            }
        }
        noteOnTime = Date()
    }

    private func release() {
        guard let chord else { return }
        let elapsed = noteOnTime.map { Date().timeIntervalSince($0) } ?? 0
        noteOnTime = nil
        let notes = chord.notes.map { UInt8(min($0, 127)) }
        if routedToArp {
            for n in notes { arp.noteOff(n) }
        } else if elapsed < 0.08 {
            DispatchQueue.main.asyncAfter(deadline: .now() + (0.08 - elapsed)) {
                for n in notes { midi.noteOff(n) }
            }
        } else {
            for n in notes { midi.noteOff(n) }
        }
    }
}

/// Vertical hardware fader: inset LED track, accent fill, keycap thumb
/// with a grip line. Drag anywhere on it — the value tracks the finger.
struct VelocityFader: View {
    @Binding var value: Double   // 1...127

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            let frac = CGFloat(max(1, min(value, 127)) / 127)
            ZStack(alignment: .bottom) {
                // Scale ticks at thumb-center positions — hardware fader
                // markings, and they make a long throw read as deliberate
                ForEach(0..<5, id: \.self) { i in
                    Rectangle()
                        .fill(Color.white.opacity(i == 0 || i == 4 ? 0.16 : 0.09))
                        .frame(width: 30, height: 1)
                        .offset(y: -(h - 28) * CGFloat(i) / 4 - 13.5)
                }
                HStack {
                    Spacer()
                    ZStack(alignment: .bottom) {
                        Capsule()
                            .fill(Color.wvuLED)
                            .overlay(Capsule().strokeBorder(Color.black.opacity(0.7), lineWidth: 1))
                            .frame(width: 8)
                        Capsule()
                            .fill(LinearGradient(colors: [.wvuLEDInk, .wvuLEDInkBright],
                                                 startPoint: .bottom, endPoint: .top))
                            .frame(width: 8, height: max(4, h * frac))
                            .shadow(color: Color.wvuLEDInk.opacity(0.6), radius: 3)
                    }
                    Spacer()
                }
                KeycapThumb(width: 44, height: 28, vertical: true)
                    .offset(y: -(h - 28) * frac)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        let f = 1 - (g.location.y / max(h, 1))
                        value = Double(max(1, min(127, f * 127)))
                    }
            )
        }
    }
}

enum NoteNames {
    static let names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]

    static func name(_ note: Int) -> String {
        let octave = note / 12 - 2   // Ableton convention: note 36 = C1
        return names[note % 12] + String(octave)
    }
}
