import SwiftUI
import UIKit

struct SequencerView: View {
    @Environment(SequencerEngine.self) private var seq
    @Environment(MIDIEngine.self) private var midi
    @Environment(LiveController.self) private var live
    @Environment(\.verticalSizeClass) private var vSizeClass
    @Environment(\.horizontalSizeClass) private var hSizeClass
    /// Temp-file URL being offered by the .mid share sheet.
    @State private var midShare: MidShareItem?
    /// Lane the custom fill editor targets; nil = closed. The wand menus
    /// (toolbar and pad context menus) dismiss on tap, so this stable
    /// ancestor owns the presentation.
    @State private var customFill: CustomFillTarget?

    struct MidShareItem: Identifiable {
        let id = UUID()
        let url: URL
    }

    struct CustomFillTarget: Identifiable {
        let lane: Int
        /// Instrument name for the editor header (drum sample or chord).
        let name: String
        var id: Int { lane }
    }

    /// Writes the active pattern as a type-0 SMF into the temp directory
    /// and raises the share sheet — locks, swing, nudge, and ratchets
    /// included, at Live's current tempo.
    private func exportMidFile() {
        let letter = String(Character(UnicodeScalar(UInt8(65 + seq.activeSlot))))
        let name = "LiveRemote-Pattern-\(letter)-\(Int(live.tempo))bpm.mid"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try seq.midFileData(bpm: live.tempo).write(to: url, options: .atomic)
            midShare = MidShareItem(url: url)
        } catch {
            live.lastError = "Couldn't write \(name)"
        }
    }
    @AppStorage("padBank") private var bank = 0
    @AppStorage("padVelocity") private var velocity = 100.0
    @AppStorage("seqPadCount") private var padCount = 16   // pads shown: 16 or 32
    @AppStorage("seqChordMode") private var chordMode = false   // pads trigger custom chords
    @State private var velocities: [Int: Int] = PadVelocities.load()
    @State private var chords: [StoredChord?] = ChordBank.load()

    private var baseNote: Int { 36 + bank * 16 }
    private var topNote: Int { baseNote + (padCount == 32 ? 31 : 15) }

    /// True on iPhone portrait, where the toolbar and bank row must shrink
    /// (at full size they total ~500pt+ and clip both edges on a 440pt screen).
    private var narrow: Bool { hSizeClass == .compact }

    /// Header label for the selected lane — drum name or chord name.
    private var laneLabel: String {
        if seq.selectedLane >= SequencerEngine.chordLaneBase {
            let slot = seq.selectedLane - SequencerEngine.chordLaneBase
            return chords.indices.contains(slot) ? (chords[slot]?.name ?? "Chord \(slot + 1)") : "Chord \(slot + 1)"
        }
        let note = ScaleStore.shared.padNote(bank * 16 + seq.selectedLane)
        return live.activeDrumPads[note] ?? NoteNames.name(note)
    }

    private func printPattern(to track: Int) {
        Haptics.launch()
        live.printClip(track: track, lengthBeats: seq.lengthBeats,
                       notes: seq.exportNotes())
    }

    private func gateButton(_ label: String, _ steps: Double) -> some View {
        Button {
            seq.setGate(steps, forLane: seq.selectedLane)
        } label: {
            if seq.gate(forLane: seq.selectedLane) == steps {
                Label(label, systemImage: "checkmark")
            } else {
                Text(label)
            }
        }
    }

    private func swingButton(_ label: String, _ value: Double) -> some View {
        Button {
            seq.setSwing(value)
        } label: {
            if abs(seq.swing - value) < 0.5 {
                Label(label, systemImage: "checkmark")
            } else {
                Text(label)
            }
        }
    }

    var body: some View {
        VStack(spacing: vSizeClass == .compact ? 6 : 12) {
            controls
            StepGrid()
                .helpTap(.seqGrid)
                // Anchored to the grid it stamps; raised by the wand
                // menus, which dismiss before this state lands.
                .popover(item: $customFill) { target in
                    CustomFillEditor(lane: target.lane, name: target.name)
                        .presentationCompactAdaptation(.popover)
                }
            Divider()
                .overlay(Color.wvuGold.opacity(0.18))
            bankRow
            if narrow && vSizeClass != .compact {
                HStack {
                    PatternChips(compact: true)
                    Spacer()
                }
                .padding(.horizontal)
            }
            padSelector
                .helpTap(.seqPads)
        }
        .padding(.top, vSizeClass == .compact ? 4 : 12)
        .padding(.bottom, 8)
        .background(Color.clear)
        .sheet(item: $midShare) { item in
            ShareSheet(url: item.url)
        }
        .onAppear {
            live.refreshDrumPads()
            velocities = PadVelocities.load()   // pick up edits made on the Pads tab
            chords = ChordBank.load()           // pick up edits made on the Keys tab
            seq.refreshChords()
            Haptics.warmUp()
            if ProcessInfo.processInfo.environment["PRINT_CLIP"] == "1" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                    seq.toggle(lane: 0, step: 0)
                    seq.toggle(lane: 1, step: 4)
                    seq.toggle(lane: 2, step: 8)
                    seq.toggle(lane: 3, step: 12)
                    printPattern(to: 0)
                }
            }
        }
    }

    private var controls: some View {
        HStack(spacing: narrow ? 6 : 12) {
            Button {
                Haptics.tick()
                seq.togglePlayback()
            } label: {
                Image(systemName: seq.isPlaying ? "stop.fill" : "play.fill")
                    .font(.title3)
                    .foregroundStyle(Color.wvuGold)
                    .frame(width: narrow ? 40 : 52, height: narrow ? 36 : 38)
            }
            .buttonStyle(KeycapButtonStyle(active: seq.isPlaying))
            .helpTap(.seqPlay)

            HardwareToggle(selection: Bindable(seq).stepCount,
                           options: [(16, "16"), (32, "32"), (64, "64")])
                .helpTap(.seqSteps)

            // Momentary FILL — gates the FILL/¬FILL step conditions.
            // Narrow toolbars have no width budget for it (same rule as
            // the lane label and track badge).
            if !narrow {
                FillKey()
            }

            // Duplicate: double the length, copying existing bars into the new half
            Button {
                seq.duplicatePattern()
            } label: {
                Image(systemName: "plus.square.on.square")
                    .frame(width: narrow ? 34 : 38, height: 36)
                    .foregroundStyle(Color.wvuGold.opacity(
                        seq.stepCount < SequencerEngine.maxSteps ? 1 : 0.35))
                    .background(KeycapSurface(corner: 7))
            }
            .disabled(seq.stepCount >= SequencerEngine.maxSteps)
            .helpTap(.seqDuplicate)

            // Print to clip: tap sends the pattern to the selected track's
            // first empty session slot; hold to pick the track explicitly
            // or share a .mid. Gated only on having steps — the .mid
            // export works without Live connected; the print section is
            // simply empty then.
            Menu {
                Section("Print to track") {
                    ForEach(live.tracks) { track in
                        Button(track.name.isEmpty ? "Track \(track.id + 1)" : track.name) {
                            printPattern(to: track.id)
                        }
                    }
                }
                Section {
                    Button {
                        exportMidFile()
                    } label: {
                        Label("Share as .mid…", systemImage: "square.and.arrow.up")
                    }
                }
            } label: {
                Image(systemName: "square.and.arrow.down.on.square")
                    .frame(width: narrow ? 34 : 38, height: 36)
                    .foregroundStyle(Color.wvuGold.opacity(seq.hasAnySteps ? 1 : 0.35))
                    .background(KeycapSurface(corner: 7))
            } primaryAction: {
                guard !live.tracks.isEmpty else { return }
                printPattern(to: live.selectedTrack >= 0 ? live.selectedTrack : 0)
            }
            .disabled(!seq.hasAnySteps)
            .helpTap(.seqPrint)

            Spacer()

            // The lane name doesn't fit an iPhone-portrait toolbar; the
            // stopwatch/wand menus repeat it in their section headers.
            // Same width budget keeps the track badge off narrow layouts.
            if !narrow {
                SelectedTrackBadge()
                MicroLabel("Lane")
                LEDText(laneLabel, size: 12)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(LEDWell(corner: 6))
            }

            // Per-lane note length: a drum stab up to a 4-bar sustain
            Menu {
                Section("Note length — \(laneLabel)") {
                    gateButton("Stab (50 ms)", 0)
                    gateButton("½ step (1/32)", 0.5)
                    gateButton("1 step (1/16)", 1)
                    gateButton("2 steps (1/8)", 2)
                    gateButton("4 steps (1 beat)", 4)
                    gateButton("8 steps (2 beats)", 8)
                    gateButton("16 steps (4 beats)", 16)
                    gateButton("32 steps (2 bars)", 32)
                    gateButton("64 steps (4 bars)", 64)
                }
                // Global — delays every odd 16th at playback and in the
                // printed clip; the grid stays straight underneath.
                Section("Swing — all lanes") {
                    swingButton("Straight (50%)", 50)
                    swingButton("Subtle (54%)", 54)
                    swingButton("Classic (58%)", 58)
                    swingButton("Heavy (62%)", 62)
                    swingButton("Triplet (67%)", 66.7)
                }
            } label: {
                Image(systemName: "stopwatch")
                    .frame(width: narrow ? 34 : 38, height: 36)
                    .foregroundStyle(Color.wvuGold)
                    .background(KeycapSurface(corner: 7))
            }
            .helpTap(.seqGate)

            // Auto-fill the selected lane at a fixed rate (hi-hat workflow)
            Menu {
                LaneFillMenuContent(lane: seq.selectedLane) {
                    customFill = CustomFillTarget(lane: seq.selectedLane,
                                                  name: laneLabel)
                }
            } label: {
                Image(systemName: "wand.and.stars")
                    .frame(width: narrow ? 36 : 44, height: 36)
                    .foregroundStyle(Color.wvuGold)
                    .background(KeycapSurface(corner: 7))
            }
            .helpTap(.seqFills)

            Menu {
                Button("Clear \(laneLabel) lane", role: .destructive) {
                    seq.clearLane(seq.selectedLane)
                }
                Button("Clear all lanes", role: .destructive) {
                    seq.clearAll()
                }
            } label: {
                Image(systemName: "trash")
                    .frame(width: narrow ? 36 : 44, height: 36)
                    .background(KeycapSurface(corner: 7))
            }
            .helpTap(.seqClear)
        }
        .padding(.horizontal)
    }

    /// Drum/chord mode toggle, bank switching (shared with the Pads tab)
    /// and the 16/32 pad toggle.
    private var bankRow: some View {
        HStack {
            if narrow {
                // DRUMS/CHORDS text labels don't fit iPhone portrait —
                // same toggle-group material, icon keycaps instead.
                SeqIconToggle(selection: $chordMode,
                              options: [(false, "square.grid.3x3.fill"),
                                        (true, "music.quarternote.3")])
            } else {
                HardwareToggle(selection: $chordMode,
                               options: [(false, "Drums"), (true, "Chords")])
            }
            if chordMode {
                Text("Custom chords")
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                if !narrow {
                    MicroLabel("Bank")
                }
                Button { if baseNote - 16 >= 0 { bank -= 1 } } label: {
                    Image(systemName: "chevron.left")
                        .font(.caption.bold())
                        .foregroundStyle(.primary.opacity(0.7))
                        .frame(width: narrow ? 32 : 44, height: 28)
                        .background(KeycapSurface(corner: 6))
                }
                LEDText(NoteNames.name(ScaleStore.shared.padNote(bank * 16)) + " – "
                        + NoteNames.name(ScaleStore.shared.padNote(
                            bank * 16 + (padCount == 32 ? 31 : 15))), size: 12)
                    .minimumScaleFactor(0.7)
                    .frame(width: narrow ? 100 : 116, height: 28)
                    .background(LEDWell(corner: 6))
                Button {
                    if ScaleStore.shared.bankFits(bank + 1, padCount: padCount) { bank += 1 }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.caption.bold())
                        .foregroundStyle(.primary.opacity(0.7))
                        .frame(width: narrow ? 32 : 44, height: 28)
                        .background(KeycapSurface(corner: 6))
                }
                Spacer()
                HardwareToggle(selection: $padCount,
                               options: [(16, "16"), (32, "32")])
            }
            // Pattern slots A–D + chain: inline where the row has width
            // (regular width, or compact-HEIGHT landscape — physically
            // wide); iPhone portrait gets its own row below instead.
            if !narrow || vSizeClass == .compact {
                PatternChips(compact: narrow)
            }
        }
        .padding(.horizontal)
        .onChange(of: padCount) { _, count in
            // The right bank's lanes aren't visible in 16-pad mode
            if count == 16 && !chordMode && seq.selectedLane >= 16 && seq.selectedLane < 32 {
                seq.selectedLane -= 16
            }
        }
        .onChange(of: bank) { _, _ in
            // Keep the top pads within MIDI range after a bank change
            if !ScaleStore.shared.bankFits(bank, padCount: padCount) {
                padCount = 16
            }
        }
        .onChange(of: chordMode) { _, on in
            // Keep the selected lane on a visible pad
            if on {
                chords = ChordBank.load()
                seq.refreshChords()
                if seq.selectedLane < SequencerEngine.chordLaneBase {
                    seq.selectedLane = SequencerEngine.chordLaneBase
                }
            } else if seq.selectedLane >= SequencerEngine.chordLaneBase {
                seq.selectedLane = 0
            }
        }
    }

    /// 4x4 pad grid per visible bank — one bank, or two side by side
    /// (left = current bank, right = the next one up). In chord mode: the
    /// 16 custom chord slots on one grid, lanes 32–47.
    private var padSelector: some View {
        GeometryReader { geo in
            if chordMode {
                let spacing: CGFloat = 8
                // max(1,…): GeometryReader reports a zero size during layout
                // transitions, and a negative side throws frame warnings.
                let side = max(1, min((geo.size.width - spacing * 3 - 24) / 4,
                                      (geo.size.height - spacing * 3) / 4))
                HStack(spacing: 0) {
                    Spacer(minLength: spacing)
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(side), spacing: spacing), count: 4),
                              spacing: spacing) {
                        // Chord slots in Keys-tab reading order, top-left first
                        ForEach(0..<16, id: \.self) { i in
                            SeqChordPadButton(slot: i,
                                              chord: chords.indices.contains(i) ? chords[i] : nil,
                                              side: side,
                                              velocity: UInt8(max(1, min(velocity, 127))),
                                              onCustomFill: {
                                                  customFill = CustomFillTarget(
                                                      lane: SequencerEngine.chordLaneBase + i,
                                                      name: (chords.indices.contains(i) ? chords[i]?.name : nil)
                                                          ?? "Chord \(i + 1)")
                                              })
                        }
                    }
                    .frame(width: side * 4 + spacing * 3)
                    Spacer(minLength: spacing)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                drumPadGrid(geo)
            }
        }
    }

    private func drumPadGrid(_ geo: GeometryProxy) -> some View {
        Group {
            let spacing: CGFloat = 8
            let halves = padCount == 32 ? 2 : 1
            // Same gap between the banks as between pads — the 32 pads
            // read as one continuous 8x4 grid
            let gap: CGFloat = halves == 2 ? spacing : 0
            let cols = 4 * halves
            // max(1,…): transient zero-size geometry must not go negative.
            let side = max(1, min((geo.size.width - spacing * CGFloat(cols - halves) - gap - 24) / CGFloat(cols),
                                  (geo.size.height - spacing * 3) / 4))
            let padNames = live.activeDrumPads
            let gridWidth = side * 4 + spacing * 3
            // Each grid is pinned to its content width (LazyVGrid would
            // otherwise swallow half the row and center within it); equal
            // spacers share the leftover between the edges and the middle.
            HStack(spacing: 0) {
                Spacer(minLength: spacing)
                ForEach(0..<halves, id: \.self) { half in
                    if half > 0 { Spacer(minLength: gap) }
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(side), spacing: spacing), count: 4),
                              spacing: spacing) {
                        ForEach(0..<16, id: \.self) { i in
                            let row = 3 - i / 4
                            let lane = half * 16 + row * 4 + (i % 4)
                            let note = ScaleStore.shared.padNote(bank * 16 + lane)
                            SeqPadButton(lane: lane, note: note,
                                         sampleName: padNames[note],
                                         icon: PadIconStore.shared.resolve(
                                             note: note, sampleName: padNames[note],
                                             instrumentName: padNames.isEmpty ? live.activeInstrumentName : nil,
                                             hasDrumRack: !padNames.isEmpty),
                                         side: side,
                                         velocity: UInt8(max(1, min(velocities[note] ?? Int(velocity), 127))),
                                         onCustomFill: {
                                             customFill = CustomFillTarget(
                                                 lane: lane,
                                                 name: padNames[note] ?? NoteNames.name(note))
                                         })
                                // Scale lock: same dim/root treatment as
                                // the Pads tab, same mapping.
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

private struct StepGrid: View {
    @Environment(SequencerEngine.self) private var seq
    @Environment(\.verticalSizeClass) private var vSizeClass
    @State private var page = 0
    @AppStorage("seqShowAllBars") private var showAll = false
    /// While a paint drag is active: the value being painted, decided by the
    /// state of the first cell touched (so a stroke adds or erases, never both).
    @State private var paintValue: Bool?
    /// Last step the paint stroke touched, so a haptic ticks once per cell
    /// crossed (a tactile ratchet) rather than on every gesture sample.
    @State private var lastPaintedStep: Int?
    /// Touch-down bookkeeping: nothing fires until the gesture declares
    /// itself — movement paints, a quick lift toggles, stillness for the
    /// hold interval opens the step editor. The lane is captured at
    /// touch-down so a second finger switching lanes mid-press can't
    /// retarget the toggle or the editor.
    @State private var pressStart: (lane: Int, step: Int, location: CGPoint)?
    @State private var holdTask: DispatchWorkItem?
    /// Non-nil while the step editor popover is up; carries the cell's
    /// rect so the popover arrow points at the held step.
    @State private var editingStep: EditingStep?

    struct EditingStep: Identifiable {
        let id: Int
        let lane: Int
        let rect: CGRect
    }

    private var pageCount: Int { seq.stepCount > 32 ? 2 : 1 }
    /// All-bars mode lays the 64 steps out as 4 rows of 16 — one bar per row.
    private var showingAll: Bool { showAll && seq.stepCount > 32 }
    private var visibleSteps: Int { showingAll ? seq.stepCount : min(seq.stepCount, 32) }

    /// Grid height — shorter on iPhone landscape (compact vertical) so the
    /// controls row above and the pad selector below both stay on screen.
    private var gridHeight: CGFloat {
        if vSizeClass == .compact {
            return showingAll ? 170 : (visibleSteps == 32 ? 150 : 90)
        }
        return showingAll ? 280 : (visibleSteps == 32 ? 230 : 120)
    }

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { geo in
                let columns = showingAll ? 16 : 8
                let rows = visibleSteps / columns
                let spacing: CGFloat = 7
                // max(1,…): transient zero-size geometry must not go negative.
                let side = max(1, min((geo.size.width - CGFloat(columns - 1) * spacing - 24) / CGFloat(columns),
                                      (geo.size.height - CGFloat(rows - 1) * spacing) / CGFloat(rows)))
                let originX = (geo.size.width - (CGFloat(columns) * side + CGFloat(columns - 1) * spacing)) / 2
                let originY = (geo.size.height - (CGFloat(rows) * side + CGFloat(rows - 1) * spacing)) / 2
                VStack(spacing: spacing) {
                    ForEach(0..<rows, id: \.self) { row in
                        HStack(spacing: spacing) {
                            ForEach(0..<columns, id: \.self) { col in
                                StepCell(step: (showingAll ? 0 : page * 32) + row * columns + col,
                                     side: side)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                // Tap toggles a cell (on lift), dragging paints every cell
                // the finger crosses with the first cell's flipped state,
                // and holding still opens the step editor. Nothing fires on
                // touch-down — the gesture declares itself first.
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard editingStep == nil else { return }
                            // A system-cancelled touch (alert mid-press)
                            // never delivers onEnded; a fresh gesture with
                            // a different start point flushes stale state
                            // so it can't repaint or mis-toggle.
                            if let start = pressStart, start.location != value.startLocation {
                                holdTask?.cancel()
                                holdTask = nil
                                pressStart = nil
                                paintValue = nil
                                lastPaintedStep = nil
                            }
                            func stepAt(_ p: CGPoint) -> (step: Int, rect: CGRect)? {
                                let x = p.x - originX, y = p.y - originY
                                guard x >= 0, y >= 0 else { return nil }
                                let col = Int(x / (side + spacing))
                                let row = Int(y / (side + spacing))
                                guard col < columns, row < rows else { return nil }
                                let step = (showingAll ? 0 : page * 32) + row * columns + col
                                guard step < seq.stepCount else { return nil }
                                return (step, CGRect(x: originX + CGFloat(col) * (side + spacing),
                                                     y: originY + CGFloat(row) * (side + spacing),
                                                     width: side, height: side))
                            }
                            if pressStart == nil {
                                guard let hit = stepAt(value.location) else { return }
                                let lane = seq.selectedLane
                                pressStart = (lane, hit.step, value.startLocation)
                                let token = value.startLocation
                                let task = DispatchWorkItem {
                                    // Still the same press, hasn't painted:
                                    // hold wins
                                    guard pressStart?.location == token,
                                          paintValue == nil else { return }
                                    Haptics.tick()
                                    editingStep = EditingStep(id: hit.step, lane: lane,
                                                              rect: hit.rect)
                                    pressStart = nil
                                    holdTask = nil
                                }
                                holdTask = task
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45,
                                                              execute: task)
                                return
                            }
                            if paintValue == nil {
                                guard let start = pressStart else { return }
                                let dx = value.location.x - start.location.x
                                let dy = value.location.y - start.location.y
                                // 8pt slop before a press becomes a paint
                                guard dx * dx + dy * dy > 64 else { return }
                                holdTask?.cancel()
                                holdTask = nil
                                paintValue = !seq.pattern[start.lane][start.step].on
                                seq.recordUndoSnapshot()   // one undo step per stroke
                                seq.setStep(lane: start.lane, step: start.step,
                                            on: paintValue ?? true)
                                lastPaintedStep = start.step
                                Haptics.tick()
                            }
                            if let paintValue, let start = pressStart,
                               let hit = stepAt(value.location) {
                                if hit.step != lastPaintedStep {
                                    Haptics.tick()
                                    lastPaintedStep = hit.step
                                }
                                seq.setStep(lane: start.lane, step: hit.step,
                                            on: paintValue)
                            }
                        }
                        .onEnded { _ in
                            holdTask?.cancel()
                            holdTask = nil
                            if paintValue == nil, let start = pressStart {
                                // Quick lift: the tap toggle
                                Haptics.tick()
                                seq.toggle(lane: start.lane, step: start.step)
                            }
                            pressStart = nil
                            paintValue = nil
                            lastPaintedStep = nil
                        }
                )
                .popover(item: $editingStep,
                         attachmentAnchor: .rect(.rect(editingStep?.rect ?? .zero))) { edit in
                    StepEditorPopover(lane: edit.lane, step: edit.id)
                        .presentationCompactAdaptation(.popover)
                }
            }
            .frame(height: gridHeight)

            if pageCount > 1 {
                HStack(spacing: 2) {
                    pageButton("Bars 1–2", isOn: !showAll && page == 0) {
                        showAll = false; page = 0
                    }
                    pageButton("Bars 3–4", isOn: !showAll && page == 1) {
                        showAll = false; page = 1
                    }
                    pageButton("All 4 Bars", isOn: showAll) {
                        showAll = true
                    }
                }
                .padding(2)
                .background(LEDWell(corner: 7))
            }
        }
        .padding(.horizontal)
        .onChange(of: seq.currentStep) { _, step in
            // Follow the playhead across pages, Launchpad-style — but
            // only while the grid shows the pattern that's sounding; a
            // chain playing slot B must not page slot A's grid around.
            if seq.isPlaying && seq.playingSlot == seq.activeSlot
                && step >= 0 && pageCount > 1 && !showAll {
                page = step / 32
            }
        }
        .onChange(of: seq.stepCount) { _, _ in
            if page >= pageCount { page = 0 }
        }
    }

    private func pageButton(_ label: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label.uppercased())
                .font(.system(size: 10, weight: .bold))
                .tracking(0.5)
                // Fixed-light ink — the LED well behind is near-black in
                // every palette, so .primary (black in light themes) vanishes
                .foregroundStyle(isOn ? Color.wvuGold : Color.white.opacity(0.45))
                .frame(width: 90, height: 26)
                .background {
                    if isOn { KeycapSurface(active: true, corner: 5) }
                }
        }
        .buttonStyle(.plain)
    }
}

