import SwiftUI

/// Scale-lock control: an LED chip ("C PMIN ·K") opening root + scale
/// pickers and the Push-style in-key layout toggle. Global — the Seq
/// lanes and clip export follow the same mapping.
struct ScaleMenu: View {
    private var store = ScaleStore.shared

    /// A scale change can strand the shared bank above the 127 clamp
    /// (in-key climbs faster than chromatic) — walk it back down.
    private func clampBank() {
        let d = UserDefaults.standard
        var b = d.integer(forKey: "padBank")
        while b > 0 && !store.bankFits(b, padCount: 16) { b -= 1 }
        d.set(b, forKey: "padBank")
    }

    var body: some View {
        Menu {
            Button {
                Haptics.tick()
                store.enabled = false
                store.inKey = false
            } label: {
                if store.enabled { Text("Off — Chromatic") }
                else { Label("Off — Chromatic", systemImage: "checkmark") }
            }
            Button {
                Haptics.tick()
                store.inKey.toggle()
                if store.inKey { store.enabled = true }
                clampBank()
            } label: {
                if store.inKey { Label("In-Key Pad Layout", systemImage: "checkmark") }
                else { Text("In-Key Pad Layout") }
            }
            Section("Root") {
                ForEach(0..<12, id: \.self) { r in
                    Button {
                        Haptics.tick()
                        store.root = r
                        store.enabled = true
                        clampBank()
                    } label: {
                        if store.enabled && store.root == r {
                            Label(NoteNames.names[r], systemImage: "checkmark")
                        } else {
                            Text(NoteNames.names[r])
                        }
                    }
                }
            }
            Section("Scale") {
                ForEach(ScaleType.allCases, id: \.self) { s in
                    Button {
                        Haptics.tick()
                        store.scale = s
                        store.enabled = true
                        clampBank()
                    } label: {
                        if store.enabled && store.scale == s {
                            Label(s.name, systemImage: "checkmark")
                        } else {
                            Text(s.name)
                        }
                    }
                }
            }
        } label: {
            LEDText(store.enabled
                    ? "\(NoteNames.names[store.root]) \(store.scale.abbr)\(store.inKey ? " ·K" : "")"
                    : "SCALE",
                    size: 10, weight: .bold, dim: !store.enabled)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 8)
                .frame(height: 32)
                .background(LEDWell(corner: 6))
        }
        .buttonStyle(.plain)
        .helpTap(.padsScale)
    }
}

struct PadsView: View {
    @Environment(MIDIEngine.self) private var midi
    @Environment(LiveController.self) private var live
    @Environment(\.horizontalSizeClass) private var hSizeClass
    @Environment(\.verticalSizeClass) private var vSizeClass
    @AppStorage("padBank") private var bank = 0      // each bank = 16 notes, bank 0 starts at C1 (36)
    @AppStorage("padVelocity") private var velocity = 100.0
    /// Logic Remote-style strike velocity: touch height on the pad plays
    /// under the pad's stored velocity ceiling. Off = every hit at ceiling.
    @AppStorage("padTouchVelocity") private var touchVelocity = true
    @AppStorage("padsChordMode") private var chordMode = false   // pads play custom chords instead of drums
    @AppStorage("padsPadCount") private var padCount = 16        // pads shown: 16 or 32
    @State private var velocities: [Int: Int] = PadVelocities.load()
    @State private var editNote = 36                 // pad the slider edits — follows the last hit
    @State private var chords: [StoredChord?] = ChordBank.load()
    @State private var learnMode = false             // MIDI Learn: taps arm pads instead of playing
    @State private var learnArmed: Int?              // pad awaiting a controller strike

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

    /// Bank LED text — doubles as the MIDI Learn prompter while learning.
    /// Note names go through the scale mapping so the range shown is the
    /// range the pads actually play.
    private var bankLEDLabel: String {
        guard learnMode else {
            let store = ScaleStore.shared
            let last = bank * 16 + (padCount == 32 ? 31 : 15)
            return NoteNames.name(store.padNote(bank * 16)) + "–"
                + NoteNames.name(store.padNote(last))
        }
        if let armed = learnArmed { return "HIT → " + NoteNames.name(armed) }
        return "TAP A PAD"
    }

