import SwiftUI

struct TransportBar: View {
    @Environment(LiveController.self) private var live
    @Environment(MIDIEngine.self) private var midi
    @Environment(SequencerEngine.self) private var seq
    @Environment(\.horizontalSizeClass) private var hSizeClass
    @Environment(\.verticalSizeClass) private var vSizeClass
    /// Selected tab index — on the Seq tab (2) undo/redo target the
    /// sequencer's own history instead of Live's.
    var activeTab = 0

    private var undoTargetsSequencer: Bool { activeTab == 2 }
    @State private var tempoDragStart: Float?
    /// The bridge module keeps its own scrub baseline: sharing one with
    /// tempoControl let the outgoing view's late onDisappear (rotation
    /// swaps them, and removal animates ~0.4s) clear a drag in progress on
    /// the incoming view, doubling the applied delta.
    @State private var bridgeTempoDragStart: Float?
    @State private var justSaved = false
    @State private var showTempoEntry = false
    @State private var tempoText = ""
    /// Recent taps on the tap-tempo button; their spacing sets the BPM.
    @State private var tapTimes: [Date] = []
    @State private var showSetup = false
    @State private var showBrowser =
        ProcessInfo.processInfo.environment["SHOW_BROWSER"] == "1"


    // Measured widths drive both the feature tiers and tempo centering —
    // size classes can't tell an iPhone landscape from an iPad.
    @State private var barWidth: CGFloat = 0
    @State private var leftWidth: CGFloat = 0
    @State private var rightWidth: CGFloat = 0

    /// 1 = iPhone portrait, 2 = iPhone landscape / 11" iPad portrait,
    /// 3 = big iPads (adds punch + locators). Each threshold must stay at or
    /// above that tier's fixed content minimum (tier 2 ≈ 756pt, tier 3 ≈
    /// 904pt narrow / 1138pt wide; each Spacer(minLength: 2) costs 6pt with
    /// its adjacent stack spacing) or the rigid buttons overflow and clip.
    private var tier: Int { barWidth >= 980 ? 3 : barWidth >= 760 ? 2 : 1 }
    /// Wide keycaps are a separate knob from the feature tier: 13" portrait
    /// (1032pt) keeps every tier-3 control at standard width, while
    /// landscape's spare margins (≥1150pt) buy the chunky caps.
    private var wide: Bool { barWidth >= 1150 }
    private var buttonWidth: CGFloat { bridge ? 52 : wide ? 48 : tier >= 2 ? 36 : 30 }
    /// Control height: taller keycaps on iPad-width bars — heights don't
    /// participate in the tier width math, so this is layout-safe.
    private var barHeight: CGFloat { bridge ? 44 : tier >= 2 ? 52 : 40 }
    /// The LED display module's width: BPM-only at tier 1, plus POS and the
    /// combined QNT·C-IN readout above (they leave the side clusters, which
    /// keeps every tier's fixed content within its threshold).
    private var tempoWidth: CGFloat { wide ? 282 : tier >= 2 ? 266 : 90 }

    /// The iPad Command Bridge: two 44 pt control rows (row two carries the
    /// locator rail). Gated on BOTH regular size classes (iPhones never pay
    /// the height, in any orientation) AND measured width ≥ 760 — a
    /// half-split 13" iPad keeps regular classes but hasn't the width for
    /// the bridge's fixed rows, so it falls back to the classic row and its
    /// tiers.
    private var bridge: Bool {
        hSizeClass == .regular && vSizeClass == .regular && barWidth >= 760
    }

    /// The tempo cluster is screen-centered whenever both side clusters fit
    /// in their halves; otherwise it flows inline between them. This is what
    /// keeps a centered tempo from colliding with the clusters at any width.
    private var tempoCentered: Bool {
        guard barWidth > 0 else { return false }
        let halfAvailable = barWidth / 2 - tempoWidth / 2 - 4
        return leftWidth <= halfAvailable && rightWidth <= halfAvailable
    }

    /// Total width of the bridge's double-height master module (well plus
    /// tall −/+ flanks and spacing).
    private var bridgeModuleWidth: CGFloat { wide ? 340 : 296 }