/// UIKit share sheet for the .mid export (a ShareLink can't be raised
/// from inside a Menu action).
private struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

/// The wand's fill/groove/euclidean/random/mutate sections for one lane —
/// shared by the toolbar wand menu (selected lane) and every pad's
/// hold-down context menu (that pad's lane), so grooves land on an
/// instrument without a trip through lane selection.
private struct LaneFillMenuContent: View {
    @Environment(SequencerEngine.self) private var seq
    let lane: Int
    /// Menu header naming the target instrument (pads pass their name).
    var title: String?
    /// Opens the custom fill editor for this lane (the presenting
    /// ancestor's job — menus dismiss on tap); nil hides the entry.
    var onCustomFill: (() -> Void)?

    var body: some View {
        if let title {
            Section(title) { EmptyView() }
        }
        Section("Fill lane") {
            Button("Every step (1/16)") { seq.fillLane(lane, every: 1) }
            Button("Every 2 steps (1/8)") { seq.fillLane(lane, every: 2) }
            Button("Every 4 steps (1/4)") { seq.fillLane(lane, every: 4) }
            Button("Every 8 steps (1/2)") { seq.fillLane(lane, every: 8) }
            Button("Every 16 steps (1 bar)") { seq.fillLane(lane, every: 16) }
            Button("Offbeat 1/16s") { seq.fillLane(lane, every: 2, offset: 1) }
            Button("Dotted 1/8 pulse") { seq.fillLane(lane, every: 3) }
            Button("Swung 1/16s") { seq.fillLane(lane, hits: [0, 3], cycle: 4) }
            if let onCustomFill {
                Button {
                    onCustomFill()
                } label: {
                    Label("Custom fill…", systemImage: "slider.horizontal.3")
                }
            }
        }
        Section("Grooves") {
            Button("Backbeat — beats 2 & 4 (snare)") {
                seq.fillLane(lane, every: 8, offset: 4)
            }
            Button("Half-time snare — beat 3") {
                seq.fillLane(lane, hits: [8], cycle: 16)
            }
            Button("Offbeat 1/8s (hat)") {
                seq.fillLane(lane, every: 4, offset: 2)
            }
            Button("Boom-bap kick") {
                seq.fillLane(lane, hits: [0, 7, 10], cycle: 16)
            }
            Button("D&B two-step kick") {
                seq.fillLane(lane, hits: [0, 10], cycle: 16)
            }
            Button("Dembow (snare)") {
                seq.fillLane(lane, hits: [3, 6, 11, 14], cycle: 16)
            }
            Button("Son clave 3-2") {
                seq.fillLane(lane, hits: [0, 3, 6, 10, 12], cycle: 16)
            }
        }
        Section("Euclidean") {
            Button("3 over 8 (tresillo)") {
                seq.fillLaneEuclidean(lane, hits: 3, cycle: 8)
            }
            // The canonical cinquillo figure, not Bresenham's E(5,8)
            // rotation — same necklace, different downbeat feel.
            Button("Cinquillo (5 over 8)") {
                seq.fillLane(lane, hits: [0, 2, 3, 5, 6], cycle: 8)
            }
            Button("5 over 16") {
                seq.fillLaneEuclidean(lane, hits: 5, cycle: 16)
            }
            Button("7 over 16") {
                seq.fillLaneEuclidean(lane, hits: 7, cycle: 16)
            }
            Button("9 over 16") {
                seq.fillLaneEuclidean(lane, hits: 9, cycle: 16)
            }
        }
        Section("Random") {
            Button("Random 25%") { seq.fillLaneRandom(lane, density: 0.25) }
            Button("Random 50%") { seq.fillLaneRandom(lane, density: 0.5) }
        }
        Section("Mutate lane") {
            Button("Subtle (5%)") { seq.mutateLane(lane, strength: 0.05) }
            Button("Medium (12%)") { seq.mutateLane(lane, strength: 0.12) }
            Button("Heavy (25%)") { seq.mutateLane(lane, strength: 0.25) }
        }
        Section {
            Button("Clear lane", role: .destructive) { seq.clearLane(lane) }
        }
    }
}