    /// MIDI Learn toggle: while lit, tap a pad then strike the controller
    /// pad to bind it. Bindings persist; reset lives in Settings.
    @ViewBuilder private var learnButton: some View {
        Button {
            learnMode.toggle()
        } label: {
            Text("LEARN")
                .font(.system(size: 10, weight: .heavy, design: .monospaced))
                .tracking(0.8)
                .frame(width: 56, height: 32)
                .foregroundStyle(learnMode ? .black : .primary.opacity(0.7))
                .background {
                    if learnMode {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color.wvuGold)
                            .shadow(color: Color.wvuGold.opacity(Bloom.opacity(0.7)),
                                    radius: Bloom.radius(4))
                    } else {
                        KeycapSurface(corner: 6)
                    }
                }
        }
    }

    /// Publishes the learn sink to the engine whenever the armed pad
    /// changes; each strike binds, then auto-advances one pad up the grid.
    private func updateLearnCapture() {
        guard learnMode, let target = learnArmed else {
            midi.learnCapture = nil
            return
        }
        midi.learnCapture = { controllerNote in
            midi.assignPad(controller: controllerNote, to: target)
            Haptics.pad(intensity: 0.6)
            // Advance along the grid's MAPPED notes — under in-key layout
            // adjacent pads are scale degrees apart, not semitones, so a
            // chromatic +1 would arm notes no visible pad plays.
            let store = ScaleStore.shared
            let visible = padCount == 32 ? 32 : 16
            let idx = (0..<visible).first { store.padNote(bank * 16 + $0) == target }
            learnArmed = idx.flatMap { i in
                i + 1 < visible ? store.padNote(bank * 16 + i + 1) : nil
            }
        }
    }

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
            LEDText(bankLEDLabel, size: 12)
                .minimumScaleFactor(0.7)
                .frame(width: narrow ? 92 : 116, height: 32)
                .background(LEDWell(corner: 6))
                .helpTap(.padsBank)
            Button {
                if ScaleStore.shared.bankFits(bank + 1, padCount: padCount) { bank += 1 }
            } label: {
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
        if !chordMode {
            let pads = live.activeDrumPads
            PadIconMenu(note: editNote,
                        sampleName: pads[editNote],
                        instrumentName: pads.isEmpty ? live.activeInstrumentName : nil,
                        hasDrumRack: !pads.isEmpty)
        }
    }

    /// One row when there's width (landscape / iPad); two stacked rows on a
    /// narrow compact width (iPhone portrait) so the velocity slider can't
    /// run off the right edge.
    @ViewBuilder private var header: some View {
        Group {
            if hSizeClass == .compact {
                VStack(spacing: 8) {
                    // No ScaleMenu here: this row is at its width budget
                    // on 390pt phones (verified crushing the 16/32 toggle
                    // to a blank keycap) — it rides the Repeat row below.
                    HStack { bankControls; Spacer(); SelectedTrackBadge() }
                    HStack(spacing: 8) { velocityEditor }
                    HStack(spacing: 8) {
                        ArpControlCluster(label: "Repeat", style: .repeatAll)
                        if !chordMode { learnButton }
                        Spacer()
                        ScaleMenu()
                        // Landscape has the width to share this row; a
                        // fourth row there would crush the grid instead.
                        if !chordMode && vSizeClass == .compact {
                            MicroLabel("Strike")
                            HardwareToggle(selection: $touchVelocity,
                                           options: [(false, "Fixed"), (true, "Touch")])
                        }
                    }
                    // Portrait: own row — sharing the Repeat row squeezed
                    // its OFF/ON toggle to ellipsis on a 440pt width.
                    if !chordMode && vSizeClass != .compact {
                        HStack(spacing: 8) {
                            MicroLabel("Strike")
                            HardwareToggle(selection: $touchVelocity,
                                           options: [(false, "Fixed"), (true, "Touch")])
                            Spacer()
                        }
                    }
                }
            } else {
                HStack {
                    bankControls
                    Spacer()
                    ArpControlCluster(label: "Repeat", style: .repeatAll)
                    // Regular-width landscape (Plus/Max): the rail isn't
                    // mounted, so this row is the only home for Strike.
                    // Toggle without its MicroLabel — the row is near its
                    // width budget and Fixed/Touch is self-describing.
                    if !chordMode {
                        HardwareToggle(selection: $touchVelocity,
                                       options: [(false, "Fixed"), (true, "Touch")])
                        learnButton
                    }
                    Spacer()
                    ScaleMenu()
                    velocityEditor
                }
            }
        }
        .padding(.horizontal)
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
        .onChange(of: bank) { _, _ in editNote = ScaleStore.shared.padNote(bank * 16) }
        .onChange(of: padCount) { _, _ in
            // Keep the top pad within MIDI range when expanding to 32
            if !ScaleStore.shared.bankFits(bank, padCount: padCount) { padCount = 16 }
        }
        .onChange(of: chordMode) { _, _ in
            learnMode = false            // learn is a drum-grid concept
        }
        .onChange(of: learnMode) { _, _ in
            if !learnMode { learnArmed = nil }
            updateLearnCapture()
        }
        .onChange(of: learnArmed) { _, _ in updateLearnCapture() }
        .onAppear {
            live.refreshDrumPads()
            chords = ChordBank.load()   // pick up edits made on the Keys tab
            Haptics.warmUp()
        }
        .onDisappear {
            // Another tab can't consume strikes — drop the learn sink (and
            // the mode, so coming back starts clean).
            learnMode = false
            midi.learnCapture = nil
        }
    }

    private var gridArea: some View {
        GeometryReader { geo in
            if chordMode {
                let spacing: CGFloat = 10
                // max(1,…): GeometryReader reports a zero size during layout
                // transitions, and a negative side throws frame warnings.
                let side = max(1, min((geo.size.width - spacing * 3 - 24) / 4,
                                      (geo.size.height - spacing * 3) / 4))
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
            MicroLabel("Track")
            SelectedTrackBadge()
            MicroLabel("Scale")
            ScaleMenu()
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
                    let pads = live.activeDrumPads
                    HStack(spacing: 6) {
                        Text(pads[editNote] ?? NoteNames.name(editNote))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.primary.opacity(0.7))
                            .lineLimit(1)
                        PadIconMenu(note: editNote,
                                    sampleName: pads[editNote],
                                    instrumentName: pads.isEmpty ? live.activeInstrumentName : nil,
                                    hasDrumRack: !pads.isEmpty)
                    }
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
                    LEDText(bankLEDLabel, size: 11)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                        .frame(height: 32)
                        .background(LEDWell(corner: 6))
                    Button {
                        if ScaleStore.shared.bankFits(bank + 1, padCount: padCount) { bank += 1 }
                    } label: {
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

                MicroLabel("Strike")
                HardwareToggle(selection: $touchVelocity,
                               options: [(false, "Fixed"), (true, "Touch")])

                MicroLabel("MIDI Learn")
                learnButton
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
            // max(1,…): transient zero-size geometry must not go negative.
            let side = max(1, min((geo.size.width - spacing * CGFloat(cols - halves) - gap - 24) / CGFloat(cols),
                                  (geo.size.height - spacing * 3) / 4))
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
                            // The scale store maps the pad's chromatic index to
                            // its note — identity unless in-key layout is on.
                            let row = 3 - i / 4
                            let note = ScaleStore.shared.padNote(
                                bank * 16 + half * 16 + row * 4 + (i % 4))
                            PadButton(note: note, sampleName: padNames[note],
                                      instrumentName: padNames.isEmpty ? live.activeInstrumentName : nil,
                                      icon: PadIconStore.shared.resolve(
                                          note: note, sampleName: padNames[note],
                                          instrumentName: padNames.isEmpty ? live.activeInstrumentName : nil,
                                          hasDrumRack: !padNames.isEmpty),
                                      velocity: UInt8(max(1, min(velocities[note] ?? Int(velocity), 127))),
                                      isEditTarget: editNote == note,
                                      externallyLit: midi.externallyActive.contains(note),
                                      learnMode: learnMode,
                                      learnArmed: learnArmed == note,
                                      size: side,
                                      onLearnTap: { learnArmed = note }) {
                                editNote = note
                            }
                            // Chromatic mode with scale lock on: dim the
                            // out-of-scale pads; mark every root.
                            .opacity(!ScaleStore.shared.inKey
                                     && !ScaleStore.shared.inScale(note) ? 0.45 : 1)
                            .overlay(alignment: .topLeading) {
                                if ScaleStore.shared.isRoot(note) {
                                    Circle()
                                        .fill(Color.wvuGold)
                                        .frame(width: 5, height: 5)
                                        .padding(4)
                                        .allowsHitTesting(false)
                                }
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
    /// Drum-type badge (KK, SN…) resolved by the parent; nil = no badge.
    var icon: DrumClass?
    let velocity: UInt8
    let isEditTarget: Bool
    /// Lit by an incoming hardware-controller note (post-mapping).
    let externallyLit: Bool
    /// MIDI Learn: taps arm the pad for binding instead of playing it.
    let learnMode: Bool
    /// This pad is armed, waiting for a controller strike.
    let learnArmed: Bool
    let size: CGFloat
    let onLearnTap: () -> Void
    let onPlay: () -> Void
    @State private var touchPressed = false
    /// Visual pressed state: a finger on the pad OR a held controller note.
    private var pressed: Bool { touchPressed || externallyLit }
    @State private var noteOnTime: Date?
    /// Whether this press landed in learn mode — its release must not send
    /// a note-off for a note-on that never happened.
    @State private var routedToLearn = false
    /// Whether this press was routed to note repeat — the release must take
    /// the same route even if the toggle flipped mid-hold.
    @State private var routedToArp = false
    /// The minimum-gate noteOff scheduled by the last short tap. A re-press
    /// must cancel it, or the delayed off lands ~80 ms into the NEW press
    /// and chokes it — the fast ghost-then-accent gesture strike velocity
    /// invites is exactly the timing that hits this.
    @State private var pendingOff: DispatchWorkItem?
    /// Normalized vertical strike position of the current press (0 = top).
    @State private var strikeY: CGFloat = 0
    @AppStorage("padTouchVelocity") private var touchVelocity = true

    /// Strike velocity: the pad's stored velocity is the CEILING (the kit's
    /// balance stays intact); vertical touch position plays beneath it —
    /// full strength at the top edge tapering to 30% at the bottom, so
    /// ghost notes live near the pad's lower lip like on Logic Remote.
    private var struckVelocity: UInt8 {
        guard touchVelocity else { return velocity }
        let factor = 0.3 + 0.7 * (1 - Double(strikeY))
        return UInt8(max(1, min(127, Int(Double(velocity) * factor + 0.5))))
    }

    private func fire() {
        if learnMode {
            routedToLearn = true
            onLearnTap()
            Haptics.pad(intensity: 0.5)
            return
        }
        pendingOff?.cancel()
        pendingOff = nil
        let v = struckVelocity
        onPlay()
        Haptics.pad(intensity: CGFloat(v) / 127)
        routedToArp = arp.padRepeatOn
        if routedToArp {
            arp.noteOn(UInt8(note), velocity: v, style: .repeatAll)
        } else {
            midi.noteOn(UInt8(note), velocity: v)
        }
        noteOnTime = Date()
    }

    /// Releases with a minimum 80 ms gate so feather-light taps still give
    /// gated/choked samples something to play. (Repeat-routed hits skip the
    /// gate dance — the engine owns their note-offs.)
    private func release() {
        if routedToLearn {
            routedToLearn = false
            return
        }
        let elapsed = noteOnTime.map { Date().timeIntervalSince($0) } ?? 0
        noteOnTime = nil
        let n = UInt8(note)
        if routedToArp {
            arp.noteOff(n)
        } else if elapsed < 0.08 {
            let off = DispatchWorkItem { [midi] in midi.noteOff(n) }
            pendingOff = off
            DispatchQueue.main.asyncAfter(deadline: .now() + (0.08 - elapsed), execute: off)
        } else {
            midi.noteOff(n)
        }
    }

    var body: some View {
        MPCPadSurface(pressed: pressed, selected: isEditTarget, corner: 10)
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 2) {
                    // One line on tiny pads (32-pad iPhone grid, ~37pt):
                    // two lines plus the note row overflow the pad face.
                    if let sampleName {
                        Text(sampleName)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(size < 56 ? 1 : 2)
                            .multilineTextAlignment(.leading)
                            // .primary, not white: light palettes have pure
                            // white pad surfaces
                            .foregroundStyle(pressed ? .black : .primary.opacity(0.9))
                    } else if let instrumentName {
                        // Non-drum track: every pad plays this instrument —
                        // quieter than a sample name so the notes lead
                        Text(instrumentName)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(size < 56 ? 1 : 2)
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
            // Drum-type badge: a tiny LED well in the free corner, styled
            // like a silkscreen legend so it reads as part of the machine.
            // Dropped on tiny pads, where it would paint over the note label.
            .overlay(alignment: .bottomTrailing) {
                if let icon, size >= 56 {
                    Text(icon.badge)
                        .font(.system(size: 9, weight: .heavy, design: .monospaced))
                        .tracking(0.5)
                        .foregroundStyle(pressed ? .black.opacity(0.75)
                                                 : Color.wvuLEDInk.opacity(0.9))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 4)
                                .fill(pressed ? Color.white.opacity(0.3) : Color.wvuLED)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 4)
                                .strokeBorder(Color.wvuLEDInk.opacity(
                                    pressed ? 0 : Bloom.opacity(0.3)), lineWidth: 1)
                        )
                        .padding(6)
                }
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
                        .shadow(color: Color.wvuGold.opacity(Bloom.opacity(0.6)), radius: Bloom.radius(2.5))
                }
                .frame(height: 3)
                .padding(.leading, 11)
                .padding(.trailing, 40)
                .padding(.top, 9)
                .opacity(pressed ? 0 : 1)
            }
            // MIDI Learn: the armed pad glows, waiting for the strike
            .overlay {
                if learnArmed {
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(Color.wvuGold, lineWidth: 2.5)
                        .shadow(color: Color.wvuGold.opacity(Bloom.opacity(0.8)),
                                radius: Bloom.radius(5))
                }
            }
            .frame(width: size, height: size)
            // UIKit touch layer: fires on touch-down with no gesture-system
            // latency, and never drops multi-finger hits
            .overlay(
                PressOverlay(
                    onDown: {
                        touchPressed = true
                        fire()
                    },
                    onUp: {
                        touchPressed = false
                        release()
                    },
                    // Arrives before onDown, so fire() sees this press's
                    // strike position. Always recorded; the toggle is
                    // consulted at velocity time.
                    onDownAt: { strikeY = $0.y }
                )
            )
    }
}