    /// Whether the double-height module clears both of row one's clusters
    /// (leftWidth/rightWidth measure row one in the bridge). When a Stage
    /// Manager width squeezes it out, the module drops back to the 44 pt
    /// row-two overlay instead of colliding.
    private var bridgeModuleCentered: Bool {
        guard barWidth > 0 else { return false }
        let halfAvailable = barWidth / 2 - bridgeModuleWidth / 2 - 4
        return leftWidth <= halfAvailable && rightWidth <= halfAvailable
    }

    static let countInLabels = ["None", "1 Bar", "2 Bars", "4 Bars"]
    static let countInShort = ["Off", "1 Bar", "2 Bar", "4 Bar"]
    static let quantizeLabels = ["None", "1/4", "1/8", "1/8T", "1/8 + 1/8T",
                                 "1/16", "1/16T", "1/16 + 1/16T", "1/32"]
    static let quantizeShort = ["Off", "1/4", "1/8", "1/8T", "1/8+T",
                                "1/16", "1/16T", "1/16+T", "1/32"]

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if bridge { bridgeRows } else { classicRow }
            }
            // Measure the greedy frame, NOT the HStack: an overflowing HStack
            // reports its content width, which would latch barWidth at the wider
            // tier's minimum forever when the window narrows (Split View, Stage
            // Manager). The flexible frame always reports the true proposal.
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { barWidth = $0 }
            // Cluster measurements belong to whichever layout is live — on a
            // bridge<->classic flip the first frame would otherwise judge
            // centering against the previous layout's widths (a one-frame
            // 94pt-module flash overlapping row one). Park them impossibly
            // wide so the flip frame takes the safe inline/fallback path;
            // real measurements land on the next pass.
            .onChange(of: bridge) { _, _ in
                leftWidth = 10_000
                rightWidth = 10_000
            }
            .padding(.horizontal, 10)
            .padding(.vertical, bridge ? 8 : tier >= 2 ? 9 : 6)

            if HelpSystem.shared.active { helpBanner }
        }
        // Machined chassis bar: vertical sheen, 1px top highlight and a
        // hard black bottom edge.
        .background {
            Color.wvuBlue
                .overlay(LinearGradient(
                    colors: [.white.opacity(0.05), .clear, .black.opacity(0.12)],
                    startPoint: .top, endPoint: .bottom))
                .overlay {
                    // Brushed themes: vertical hairline grain on the bar
                    if ThemeStore.shared.current.texture == .brushed {
                        BrushedGrain(lineAlpha: 0.05, period: 3, vertical: true)
                    }
                }
                .overlay(alignment: .top) { Color.white.opacity(0.06).frame(height: 1) }
                .overlay(alignment: .bottom) { Color.black.opacity(0.7).frame(height: 1) }
        }
        .alert("Tempo", isPresented: $showTempoEntry) {
            TextField("BPM", text: $tempoText)
                .keyboardType(.decimalPad)
            Button("Set") {
                if let bpm = Float(tempoText) { live.setTempo(bpm) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("20–999 BPM")
        }
        .sheet(isPresented: $showSetup) {
            SettingsView()
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showBrowser) {
            BrowserView()
                .presentationDragIndicator(.visible)
        }
    }

    // MARK: - Layouts

    /// The classic single row (iPhone, and iPad windows too narrow for the
    /// bridge) — the tempo cluster screen-centers via overlay when it fits.
    private var classicRow: some View {
        HStack(spacing: 2) {
            leftCluster
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { leftWidth = $0 }
            Spacer(minLength: 2)
            if !tempoCentered { tempoControl }
            Spacer(minLength: 2)
            rightCluster
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rightWidth = $0 }
        }
        .overlay { if tempoCentered { tempoControl } }
    }

    /// The iPad Command Bridge: two control rows with a double-height
    /// master display filling the center gap between them. Row one is
    /// transport + edit; row two is the arrangement tools — the locator
    /// rail between its flag keys, then punch — with tap tempo and the
    /// library trailing. Punch lives on row two so row one stays symmetric
    /// enough for the module to clear both clusters at iPad-portrait width.
    private var bridgeRows: some View {
        ZStack {
            VStack(spacing: 6) {
                HStack(spacing: 2) {
                    leftCluster
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { leftWidth = $0 }
                    Spacer(minLength: 2)
                    rightCluster
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rightWidth = $0 }
                }
                HStack(spacing: 2) {
                    cuePrevButton
                        .helpTap(.cuePrev)
                    if railWidth >= 56 {
                        LocatorRail()
                            .frame(width: railWidth)
                    }
                    cueNextMenu
                        .helpTap(.cueNext)
                    punchButton("IN", active: live.punchIn) { live.togglePunchIn() }
                        .helpTap(.punchIn)
                    punchButton("OUT", active: live.punchOut) { live.togglePunchOut() }
                        .helpTap(.punchOut)
                    Spacer(minLength: 2)
                    tapTempoButton
                        .helpTap(.tapTempo)
                    browserButton
                        .helpTap(.browser)
                }
                // Squeezed widths keep the classic 44 pt module instead
                .overlay { if !bridgeModuleCentered { tempoControl } }
            }
            if bridgeModuleCentered { bridgeTempoModule }
        }
    }

    /// The rail is the flexible element on row two; the keycaps around it
    /// are rigid (two flag keys + IN/OUT = 208 pt with their gaps). It gets
    /// whatever remains before the centered display's leading edge — the
    /// same measurement rule as tempoCentered, against whichever module is
    /// actually showing — so the leading cluster ends before the module at
    /// every bridge width. Below ~7 characters the strip is chrome without
    /// information, so it drops out and the flag keys (whose hold menu
    /// lists the names) carry the feature alone.
    private var railWidth: CGFloat {
        let center = bridgeModuleCentered ? bridgeModuleWidth : tempoWidth
        return barWidth / 2 - center / 2 - 4 - 208
    }

    // MARK: - Clusters

    /// Transport & recording controls, leading-aligned.
    private var leftCluster: some View {
        HStack(spacing: 2) {
            // Tap toggles play/stop; hold for resume / rewind
            Menu {
                Button("Continue from Last Position", systemImage: "playpause") {
                    live.continuePlaying()
                }
                Button("Return to Start", systemImage: "backward.end") {
                    live.jumpToStart()
                }
            } label: {
                Image(systemName: live.isPlaying ? "stop.fill" : "play.fill")
                    .font(tier >= 2 ? .title2 : .title3)
                    .frame(width: buttonWidth, height: barHeight)
                    .foregroundStyle(live.isPlaying ? .primary : Color.green)
                    .keycap(active: live.isPlaying)
            } primaryAction: {
                Haptics.tick()
                live.isPlaying ? live.stop() : live.play()
            }
            .helpTap(.play)

            // Stop everything: session clips, the app's sequencer, and a MIDI
            // panic for any notes still ringing.
            Button {
                Haptics.launch()
                live.stopAllClips()
                seq.stop()
                midi.panic()
            } label: {
                Image(systemName: "speaker.slash.fill")
                    .font(tier >= 2 ? .title2 : .title3)
                    .frame(width: buttonWidth, height: barHeight)
                    .foregroundStyle(Color.red.opacity(0.9))
                    .keycap()
            }
            .helpTap(.stopAll)

            // Tap toggles record; hold for quantization, overdub, and (when
            // there's no dedicated button) Capture MIDI
            Menu {
                if tier < 2 {
                    Button("Capture MIDI", systemImage: "clock.arrow.circlepath") {
                        live.captureMidi()
                    }
                    .disabled(!live.canCaptureMidi)
                }
                Button {
                    live.toggleArrangementOverdub()
                } label: {
                    if live.arrangementOverdub {
                        Label("Arrangement Overdub", systemImage: "checkmark")
                    } else {
                        Text("Arrangement Overdub")
                    }
                }
                quantizeMenuItems
            } label: {
                Image(systemName: "record.circle")
                    .font(tier >= 2 ? .title2 : .title3)
                    .frame(width: buttonWidth, height: barHeight)
                    .foregroundStyle(live.recordMode ? Color.red : Color.secondary)
                    .keycap(active: live.recordMode)
            } primaryAction: {
                Haptics.tick()
                live.toggleRecord()
            }
            .helpTap(.record)

            if tier >= 2 {
                // Capture MIDI — grab what was just played, after the fact.
                // Dimmed when Live reports nothing capturable (needs the
                // vendored can_capture_midi endpoint; enabled until it replies).
                Button {
                    Haptics.tick()
                    live.captureMidi()
                } label: {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(tier >= 2 ? .title2 : .title3)
                        .frame(width: buttonWidth, height: barHeight)
                        .foregroundStyle(Color.wvuGold.opacity(live.canCaptureMidi ? 1 : 0.35))
                        .keycap()
                }
                .disabled(!live.canCaptureMidi && !HelpSystem.shared.active)
                .helpTap(.capture)
            }

            // Tap toggles metronome; hold for count-in length
            Menu {
                countInMenuItems
            } label: {
                Image(systemName: "metronome")
                    .font(tier >= 2 ? .title2 : .title3)
                    .frame(width: buttonWidth, height: barHeight)
                    .foregroundStyle(live.metronome ? Color.wvuGold : Color.secondary)
                    .keycap(active: live.metronome)
            } primaryAction: {
                Haptics.tick()
                live.toggleMetronome()
            }
            .helpTap(.metronome)

            Button {
                Haptics.tick()
                live.toggleLoop()
            } label: {
                Image(systemName: "repeat")
                    .font(tier >= 2 ? .title2 : .title3)
                    .frame(width: buttonWidth, height: barHeight)
                    .foregroundStyle(live.loop ? Color.wvuGold : Color.secondary)
                    .keycap(active: live.loop)
            }
            .helpTap(.loop)

            // In the bridge, punch and the locators live on row two instead.
            if tier >= 3 && !bridge {
                punchButton("IN", active: live.punchIn) { live.togglePunchIn() }
                    .helpTap(.punchIn)
                punchButton("OUT", active: live.punchOut) { live.togglePunchOut() }
                    .helpTap(.punchOut)
            }

            if tier >= 3 && !bridge {
                cuePrevButton
                    .helpTap(.cuePrev)
                cueNextMenu
                    .helpTap(.cueNext)
            }
        }
    }

    /// Edit & utility controls, trailing-aligned.
    private var rightCluster: some View {
        HStack(spacing: 2) {
            if tier >= 2 {
                // Gold = acting on the sequencer pattern; gray = Live's undo
                Button {
                    undoTargetsSequencer ? seq.undo() : live.undo()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(tier >= 2 ? .title3 : .body)
                        .frame(width: bridge ? 50 : wide ? 44 : 30, height: barHeight)
                        .foregroundStyle(undoTargetsSequencer
                                         ? Color.wvuGold.opacity(seq.canUndo ? 1 : 0.35)
                                         : Color.secondary)
                        .keycap()
                }
                .disabled(undoTargetsSequencer && !seq.canUndo && !HelpSystem.shared.active)
                .helpTap(.undo)
                Button {
                    undoTargetsSequencer ? seq.redo() : live.redo()
                } label: {
                    Image(systemName: "arrow.uturn.forward")
                        .font(tier >= 2 ? .title3 : .body)
                        .frame(width: bridge ? 50 : wide ? 44 : 30, height: barHeight)
                        .foregroundStyle(undoTargetsSequencer
                                         ? Color.wvuGold.opacity(seq.canRedo ? 1 : 0.35)
                                         : Color.secondary)
                        .keycap()
                }
                .disabled(undoTargetsSequencer && !seq.canRedo && !HelpSystem.shared.active)
                .helpTap(.redo)

                // Insert MIDI track; hold for an audio track instead
                Menu {
                    Button("Insert MIDI Track", systemImage: "pianokeys") {
                        live.createMidiTrack()
                    }
                    Button("Insert Audio Track", systemImage: "waveform") {
                        live.createAudioTrack()
                    }
                } label: {
                    Image(systemName: "plus.rectangle.on.rectangle")
                        .font(tier >= 2 ? .title3 : .body)
                        .frame(width: bridge ? 50 : wide ? 44 : 32, height: barHeight)
                        .foregroundStyle(Color.wvuGold)
                        .keycap()
                } primaryAction: {
                    live.createMidiTrack()
                }
                .helpTap(.insert)

                // Save the Live set; flashes a checkmark as confirmation
                Button {
                    live.saveSet()
                    justSaved = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                        justSaved = false
                    }
                } label: {
                    Image(systemName: justSaved ? "checkmark.circle.fill" : "square.and.arrow.down")
                        .font(tier >= 2 ? .title3 : .body)
                        .frame(width: bridge ? 50 : wide ? 44 : 32, height: barHeight)
                        .foregroundStyle(justSaved ? .green : Color.wvuGold)
                        .keycap()
                }
                .helpTap(.save)
            }

            // In the bridge, tap tempo and the library flank the tempo
            // module on the navigation row instead.
            if !bridge {
                tapTempoButton
                    .helpTap(.tapTempo)
                browserButton
                    .helpTap(.browser)
            }

            // Connection state rides on the gear as a badge — a separate dot
            // costs width that iPhone portrait doesn't have.
            Button {
                showSetup = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(tier >= 2 ? .title3 : .body)
                    .foregroundStyle(.secondary)
                    // Stationary status LED on the gear glyph's top-right
                    // corner — color is the whole signal: green connected,
                    // red not. Anchored to the glyph (not the wider keycap)
                    // so it sits on the corner and clears the help button.
                    .overlay(alignment: .topTrailing) {
                        ConnectionDot(pulses: false)
                            .offset(x: 2, y: -2)
                    }
                    .frame(width: bridge ? 50 : wide ? 44 : 30, height: barHeight)
                    .keycap()
            }
            .helpTap(.setup)

            // Help mode: while gold, tapping any control explains it instead
            // of doing it.
            Button {
                Haptics.tick()
                HelpSystem.shared.toggle()
            } label: {
                Image(systemName: HelpSystem.shared.active ? "questionmark.circle.fill" : "questionmark.circle")
                    .font(tier >= 2 ? .title3 : .body)
                    .frame(width: bridge ? 36 : wide ? 32 : 22, height: barHeight)
                    .foregroundStyle(HelpSystem.shared.active ? Color.wvuGold : Color.secondary)
                    .keycap(active: HelpSystem.shared.active)
            }
        }
    }

    // MARK: - Help mode

    private var helpBanner: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "questionmark.circle.fill")
                .font(.caption)
                .foregroundStyle(Color.wvuGold)
            if let topic = HelpSystem.shared.topic {
                VStack(alignment: .leading, spacing: 1) {
                    Text(topic.title)
                        .font(.caption.bold())
                        .foregroundStyle(Color.wvuGold)
                    Text(topic.tap)
                        .font(.caption2)
                    if let hold = topic.hold {
                        Text(hold)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Text("Help is on — tap any control on this screen to see what it does. Tap ? again to exit.")
                    .font(.caption2)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.black.opacity(0.25))
    }

    // MARK: - Arrangement position & locators

    /// Locator-key glyph: a flag with a small direction triangle (⚑◀ / ⚑▶).
    /// The old chevron+bar arrows read as a letter K on the keycaps.
    private func flagGlyph(next: Bool) -> some View {
        HStack(spacing: 1.5) {
            if !next {
                Image(systemName: "arrowtriangle.left.fill")
                    .font(.system(size: 8, weight: .bold))
            }
            Image(systemName: "flag.fill")
                .font(.system(size: tier >= 2 ? 15 : 13))
            if next {
                Image(systemName: "arrowtriangle.right.fill")
                    .font(.system(size: 8, weight: .bold))
            }
        }
    }

    private var cuePrevButton: some View {
        Button {
            Haptics.tick()
            live.prevCue()
        } label: {
            flagGlyph(next: false)
                .frame(width: bridge ? 50 : wide ? 44 : 32, height: barHeight)
                .foregroundStyle(Color.secondary.opacity(live.cuePoints.isEmpty ? 0.4 : 1))
                .keycap()
        }
        .disabled(live.cuePoints.isEmpty && !HelpSystem.shared.active)
    }

    /// Locator list + add/delete — shared by the next-locator key's hold
    /// menu and the POS readouts' hold menus (the narrow layouts' only
    /// locator access: no rail, no flag keys there).
    private var locatorMenuItems: some View {
        Group {
            if !live.cuePoints.isEmpty {
                Section("Locators") {
                    ForEach(live.cuePoints) { cue in
                        Button("\(cue.name) — bar \(live.barNumber(forBeats: cue.time))") {
                            live.jumpToCue(cue.id)
                        }
                    }
                }
            }
            Button("Add/Delete Locator Here", systemImage: "flag") {
                live.toggleCueAtPlayhead()
            }
        }
    }

    // Tap jumps to the next locator; hold lists them by name and can drop or
    // delete one at the playhead.
    private var cueNextMenu: some View {
        Menu {
            locatorMenuItems
        } label: {
            flagGlyph(next: true)
                .frame(width: bridge ? 50 : wide ? 44 : 32, height: barHeight)
                .foregroundStyle(Color.secondary.opacity(live.cuePoints.isEmpty ? 0.4 : 1))
                .keycap()
        } primaryAction: {
            guard !live.cuePoints.isEmpty else { return }
            Haptics.tick()
            live.nextCue()
        }
    }

    private func punchButton(_ label: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tick()
            action()
        } label: {
            VStack(spacing: 1) {
                Text("PUNCH")
                    .font(.system(size: 8, weight: .bold))
                Text(label)
                    .font(.caption2.bold())
            }
            .frame(width: bridge ? 50 : wide ? 46 : 38, height: barHeight)
            .foregroundStyle(active ? Color.wvuGold : Color.secondary)
            .keycap(active: active)
        }
    }

    // MARK: - Menus

    private var quantizeMenuItems: some View {
        Section("Record Quantization") {
            ForEach(Self.quantizeLabels.indices, id: \.self) { i in
                Button {
                    live.setRecordQuantization(i)
                } label: {
                    if live.recordQuantization == i {
                        Label(Self.quantizeLabels[i], systemImage: "checkmark")
                    } else {
                        Text(Self.quantizeLabels[i])
                    }
                }
            }
        }
    }

    private var countInMenuItems: some View {
        Section("Count-In") {
            ForEach(Self.countInLabels.indices, id: \.self) { i in
                Button {
                    live.setCountIn(i)
                } label: {
                    if live.countInDuration == i {
                        Label(Self.countInLabels[i], systemImage: "checkmark")
                    } else {
                        Text(Self.countInLabels[i])
                    }
                }
            }
        }
    }

    // MARK: - Center display module

    /// The LED display: POS · BPM · QNT·C-IN readouts in one inset well,
    /// flanked by − / + keycaps. Everything keeps its old behavior — BPM
    /// scrub/type gestures, POS tap-to-start, QNT tap-toggle (hold for the
    /// grid), C-IN in the same hold menu — the readouts only *look*
    /// display-only. Collapses to BPM-only at tier 1.
    private var tempoControl: some View {
        HStack(spacing: tier >= 2 ? 4 : 2) {
            Button { live.setTempo(live.tempo - 1) } label: {
                Image(systemName: "minus")
                    .font(.caption.bold())
                    .frame(width: bridge ? 30 : wide ? 30 : tier >= 2 ? 22 : 18, height: barHeight)
                    .foregroundStyle(.primary)
                    .keycap()
            }
            .helpTap(.tempo)

            HStack(spacing: 8) {
                if tier >= 2 {
                    // Tap returns to the start; hold lists the locators.
                    Menu {
                        locatorMenuItems
                    } label: {
                        VStack(spacing: 1) {
                            LEDText(live.positionDisplay, size: 13, dim: !live.isPlaying)
                                .minimumScaleFactor(0.6)
                            LEDCaption("POS")
                        }
                        .frame(width: 46)
                    } primaryAction: {
                        Haptics.tick()
                        live.jumpToStart()
                    }
                    .helpTap(.position)
                }

                VStack(spacing: 0) {
                    LEDText("\(Int(live.tempo.rounded()))", size: tier >= 2 ? 25 : 21, weight: .bold, glow: true)
                    LEDCaption("BPM")
                }
                .frame(width: tier >= 2 ? 50 : 46)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture()
                        .onChanged { value in
                            if tempoDragStart == nil { tempoDragStart = live.tempo }
                            let delta = Float(value.translation.width / 8) - Float(value.translation.height / 8)
                            live.setTempo((tempoDragStart ?? 120) + delta)
                        }
                        .onEnded { _ in tempoDragStart = nil }
                )
                .onTapGesture {
                    tempoText = String(Int(live.tempo.rounded()))
                    showTempoEntry = true
                }
                .helpTap(.tempo)

                if tier >= 2 {
                    // Combined QNT·C-IN readout: tap = Launchpad quantise
                    // toggle, hold = both pickers. QNT keeps its state
                    // colors (green on / red off).
                    Menu {
                        quantizeMenuItems
                        countInMenuItems
                    } label: {
                        VStack(spacing: 1) {
                            HStack(spacing: 3) {
                                Text(Self.quantizeShort[min(live.recordQuantization, Self.quantizeShort.count - 1)].uppercased())
                                    .foregroundStyle(live.recordQuantization > 0 ? Color.green : Color.red.opacity(0.75))
                                Text("·")
                                    .foregroundStyle(Color.wvuLEDInk.opacity(0.35))
                                Text(Self.countInShort[min(live.countInDuration, Self.countInShort.count - 1)].uppercased())
                                    .foregroundStyle(Color.wvuLEDInk.opacity(live.countInDuration > 0 ? 1 : 0.35))
                            }
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            LEDCaption("QNT·C-IN")
                        }
                        .frame(width: 86)
                    } primaryAction: {
                        Haptics.tick()
                        live.toggleRecordQuantize()
                    }
                    .helpTap(.quantize)
                }
            }
            .padding(.horizontal, tier >= 2 ? 8 : 2)
            .frame(height: tier >= 2 ? 44 : 34)
            .background(LEDWell(corner: 8))

            Button { live.setTempo(live.tempo + 1) } label: {
                Image(systemName: "plus")
                    .font(.caption.bold())
                    .frame(width: bridge ? 30 : wide ? 30 : tier >= 2 ? 22 : 18, height: barHeight)
                    .foregroundStyle(.primary)
                    .keycap()
            }
            .helpTap(.tempo)
        }
        // The control swaps between inline and overlay positions; teardown
        // mid-drag skips onEnded, so clear the drag baseline here or the next
        // scrub would offset from a stale tempo.
        .onDisappear { tempoDragStart = nil }
    }

    private var browserButton: some View {
        Button {
            showBrowser = true
        } label: {
            Image(systemName: "books.vertical")
                .font(tier >= 2 ? .title3 : .body)
                .frame(width: bridge ? 50 : wide ? 44 : 32, height: barHeight)
                .foregroundStyle(Color.wvuGold)
                .keycap()
        }
    }

    /// The bridge's master display: a double-height LED module spanning both
    /// control rows — big BPM over POS and QNT·C-IN, tall −/+ flanks. Every
    /// behavior matches the classic module: BPM scrubs and taps to type,
    /// POS returns to start, QNT taps the quantise toggle and holds for the
    /// pickers.
    private var bridgeTempoModule: some View {
        HStack(spacing: 6) {
            Button { live.setTempo(live.tempo - 1) } label: {
                Image(systemName: "minus")
                    .font(.body.bold())
                    .frame(width: wide ? 34 : 30, height: 68)
                    .foregroundStyle(.primary)
                    .keycap()
            }
            .helpTap(.tempo)

            VStack(spacing: 2) {
                VStack(spacing: 0) {
                    LEDText("\(Int(live.tempo.rounded()))", size: 44, weight: .bold, glow: true)
                    LEDCaption("BPM")
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture()
                        .onChanged { value in
                            if bridgeTempoDragStart == nil { bridgeTempoDragStart = live.tempo }
                            let delta = Float(value.translation.width / 8) - Float(value.translation.height / 8)
                            live.setTempo((bridgeTempoDragStart ?? 120) + delta)
                        }
                        .onEnded { _ in bridgeTempoDragStart = nil }
                )
                .onTapGesture {
                    tempoText = String(Int(live.tempo.rounded()))
                    showTempoEntry = true
                }
                .helpTap(.tempo)

                HStack(spacing: 18) {
                    // Same tap/hold pair as the classic module's POS.
                    Menu {
                        locatorMenuItems
                    } label: {
                        VStack(spacing: 1) {
                            LEDText(live.positionDisplay, size: 13, dim: !live.isPlaying)
                                .minimumScaleFactor(0.6)
                            LEDCaption("POS")
                        }
                        .frame(width: 52)
                    } primaryAction: {
                        Haptics.tick()
                        live.jumpToStart()
                    }
                    .helpTap(.position)

                    Menu {
                        quantizeMenuItems
                        countInMenuItems
                    } label: {
                        VStack(spacing: 1) {
                            HStack(spacing: 3) {
                                Text(Self.quantizeShort[min(live.recordQuantization, Self.quantizeShort.count - 1)].uppercased())
                                    .foregroundStyle(live.recordQuantization > 0 ? Color.green : Color.red.opacity(0.75))
                                Text("·")
                                    .foregroundStyle(Color.wvuLEDInk.opacity(0.35))
                                Text(Self.countInShort[min(live.countInDuration, Self.countInShort.count - 1)].uppercased())
                                    .foregroundStyle(Color.wvuLEDInk.opacity(live.countInDuration > 0 ? 1 : 0.35))
                            }
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            LEDCaption("QNT·C-IN")
                        }
                        .frame(width: 86)
                    } primaryAction: {
                        Haptics.tick()
                        live.toggleRecordQuantize()
                    }
                    .helpTap(.quantize)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(width: wide ? 260 : 224, height: 94)
            .background(LEDWell(corner: 10))

            Button { live.setTempo(live.tempo + 1) } label: {
                Image(systemName: "plus")
                    .font(.body.bold())
                    .frame(width: wide ? 34 : 30, height: 68)
                    .foregroundStyle(.primary)
                    .keycap()
            }
            .helpTap(.tempo)
        }
        // Same teardown rule as the classic module: layout swaps mid-drag
        // skip onEnded, so clear the scrub baseline here (its own — never
        // the classic module's).
        .onDisappear { bridgeTempoDragStart = nil }
    }

    // Tap-tempo button: tap in time and the average spacing of the last few
    // taps sets Live's BPM. A gap longer than 2 s starts a fresh count.
    private var tapTempoButton: some View {
        Button {
            tapTempo()
        } label: {
            Image(systemName: "hand.tap")
                .font(tier >= 2 ? .title3 : .body)
                .frame(width: bridge ? 50 : wide ? 44 : 30, height: barHeight)
                .foregroundStyle(tapTimes.isEmpty ? Color.secondary : Color.wvuGold)
                .keycap(active: !tapTimes.isEmpty)
        }
    }

    private func tapTempo() {
        Haptics.tick()
        let now = Date()
        if let last = tapTimes.last, now.timeIntervalSince(last) > 2 {
            tapTimes = []          // too slow — this is the start of a new count
        }
        tapTimes.append(now)
        if tapTimes.count > 6 { tapTimes.removeFirst(tapTimes.count - 6) }
        guard tapTimes.count >= 2 else { return }
        let intervals = zip(tapTimes.dropFirst(), tapTimes).map { $0.timeIntervalSince($1) }
        let average = intervals.reduce(0, +) / Double(intervals.count)
        guard average > 0 else { return }
        live.setTempo(Float(60.0 / average))
    }
}

private extension View {
    /// Keycap chrome drawn within the control's existing frame, so the
    /// measured-width tier math is untouched by the reskin.
    func keycap(active: Bool = false) -> some View {
        background(KeycapSurface(active: active, corner: 7)
            .padding(.vertical, 4)
            .padding(.horizontal, 0.5))
    }

}