/// The wand's "Custom fill…" editor: a hit every N steps, shifted late by
/// any amount — the generalized form of the fill presets (every 4 shifted
/// 2 = offbeat 1/8 hats). Changes stamp the lane live, audible mid-
/// playback, on ONE undo snapshot per session (the `editStep` pattern),
/// so undo restores the pre-editor groove in a single step. Unlike the
/// one-shot fills, stamps carry each step's locks over from the
/// pre-session lane — setStep's "repainting restores the old feel",
/// lane-wide — so dialing away and back is a perfect round trip.
private struct CustomFillEditor: View {
    @Environment(SequencerEngine.self) private var seq
    let lane: Int
    /// Instrument name for the header (drum sample or chord).
    let name: String
    @State private var interval = 4
    @State private var shift = 0
    @State private var undoRecorded = false
    /// The lane as it stood when the editor opened — the lock donor for
    /// every stamp, and what seeding reads.
    @State private var original: [SeqStep] = []

    private static let maxInterval = 16

    /// Musical name for the pulse where one exists on the 1/16 grid.
    private var intervalLabel: String {
        let names = [1: "1/16", 2: "1/8", 3: "1/8 dot", 4: "1/4",
                     6: "1/4 dot", 8: "1/2", 12: "1/2 dot", 16: "1 bar"]
        if let n = names[interval] { return "\(interval) · \(n)" }
        return "\(interval) steps"
    }