/// Icon picker for the current edit-target pad: a small LED chip showing
/// the pad's badge; tapping opens Auto / explicit drum types / Hidden.
/// Rides the same hit-a-pad-to-target-it selection the velocity editor
/// uses — no long-press, which would fight sustained notes.
private struct PadIconMenu: View {
    let note: Int
    let sampleName: String?
    let instrumentName: String?
    let hasDrumRack: Bool

    var body: some View {
        let store = PadIconStore.shared
        let current = store.resolve(note: note, sampleName: sampleName,
                                    instrumentName: instrumentName,
                                    hasDrumRack: hasDrumRack)
        let auto = store.autoClass(note: note, sampleName: sampleName,
                                   hasDrumRack: hasDrumRack)
        let selection = Binding<String>(
            get: {
                guard let value = store.overrideValue(
                    note: note, sampleName: sampleName,
                    instrumentName: instrumentName) else { return "auto" }
                return value.isEmpty ? "hidden" : value
            },
            set: { choice in
                switch choice {
                case "auto":
                    store.set(nil, note: note, sampleName: sampleName,
                              instrumentName: instrumentName)
                case "hidden":
                    store.set(nil, hidden: true, note: note, sampleName: sampleName,
                              instrumentName: instrumentName)
                default:
                    store.set(DrumClass(rawValue: choice), note: note,
                              sampleName: sampleName, instrumentName: instrumentName)
                }
            })
        Menu {
            Picker("Pad icon", selection: selection) {
                Text("Auto (\(auto?.label ?? "none"))").tag("auto")
                ForEach(DrumClass.allCases) { cls in
                    Text("\(cls.badge)  \(cls.label)").tag(cls.rawValue)
                }
                Text("Hidden").tag("hidden")
            }
        } label: {
            Text(current?.badge ?? "—")
                .font(.system(size: 11, weight: .heavy, design: .monospaced))
                .tracking(0.5)
                .foregroundStyle(current == nil
                                 ? AnyShapeStyle(.primary.opacity(0.4))
                                 : AnyShapeStyle(Color.wvuLEDInk))
                .frame(width: 40, height: 32)
                .background(LEDWell(corner: 6))
        }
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
    /// Pending minimum-gate offs; a re-press cancels them (see PadButton).
    @State private var pendingOff: DispatchWorkItem?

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
        pendingOff?.cancel()
        pendingOff = nil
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
            let off = DispatchWorkItem { [midi] in
                for n in notes { midi.noteOff(n) }
            }
            pendingOff = off
            DispatchQueue.main.asyncAfter(deadline: .now() + (0.08 - elapsed), execute: off)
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
                            .shadow(color: Color.wvuLEDInk.opacity(Bloom.opacity(0.6)), radius: Bloom.radius(3))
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