    private func apply() {
        if original.isEmpty { original = seq.pattern[lane] }
        let target = original.enumerated().map { s, step in
            var step = step
            step.on = s % interval == shift
            return step
        }
        // editStep's no-op rule, lane-wide: a stamp that changes nothing
        // must not burn the undo snapshot.
        guard target != seq.pattern[lane] else { return }
        seq.setLane(lane, steps: target, recordUndo: !undoRecorded)
        undoRecorded = true
    }

    /// Seed from the lane when it already holds a pure every-N fill, so
    /// the editor opens showing the groove that's playing (and a preset
    /// like "Offbeat 1/8s" reads back as every 4, shift 2). Matched over
    /// the FULL 64 steps — the visible prefix alone aliases long cycles
    /// (a 16-step window reads 16/+8 as 9/+8) and a stamp at the aliased
    /// cycle would corrupt the hidden tail. Smallest interval wins:
    /// all-on is 1/16s, not 16 aligned one-bar pulses.
    private func seedFromLane() {
        let steps = original.map(\.on)
        guard steps.contains(true) else { return }
        for candidate in 1...Self.maxInterval {
            for phase in 0..<candidate
            where steps.indices.allSatisfy({ steps[$0] == ($0 % candidate == phase) }) {
                interval = candidate
                shift = phase
                return
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                MicroLabel("Custom Fill")
                Spacer()
                Text(name)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            stepperRow("Every", value: intervalLabel,
                       canDec: interval > 1,
                       canInc: interval < Self.maxInterval,
                       dec: {
                           interval -= 1
                           if shift > interval - 1 { shift = interval - 1 }
                           apply()
                       },
                       inc: {
                           interval += 1
                           apply()
                       })
            stepperRow("Shift", value: shift == 0 ? "on beat" : "+\(shift)",
                       canDec: shift > 0,
                       canInc: shift < interval - 1,
                       dec: { shift -= 1; apply() },
                       inc: { shift += 1; apply() })

            // First bar of the result — the pattern repeats every
            // `interval` steps across all 4 bars.
            HStack(spacing: 3) {
                ForEach(0..<16, id: \.self) { i in
                    if i > 0 && i % 4 == 0 {
                        Color.clear.frame(width: 3, height: 1)
                    }
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.wvuLEDInk.opacity(
                            i % interval == shift ? 1 : 0.15))
                        .shadow(color: i % interval == shift
                                ? Color.wvuLEDInk.opacity(Bloom.opacity(0.8)) : .clear,
                                radius: Bloom.radius(2.5))
                        .frame(width: 9, height: 9)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(LEDWell(corner: 6))

            Text("Stamps the whole lane as you dial — every \(interval) steps, "
                 + (shift == 0 ? "on the beat." : "\(shift) step\(shift == 1 ? "" : "s") late.")
                 + " One undo brings the old groove back.")
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(width: 250)
        .onAppear {
            original = seq.pattern[lane]
            seedFromLane()
        }
    }

    private func stepperRow(_ label: String, value: String,
                            canDec: Bool, canInc: Bool,
                            dec: @escaping () -> Void,
                            inc: @escaping () -> Void) -> some View {
        HStack(spacing: 5) {
            MicroLabel(label)
                .frame(width: 40, alignment: .leading)
            stepKey("minus", enabled: canDec, action: dec)
            LEDText(value, size: 12)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .frame(height: 28)
                .background(LEDWell(corner: 6))
            stepKey("plus", enabled: canInc, action: inc)
        }
    }

    private func stepKey(_ icon: String, enabled: Bool,
                         action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tick()
            action()
        } label: {
            Image(systemName: icon)
                .font(.caption.bold())
                .foregroundStyle(.primary.opacity(enabled ? 0.7 : 0.25))
                .frame(width: 40, height: 28)
                .background(KeycapSurface(corner: 6))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

/// Pattern slots A–D plus the chain key. Gold fill = the slot playback
/// is sounding; gold outline = the edit target; dimmed letter = empty.
/// Tap switches the edit target (and the audible pattern when no chain
/// is driving). The link key opens the chain builder.
private struct PatternChips: View {
    @Environment(SequencerEngine.self) private var seq
    var compact = false
    @State private var showChain = false

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<SequencerEngine.patternSlots, id: \.self) { i in
                let letter = String(Character(UnicodeScalar(UInt8(65 + i))))
                let isActive = seq.activeSlot == i
                let sounding = seq.isPlaying && seq.playingSlot == i
                Button {
                    Haptics.tick()
                    seq.selectPattern(i)
                } label: {
                    Text(letter)
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundStyle(sounding ? Color.black.opacity(0.85)
                                         : isActive ? Color.wvuGold
                                         : .primary.opacity(seq.slotHasSteps(i) ? 0.65 : 0.3))
                        .frame(width: compact ? 24 : 28, height: 28)
                        .background {
                            if sounding {
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color.wvuGold)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .strokeBorder(Color.black.opacity(0.6),
                                                          lineWidth: 1)
                                    )
                            } else if isActive {
                                LEDWell(corner: 6)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .strokeBorder(Color.wvuGold.opacity(0.5),
                                                          lineWidth: 1)
                                    )
                            } else {
                                KeycapSurface(corner: 6)
                            }
                        }
                }
                .buttonStyle(.plain)
                // Hold a slot to stamp it over another — the wand-menu idiom,
                // which attaches cleanly here because the chips are plain
                // Buttons with no touch layer to reconcile.
                .contextMenu {
                    Section(letter) { EmptyView() }
                    Section("Copy to") {
                        ForEach(Array(0..<SequencerEngine.patternSlots).filter { $0 != i },
                                id: \.self) { dest in
                            let destLetter = String(Character(UnicodeScalar(UInt8(65 + dest))))
                            let occupied = seq.slotHasSteps(dest)
                            Button(occupied ? "\(destLetter) — replace" : destLetter,
                                   role: occupied ? .destructive : nil) {
                                Haptics.tick()
                                seq.copyPattern(from: i, to: dest)
                            }
                        }
                    }
                }
            }
            Button {
                Haptics.tick()
                showChain = true
            } label: {
                Image(systemName: "link")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(seq.chain.isEmpty ? .primary.opacity(0.6)
                                                       : Color.wvuGold)
                    .frame(width: compact ? 28 : 34, height: 28)
                    .background(KeycapSurface(corner: 6))
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showChain) {
                ChainPopover()
                    .presentationCompactAdaptation(.popover)
            }
        }
        .helpTap(.seqPatterns)
    }
}

/// The chain builder: append slots in play order, tap an entry to
/// remove it. An empty chain means the selected pattern just loops.
private struct ChainPopover: View {
    @Environment(SequencerEngine.self) private var seq

    private func letter(_ i: Int) -> String {
        String(Character(UnicodeScalar(UInt8(65 + i))))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            MicroLabel("Pattern Chain")
            if seq.chain.isEmpty {
                Text("No chain — the selected pattern loops. Append letters to play patterns in order; the chain loops and switches at pattern boundaries.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 30), spacing: 4)],
                          spacing: 4) {
                    ForEach(Array(seq.chain.enumerated()), id: \.offset) { idx, slot in
                        Button {
                            Haptics.tick()
                            seq.chain.remove(at: idx)
                        } label: {
                            Text(letter(slot))
                                .font(.system(size: 11, weight: .heavy))
                                .foregroundStyle(Color.wvuGold)
                                .frame(maxWidth: .infinity)
                                .frame(height: 26)
                                .background(LEDWell(corner: 5))
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text("Tap an entry to remove it.")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }

            MicroLabel("Append")
            HStack(spacing: 5) {
                ForEach(0..<SequencerEngine.patternSlots, id: \.self) { i in
                    Button {
                        Haptics.tick()
                        if seq.chain.count < SequencerEngine.maxChainLength {
                            seq.chain.append(i)
                        }
                    } label: {
                        Text(letter(i))
                            .font(.system(size: 11, weight: .heavy))
                            .foregroundStyle(.primary.opacity(0.7))
                            .frame(maxWidth: .infinity)
                            .frame(height: 28)
                            .background(KeycapSurface(corner: 6))
                    }
                    .buttonStyle(.plain)
                }
            }

            if !seq.chain.isEmpty {
                Button {
                    Haptics.tick()
                    seq.chain = []
                } label: {
                    Text("CLEAR CHAIN")
                        .font(.system(size: 10, weight: .heavy))
                        .tracking(0.8)
                        .foregroundStyle(.primary.opacity(0.65))
                        .frame(maxWidth: .infinity)
                        .frame(height: 26)
                        .background(KeycapSurface(corner: 6))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .frame(width: 240)
    }
}

/// Momentary FILL key: held down, steps conditioned on FILL play and
/// ¬FILL steps drop out — the Elektron fill workflow. Takes effect one
/// lookahead (~¼ s) ahead, the same constant shift the groove rides.
private struct FillKey: View {
    @Environment(SequencerEngine.self) private var seq
    @State private var held = false

    var body: some View {
        Text("FILL")
            .font(.system(size: 10, weight: .heavy, design: .monospaced))
            .tracking(0.8)
            .frame(width: 50, height: 36)
            .foregroundStyle(held ? Color.black.opacity(0.85) : .primary.opacity(0.7))
            .background {
                if held {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(Color.wvuGold)
                        .overlay(
                            RoundedRectangle(cornerRadius: 7)
                                .strokeBorder(Color.black.opacity(0.6), lineWidth: 1)
                        )
                } else {
                    KeycapSurface(corner: 7)
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if !held {
                            held = true
                            Haptics.tick()
                            seq.setFill(true)
                        }
                    }
                    .onEnded { _ in
                        held = false
                        seq.setFill(false)
                    }
            )
            // A system-cancelled touch never delivers onEnded, and a
            // rotation can remove this view mid-hold — never leave the
            // engine's fill latched behind either.
            .onDisappear {
                if held {
                    held = false
                    seq.setFill(false)
                }
            }
            .helpTap(.seqFill)
    }
}

/// Hold-to-edit parameter locks for one step: velocity, chance, nudge,
/// and gate override, each falling back to the pad/lane default when
/// cleared. One undo snapshot per editor session, taken on first change.
private struct StepEditorPopover: View {
    @Environment(SequencerEngine.self) private var seq
    @Environment(\.horizontalSizeClass) private var hSizeClass
    let lane: Int
    let step: Int
    @State private var undoRecorded = false

    private var s: SeqStep { seq.stepValue(lane: lane, step: step) }

    private func edit(_ change: @escaping (inout SeqStep) -> Void) {
        seq.editStep(lane: lane, step: step, recordUndo: !undoRecorded, change)
        undoRecorded = true
    }

    var body: some View {
        // Scrolls when the host is shorter than the editor — iPhone
        // landscape popovers get ~400pt at most.
        ScrollView(.vertical, showsIndicators: false) {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                MicroLabel("Step \(step + 1)")
                Spacer()
                Button {
                    Haptics.tick()
                    edit { $0.on.toggle() }
                } label: {
                    Text(s.on ? "ON" : "OFF")
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundStyle(s.on ? Color.black.opacity(0.85)
                                              : .primary.opacity(0.6))
                        .frame(width: 52, height: 26)
                        .background {
                            if s.on {
                                RoundedRectangle(cornerRadius: 6).fill(Color.wvuGold)
                            } else {
                                KeycapSurface(corner: 6)
                            }
                        }
                }
                .buttonStyle(.plain)
            }

            LockSlider(label: "Velocity",
                       display: s.velocity.map(String.init) ?? "PAD",
                       locked: s.velocity != nil,
                       fraction: Double((s.velocity ?? 100) - 1) / 126.0) { f in
                edit { $0.velocity = 1 + Int((f * 126).rounded()) }
            }
            LockSlider(label: "Chance",
                       display: s.probability.map { "\(Int(($0 * 100).rounded()))%" } ?? "100%",
                       locked: s.probability != nil,
                       fraction: s.probability ?? 1) { f in
                // Snapping the slider to the top clears the lock
                edit { $0.probability = f >= 0.995 ? nil : max(0.05, f) }
            }
            LockSlider(label: "Nudge",
                       display: s.nudge.map { "\($0 > 0 ? "+" : "")\(Int(($0 * 100).rounded()))%" } ?? "0%",
                       locked: s.nudge != nil,
                       fraction: ((s.nudge ?? 0) + 0.5)) { f in
                let v = (f - 0.5).rounded(toPlaces: 2)
                edit { $0.nudge = abs(v) < 0.015 ? nil : min(max(v, -0.5), 0.5) }
            }

            MicroLabel("Gate")
            // Same lengths as the lane menu, in steps: two rows of five.
            let gates: [(String, Double?)] = [
                ("LANE", nil), ("STAB", 0), ("½", 0.5), ("1", 1), ("2", 2),
                ("4", 4), ("8", 8), ("16", 16), ("32", 32), ("64", 64)]
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5),
                                     count: 5),
                      spacing: 5) {
                ForEach(gates, id: \.0) { label, value in
                    gateChip(label, value)
                }
            }

            MicroLabel("Ratchet")
            HStack(spacing: 5) {
                chip("OFF", isOn: s.ratchet == nil) { edit { $0.ratchet = nil } }
                chip("×2", isOn: s.ratchet == 2) { edit { $0.ratchet = 2 } }
                chip("×3", isOn: s.ratchet == 3) { edit { $0.ratchet = 3 } }
                chip("×4", isOn: s.ratchet == 4) { edit { $0.ratchet = 4 } }
            }

            // Trig condition — FILL refers to the FILL key in the toolbar.
            // Compact widths have no FILL key (no toolbar room, same rule
            // as the lane label), so they don't offer conditions that
            // could never fire there.
            MicroLabel("Condition")
            let conditions: [(String, Int?)] = hSizeClass == .compact
                ? [("ALL", nil), ("1ST", 6), ("¬1ST", 7),
                   ("1:2", 3), ("2:2", 4), ("1:4", 5)]
                : [("ALL", nil), ("FILL", 1), ("¬FILL", 2), ("1ST", 6),
                   ("¬1ST", 7), ("1:2", 3), ("2:2", 4), ("1:4", 5)]
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5),
                                     count: 4),
                      spacing: 5) {
                ForEach(conditions, id: \.0) { label, code in
                    chip(label, isOn: s.condition == code) {
                        edit { $0.condition = code }
                    }
                }
            }

            Button {
                Haptics.tick()
                edit {
                    $0.velocity = nil; $0.probability = nil
                    $0.nudge = nil; $0.gate = nil
                    $0.ratchet = nil; $0.condition = nil
                }
            } label: {
                Text("CLEAR LOCKS")
                    .font(.system(size: 10, weight: .heavy))
                    .tracking(0.8)
                    .foregroundStyle(.primary.opacity(0.65))
                    .frame(maxWidth: .infinity)
                    .frame(height: 26)
                    .background(KeycapSurface(corner: 6))
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        }
        .frame(width: 250)
    }

    private func gateChip(_ label: String, _ value: Double?) -> some View {
        chip(label, isOn: s.gate == value) { edit { $0.gate = value } }
    }

    private func chip(_ label: String, isOn: Bool,
                      action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tick()
            action()
        } label: {
            Text(label)
                .font(.system(size: 10, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(isOn ? Color.wvuGold : .primary.opacity(0.55))
                .frame(maxWidth: .infinity)
                .frame(height: 24)
                .background {
                    if isOn { LEDWell(corner: 5) } else { KeycapSurface(corner: 5) }
                }
        }
        .buttonStyle(.plain)
    }
}

/// One lock row: label, LED value readout (gold while locked), and an
/// absolute-drag slider — the ParamSlider idiom at popover scale.
private struct LockSlider: View {
    let label: String
    let display: String
    let locked: Bool
    let fraction: Double
    let onChange: (Double) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                MicroLabel(label)
                Spacer()
                LEDText(display, size: 10, weight: .bold, dim: !locked)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(LEDWell(corner: 4))
            }
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    LEDTrack(level: min(max(fraction, 0), 1), thickness: 6)
                    KeycapThumb(width: 14, height: 14)
                        .offset(x: (w - 14) * CGFloat(min(max(fraction, 0), 1)))
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { g in
                            onChange(Double(min(max(g.location.x / max(w, 1), 0), 1)))
                        }
                )
            }
            .frame(height: 18)
        }
    }
}

private extension Double {
    func rounded(toPlaces places: Int) -> Double {
        let factor = pow(10.0, Double(places))
        return (self * factor).rounded() / factor
    }
}

private struct StepCell: View {
    @Environment(SequencerEngine.self) private var seq
    let step: Int
    let side: CGFloat

    private var stepData: SeqStep { seq.pattern[seq.selectedLane][step] }
    private var isOn: Bool { stepData.on }
    private var othersActive: Bool {
        for lane in 0..<SequencerEngine.lanes where lane != seq.selectedLane {
            if seq.pattern[lane][step].on { return true }
        }
        return false
    }
    /// Only meaningful while the grid shows the sounding pattern — a
    /// chain playing slot B must not walk a ring across slot A's grid.
    private var isPlayhead: Bool {
        seq.currentStep == step && seq.playingSlot == seq.activeSlot
    }
    /// Alternate shading per beat (group of 4) so bars read at a glance.
    private var beatShade: Bool { (step / 4) % 2 == 0 }

    /// OFF-cell beat shading — theme tokens (Carbon #12161C/#0C0F13
    /// fallbacks; warm #141311/#0D0C0A in Titanium Brushed). Resolved to
    /// plain Colors: cells must compare as Equatable Color values.
    private static var beatDark: Color { .wvuStepOff }
    private static var beatDarker: Color { .wvuStepOffDeep }

    // Plain view, not a Button: touches are handled by the grid-level paint
    // gesture so a single drag can set a whole run of steps.
    var body: some View {
        // The base fill must stay a plain Equatable Color: an AnyShapeStyle
        // ternary defeats SwiftUI's diffing (non-Equatable box, fresh per
        // evaluation), re-committing all 64 cells on every playhead tick
        // instead of just the two whose ring changed. The gold gradient
        // paints opaquely in the isOn overlay instead — identical pixels.
        RoundedRectangle(cornerRadius: 6)
            .fill(beatShade ? Self.beatDark : Self.beatDarker)
            .overlay {
                if isOn {
                    // Probability-locked steps render dimmer — "might fire"
                    // reads at a glance. Opacity on the gradient keeps the
                    // fill Equatable-diffable (perf rule below).
                    RoundedRectangle(cornerRadius: 6)
                        .fill(LinearGradient(colors: [.wvuGoldBright, .wvuGold],
                                             startPoint: .top, endPoint: .bottom))
                        .opacity(stepData.probability != nil ? 0.55 : 1)
                    // Lit key catching the light along its top edge
                    RoundedRectangle(cornerRadius: 6)
                        .inset(by: 1)
                        .strokeBorder(LinearGradient(
                            colors: [.white.opacity(0.35), .clear],
                            startPoint: .top, endPoint: .center), lineWidth: 1)
                } else {
                    // Unlit key sits inset into the chassis — filter-free
                    // shade: a blurred stroke per cell would be a Gaussian
                    // pass across the whole grid on every dirtied frame
                    RoundedRectangle(cornerRadius: 6)
                        .inset(by: 1)
                        .strokeBorder(LinearGradient(
                            colors: [.black.opacity(0.55), .black.opacity(0.1)],
                            startPoint: .top, endPoint: .bottom), lineWidth: 2)
                }
            }
            .overlay(alignment: .topTrailing) {
                if othersActive {
                    Circle()
                        .fill(isOn ? Color.black.opacity(0.55) : Color.wvuGold.opacity(0.85))
                        .frame(width: 6, height: 6)
                        .padding(4)
                }
            }
            .overlay(alignment: .bottomLeading) {
                // Parameter-lock tick: this step carries per-step overrides
                if stepData.hasLocks {
                    Circle()
                        .fill(isOn ? Color.black.opacity(0.5) : Color.wvuGold.opacity(0.7))
                        .frame(width: 5, height: 5)
                        .padding(4)
                }
            }
            .overlay(
                // Playhead ring flips to dark ink on the light finishes —
                // white-on-light was invisible on their pale off cells.
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(isPlayhead ? (ThemeStore.shared.current.isLight
                                                ? Color.black.opacity(0.65)
                                                : Color.white.opacity(0.9))
                                  : isOn ? Color.wvuGoldBright.opacity(0.8)
                                  : Color.white.opacity(0.06),
                                  lineWidth: isPlayhead ? 2 : 1)
            )
            .frame(width: side, height: side)
            .shadow(color: Color.wvuGold.opacity(isOn ? Bloom.opacity(0.45) : 0), radius: isOn ? Bloom.radius(7) : 0)
    }
}

private struct SeqPadButton: View {
    @Environment(SequencerEngine.self) private var seq
    @Environment(MIDIEngine.self) private var midi
    let lane: Int
    let note: Int
    let sampleName: String?
    /// Drum-type badge (KK, SN…) resolved by the parent; nil = no badge.
    var icon: DrumClass?
    let side: CGFloat
    let velocity: UInt8
    /// Forwarded to the wand context menu's "Custom fill…" entry.
    var onCustomFill: (() -> Void)?
    @State private var pressed = false
    @State private var noteOnTime: Date?
    /// Pending minimum-gate off; a re-press cancels it (see PadButton).
    @State private var pendingOff: DispatchWorkItem?

    private var isSelected: Bool { seq.selectedLane == lane }

    private func fire() {
        pendingOff?.cancel()
        pendingOff = nil
        seq.selectedLane = lane
        Haptics.pad(intensity: CGFloat(velocity) / 127)
        midi.noteOn(UInt8(note), velocity: velocity)
        noteOnTime = Date()
    }

    private func release() {
        let elapsed = noteOnTime.map { Date().timeIntervalSince($0) } ?? 0
        noteOnTime = nil
        let n = UInt8(note)
        if elapsed < 0.08 {
            let off = DispatchWorkItem { [midi] in midi.noteOff(n) }
            pendingOff = off
            DispatchQueue.main.asyncAfter(deadline: .now() + (0.08 - elapsed), execute: off)
        } else {
            midi.noteOff(n)
        }
    }

    var body: some View {
        SeqLanePadSurface(pressed: pressed, selected: isSelected)
            .overlay(alignment: .bottomLeading) {
                Text(sampleName ?? NoteNames.name(note))
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .foregroundStyle(pressed ? Color.black
                                     : isSelected ? Color.wvuGold
                                     : Color.primary.opacity(0.6))
                    .padding(5)
                    // Keep clear of the badge chip in the opposite corner
                    .padding(.trailing, icon != nil ? 19 : 0)
            }
            .overlay(alignment: .topTrailing) {
                if seq.laneHasSteps(lane) {
                    Circle()
                        .fill(Color.wvuGold)
                        .frame(width: 7, height: 7)
                        .shadow(color: Color.wvuGold.opacity(Bloom.opacity(0.9)), radius: Bloom.radius(3))
                        .padding(5)
                }
            }
            // Drum-type badge, sized down for the lane pads.
            .overlay(alignment: .bottomTrailing) {
                if let icon {
                    Text(icon.badge)
                        .font(.system(size: 8, weight: .heavy, design: .monospaced))
                        .tracking(0.4)
                        .foregroundStyle(pressed ? .black.opacity(0.75)
                                                 : Color.wvuLEDInk.opacity(0.9))
                        .padding(.horizontal, 3)
                        .padding(.vertical, 1.5)
                        .background(
                            RoundedRectangle(cornerRadius: 3)
                                .fill(pressed ? Color.white.opacity(0.3) : Color.wvuLED)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 3)
                                .strokeBorder(Color.wvuLEDInk.opacity(
                                    pressed ? 0 : Bloom.opacity(0.3)), lineWidth: 1)
                        )
                        .padding(4)
                }
            }
            .frame(width: side, height: side)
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
            // Hold a pad for the wand menu aimed at ITS lane — fills,
            // grooves, euclid, mutate without a trip through selection.
            // The system long-press cancels the touch layer, which
            // releases the audition note (touchesCancelled → onUp).
            .contextMenu {
                LaneFillMenuContent(lane: lane,
                                    title: sampleName ?? NoteNames.name(note),
                                    onCustomFill: onCustomFill)
            }
    }
}

/// Lane-selector pad chrome (handoff): keycap material — not the rubber
/// MPC pad — with the app-wide gold press fill and an amber 2px ring on
/// the selected lane.
private struct SeqLanePadSurface: View {
    var pressed = false
    var selected = false

    var body: some View {
        KeycapSurface(corner: 8)
            .overlay {
                if pressed {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.wvuGold)
                }
            }
            .overlay {
                if selected && !pressed {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color.wvuGold, lineWidth: 2)
                }
            }
    }
}

/// A custom chord slot as a sequencer lane pad (lanes 32–47): tap to
/// select the lane and audition the chord, which sustains while held.
/// Empty slots still select their lane so steps can be laid down first.
private struct SeqChordPadButton: View {
    @Environment(SequencerEngine.self) private var seq
    @Environment(MIDIEngine.self) private var midi
    let slot: Int
    let chord: StoredChord?
    let side: CGFloat
    let velocity: UInt8
    /// Forwarded to the wand context menu's "Custom fill…" entry.
    var onCustomFill: (() -> Void)?
    @State private var pressed = false
    @State private var noteOnTime: Date?
    /// Pending minimum-gate offs; a re-press cancels them (see PadButton).
    @State private var pendingOff: DispatchWorkItem?

    private var lane: Int { SequencerEngine.chordLaneBase + slot }
    private var isSelected: Bool { seq.selectedLane == lane }

    private func fire() {
        pendingOff?.cancel()
        pendingOff = nil
        seq.selectedLane = lane
        guard let chord else { return }
        Haptics.pad(intensity: CGFloat(velocity) / 127)
        for n in chord.notes {
            midi.noteOn(UInt8(min(n, 127)), velocity: velocity)
        }
        noteOnTime = Date()
    }

    private func release() {
        guard let chord else { return }
        let elapsed = noteOnTime.map { Date().timeIntervalSince($0) } ?? 0
        noteOnTime = nil
        let notes = chord.notes.map { UInt8(min($0, 127)) }
        if elapsed < 0.08 {
            let off = DispatchWorkItem { [midi] in
                for n in notes { midi.noteOff(n) }
            }
            pendingOff = off
            DispatchQueue.main.asyncAfter(deadline: .now() + (0.08 - elapsed), execute: off)
        } else {
            for n in notes { midi.noteOff(n) }
        }
    }

    var body: some View {
        SeqLanePadSurface(pressed: pressed, selected: isSelected)
            .opacity(chord == nil ? 0.5 : 1)
            .overlay(alignment: .bottomLeading) {
                Text(chord?.name ?? "—")
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .foregroundStyle(pressed ? Color.black
                                     : isSelected ? Color.wvuGold
                                     : Color.primary.opacity(0.6))
                    .padding(5)
            }
            .overlay(alignment: .topTrailing) {
                if seq.laneHasSteps(lane) {
                    Circle()
                        .fill(Color.wvuGold)
                        .frame(width: 7, height: 7)
                        .shadow(color: Color.wvuGold.opacity(Bloom.opacity(0.9)), radius: Bloom.radius(3))
                        .padding(5)
                }
            }
            .frame(width: side, height: side)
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
            // Same hold-for-wand as the drum pads, aimed at this chord's
            // lane.
            .contextMenu {
                LaneFillMenuContent(lane: lane,
                                    title: chord?.name ?? "Chord \(slot + 1)",
                                    onCustomFill: onCustomFill)
            }
    }
}

/// Icon variant of `HardwareToggle` for compact widths, built from the same
/// materials: options in an LED well, the active one a raised keycap.
private struct SeqIconToggle: View {
    @Binding var selection: Bool
    let options: [(value: Bool, icon: String)]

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
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(isOn ? Color.wvuGold : Color.white.opacity(0.45))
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
