import SwiftUI

// Hex values called out in the design handoff for the Session grid —
// the only non-theme colors this screen is allowed to use.
private extension Color {
    /// Near-black label ink on track-color fills (#101114, handoff).
    static let hwInk = Color(red: 16 / 255, green: 17 / 255, blue: 20 / 255)
    /// Empty clip-slot inset fill — theme token (Carbon #10141A fallback,
    /// warm #131210 in Titanium Brushed).
    static var hwEmptySlot: Color { .wvuEmptySlot }
}

/// Launchpad-style track controls: what the per-track button row under the
/// grid does. Colors follow the hardware (arm red, mute yellow, solo blue).
enum TrackControlMode: CaseIterable {
    case stop, arm, mute, solo

    var icon: String {
        switch self {
        case .stop: "square.fill"
        case .arm: "record.circle"
        case .mute: "speaker.slash.fill"
        case .solo: "headphones"
        }
    }

    var tint: Color {
        switch self {
        case .stop: .secondary
        case .arm: .red
        case .mute: .yellow
        case .solo: .blue
        }
    }
}

/// Clip a Warp & Pitch sheet edits — sheet(item:) identity.
struct WarpTarget: Identifiable {
    let track: Int
    let scene: Int
    var id: Int { track << 10 | scene }
}

struct SessionView: View {
    @Environment(LiveController.self) private var live
    @State private var controlMode: TrackControlMode = .stop
    @State private var warpTarget: WarpTarget?

    private var sceneCount: Int { live.clips.first?.count ?? 0 }

    /// Scene column width: compact play keycaps until any scene is named,
    /// then wide enough to read the names (Live sets often name scenes
    /// "Verse"/"Chorus"/"Drop" — that's the navigation).
    private var sceneW: CGFloat {
        live.scenes.contains { !$0.name.isEmpty } ? 104 : 56
    }

    var body: some View {
        Group {
            if live.tracks.isEmpty {
                LiveEmptyState(title: "No Session", icon: "play.square.stack")
            } else {
                VStack(spacing: 0) {
                    recordHeader
                    GeometryReader { geo in
                        let spacing: CGFloat = 7
                        let n = CGFloat(max(live.tracks.count, 1))
                        let sceneW = self.sceneW
                        // Stretch cells to fill the width; 88 is the floor
                        // before horizontal scrolling kicks in
                        let availW = geo.size.width - 32 - sceneW - spacing * n
                        let cellW = max(88, availW / n)
                        let scenes = CGFloat(max(sceneCount, 1))
                        let availH = geo.size.height - 24 - 36 - 36 - spacing * (scenes + 2)
                        let rowH = min(76, max(44, availH / scenes))
                        // Only scroll the axes that overflow — a scroll view
                        // axis swallows touch-downs and makes taps feel dead
                        ScrollView(cellW <= 88 ? [.horizontal, .vertical] : .vertical) {
                            grid(cellW: cellW, rowH: rowH)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                                .helpTap(.sessionGrid)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.clear)
        .refreshable { live.refresh() }
        .sheet(item: $warpTarget, onDismiss: { live.closeWarpEditor() }) { target in
            ClipWarpSheet(track: target.track, scene: target.scene)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
        .onAppear {
            // Layout-verification hook, same idiom as PRINT_CLIP/SHOW_HELP.
            if ProcessInfo.processInfo.environment["OPEN_WARP"] == "1" {
                warpTarget = WarpTarget(track: 0, scene: 0)
            }
        }
    }

    /// Session record captures armed tracks into clip slots — the
    /// Move/Launchpad-style record, independent of the arrangement.
    private var recordHeader: some View {
        HStack(spacing: 10) {
            // The chips scroll on narrow widths (iPhone portrait, Slide
            // Over) instead of squashing; the mode group stays pinned right.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    chipButtons
                }
                .padding(.vertical, 3)   // room for keycap drop shadows
            }
            modeStrip
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    /// Keycap chip label: 11pt/700, tracked out, 75% ink.
    private func chipLabel(_ text: String, opacity: Double = 0.75) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .bold))
            .tracking(0.8)
            .lineLimit(1)
            .foregroundStyle(.primary.opacity(opacity))
    }

    @ViewBuilder private var chipButtons: some View {
        Button {
            Haptics.tick()
            live.toggleSessionRecord()
        } label: {
            HStack(spacing: 7) {
                // Red LED dot — lit and glowing while session record is on
                Circle()
                    .fill(live.sessionRecord ? Color.red : Color.red.opacity(0.3))
                    .frame(width: 6, height: 6)
                    .shadow(color: live.sessionRecord ? Color.red.opacity(0.9) : .clear,
                            radius: 3)
                chipLabel("SESSION REC", opacity: live.sessionRecord ? 0.9 : 0.75)
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(KeycapSurface(active: live.sessionRecord, corner: 7))
        }
        .buttonStyle(PressFeedbackStyle())
        .helpTap(.sessionRec)

        Button {
            Haptics.tick()
            live.backToArrangement()
        } label: {
            chipLabel("BACK TO ARR")
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(KeycapSurface(corner: 7))
        }
        .buttonStyle(PressFeedbackStyle())
        .helpTap(.sessionBackArr)

        // Launchpad's Fixed Length (lit blue when on): tap toggles,
        // hold picks the bar count. New recordings stop and loop after
        // that many bars.
        Menu {
            Section("Fixed Length") {
                ForEach(1...8, id: \.self) { bars in
                    Button {
                        live.fixedLengthBars = bars
                        live.fixedLengthEnabled = true
                    } label: {
                        if live.fixedLengthBars == bars && live.fixedLengthEnabled {
                            Label("\(bars) \(bars == 1 ? "Bar" : "Bars")", systemImage: "checkmark")
                        } else {
                            Text("\(bars) \(bars == 1 ? "Bar" : "Bars")")
                        }
                    }
                }
            }
        } label: {
            // Orange warning state: the connected AbletonOSC predates
            // fire_length — recordings fall back to open-ended.
            let degraded = live.fixedLengthEnabled && live.fixedLengthUnsupported
            let stateColor: Color = degraded ? .orange : .blue
            HStack(spacing: 8) {
                if degraded {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color.orange)
                }
                Text("FIXED")
                    .font(.system(size: 11, weight: .bold))
                    .tracking(0.8)
                    .lineLimit(1)
                    .foregroundStyle(live.fixedLengthEnabled
                                     ? stateColor : Color.primary.opacity(0.75))
                // LED bar-count readout: blue when on, orange when
                // degraded, dim amber when off
                Text("\(live.fixedLengthBars) BAR")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(live.fixedLengthEnabled
                                     ? stateColor : Color.wvuGold.opacity(0.35))
                    .shadow(color: live.fixedLengthEnabled
                            ? stateColor.opacity(0.6) : .clear, radius: 3)
                    .padding(.horizontal, 7)
                    .frame(height: 22)
                    .background(LEDWell(corner: 5))
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(KeycapSurface(active: live.fixedLengthEnabled, corner: 7))
            .overlay {
                if live.fixedLengthEnabled {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(stateColor.opacity(0.16))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7)
                                .strokeBorder(stateColor.opacity(0.6), lineWidth: 1.5)
                        )
                }
            }
        } primaryAction: {
            Haptics.tick()
            live.fixedLengthEnabled.toggle()
        }
        .buttonStyle(PressFeedbackStyle())
        .helpTap(.sessionFixed)
    }

    /// Track-control mode for the button row under the grid — a hardware
    /// toggle group: segments sit in an LED well, the active one is a
    /// raised keycap. Icons keep the Launchpad colors.
    private var modeStrip: some View {
        HStack(spacing: 8) {
            MicroLabel("Track Ctrl")
            HStack(spacing: 2) {
                ForEach(TrackControlMode.allCases, id: \.self) { mode in
                    let isOn = controlMode == mode
                    Button {
                        Haptics.tick()
                        controlMode = mode
                    } label: {
                        Image(systemName: mode.icon)
                            .font(.system(size: 12, weight: .semibold))
                            // Fixed-light ink for the stop glyph — the LED
                            // well behind stays near-black in every palette
                            .foregroundStyle(mode == .stop
                                             ? Color.white.opacity(isOn ? 0.9 : 0.45)
                                             : mode.tint.opacity(isOn ? 1 : 0.65))
                            .frame(width: 34, height: 28)
                            .background {
                                if isOn { KeycapSurface(active: true, corner: 5) }
                            }
                    }
                }
            }
            .padding(2)
            .background(LEDWell(corner: 7))
            .helpTap(.sessionTrackCtrl)
        }
    }

    private func grid(cellW: CGFloat, rowH: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            // Track headers: tap to select the track in Live (the pads and
            // sequencer follow that selection)
            HStack(spacing: 7) {
                // One resolved selection: Live's reported track when known,
                // else the app-side one. ORing them left a stale gold
                // outline on the previously selected header.
                let resolvedSelection = live.liveSelectedTrack >= 0
                    ? live.liveSelectedTrack : live.selectedTrack
                ForEach(live.tracks) { track in
                    let isSelected = resolvedSelection == track.id
                    Button {
                        Haptics.tick()
                        if live.selectedTrack != track.id {
                            live.selectTrack(track.id)
                        }
                    } label: {
                        Text(track.name.isEmpty ? "Track \(track.id + 1)" : track.name)
                            .font(.system(size: 12, weight: .bold))
                            .lineLimit(1)
                            .foregroundStyle(Color.hwInk)
                            .frame(width: cellW, height: 36)
                            .background(track.color)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .strokeBorder(isSelected ? Color.wvuGold
                                                             : Color.black.opacity(0.35),
                                                  lineWidth: isSelected ? 2.5 : 1)
                            )
                    }
                    .buttonStyle(PressFeedbackStyle())
                }
                MicroLabel("Scene")
                    .frame(width: sceneW, height: 36)
            }

            ForEach(0..<sceneCount, id: \.self) { scene in
                HStack(spacing: 7) {
                    ForEach(live.tracks) { track in
                        ClipCell(track: track, scene: scene, cellW: cellW, rowH: rowH) {
                            live.openWarpEditor(track: track.id, scene: scene)
                            warpTarget = WarpTarget(track: track.id, scene: scene)
                        }
                    }
                    // Scene launch: a play keycap carrying the scene's name
                    // and color from Live (color fill like the track headers;
                    // unnamed/uncolored scenes keep the plain keycap)
                    let sceneState = live.scenes.indices.contains(scene)
                        ? live.scenes[scene] : nil
                    let isSelectedScene = live.liveSelectedScene == scene
                    Button {
                        Haptics.launch()
                        live.fireScene(scene)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "play.fill")
                                .font(.caption)
                                .foregroundStyle(sceneState?.color != nil
                                                 ? Color.hwInk.opacity(0.85)
                                                 : Color.green.opacity(0.9))
                            if let name = sceneState?.name, !name.isEmpty {
                                Text(name)
                                    .font(.system(size: 11, weight: .semibold))
                                    .lineLimit(1)
                                    .foregroundStyle(sceneState?.color != nil
                                                     ? Color.hwInk
                                                     : Color.primary.opacity(0.8))
                            }
                        }
                        .padding(.horizontal, 6)
                        .frame(width: sceneW, height: rowH)
                        .background {
                            if let color = sceneState?.color {
                                RoundedRectangle(cornerRadius: 7)
                                    .fill(color)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7)
                                            .strokeBorder(Color.black.opacity(0.35),
                                                          lineWidth: 1)
                                    )
                            } else {
                                KeycapSurface(corner: 7)
                            }
                        }
                        .overlay {
                            // Live's selected scene, same gold cue as the
                            // selected track header
                            if isSelectedScene {
                                RoundedRectangle(cornerRadius: 7)
                                    .strokeBorder(Color.wvuGold, lineWidth: 2)
                            }
                        }
                    }
                    .buttonStyle(PressFeedbackStyle())
                }
            }

            HStack(spacing: 7) {
                ForEach(live.tracks) { track in
                    trackControlButton(track, cellW: cellW)
                }
                // Stop-all: the one permanently red cell
                Button {
                    Haptics.tick()
                    live.stopAllClips()
                } label: {
                    Image(systemName: "square.fill")
                        .font(.caption2)
                        .foregroundStyle(Color.red.opacity(0.9))
                        .frame(width: sceneW, height: 36)
                        .background(
                            RoundedRectangle(cornerRadius: 7)
                                .fill(Color.red.opacity(0.18))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7)
                                        .strokeBorder(Color.red.opacity(0.4), lineWidth: 1)
                                )
                        )
                }
                .buttonStyle(PressFeedbackStyle())
            }
        }
    }

    private func trackControlButton(_ track: TrackState, cellW: CGFloat) -> some View {
        let active = switch controlMode {
        case .stop: false
        case .arm: track.arm
        case .mute: track.mute
        case .solo: track.solo
        }
        return Button {
            Haptics.tick()
            switch controlMode {
            case .stop: live.stopTrack(track.id)
            case .arm: live.toggleArm(track: track.id)
            case .mute: live.toggleMute(track: track.id)
            case .solo: live.toggleSolo(track: track.id)
            }
        } label: {
            Image(systemName: controlMode.icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(active ? Color.hwInk
                                 : controlMode == .stop ? Color.primary.opacity(0.55)
                                 : controlMode.tint.opacity(0.65))
                .frame(width: cellW, height: 36)
                .background {
                    if active {
                        // Lit state: the mode color fills the keycap
                        RoundedRectangle(cornerRadius: 7)
                            .fill(controlMode.tint.opacity(0.85))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7)
                                    .strokeBorder(Color.black.opacity(0.6), lineWidth: 1)
                            )
                    } else {
                        KeycapSurface(corner: 7)
                    }
                }
        }
        .buttonStyle(PressFeedbackStyle())
    }
}

/// Immediate visual acknowledgement on touch — buttons inside a scroll
/// view otherwise show nothing until the delayed touch arrives.
struct PressFeedbackStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .brightness(configuration.isPressed ? 0.18 : 0)
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

private struct ClipCell: View {
    @Environment(LiveController.self) private var live
    let track: TrackState
    let scene: Int
    let cellW: CGFloat
    let rowH: CGFloat
    /// Opens the Warp & Pitch sheet for this cell (audio clips only).
    let onWarpEdit: () -> Void
    @State private var blinking = false

    private var clip: ClipState? {
        guard live.clips.indices.contains(track.id),
              live.clips[track.id].indices.contains(scene) else { return nil }
        return live.clips[track.id][scene]
    }

    private var isPlaying: Bool { track.playingSlotIndex == scene }
    private var isTriggered: Bool { clip?.isTriggered == true }
    private var isRecording: Bool { clip?.isRecording == true }

    private var ring: Color {
        if isRecording { return .red }
        // Queued: green for launch, red when the press will record
        // (empty slot on an armed track)
        if isTriggered { return track.arm && clip?.hasClip != true ? .red : .green }
        return isPlaying ? .green : .clear
    }

    /// With a clip: flat Live-color fill. Empty: a dark LED-well-style
    /// inset; on an armed track it takes Launchpad's dim red cue —
    /// pressing one records into it.
    @ViewBuilder private var cellBackground: some View {
        if clip?.hasClip == true {
            RoundedRectangle(cornerRadius: 7)
                .fill(clip?.color ?? .gray)
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .strokeBorder(Color.black.opacity(0.25), lineWidth: 1)
                )
        } else {
            // Light chassis: the hand-rolled edges soften like the keycaps
            // did — 50-55% black on a pale slot reads as marker outline.
            let light = ThemeStore.shared.current.isLight
            RoundedRectangle(cornerRadius: 7)
                .fill(Color.hwEmptySlot)
                .overlay(
                    // Inner shade — filter-free: a blurred stroke on every
                    // empty slot (tracks × 24 scenes, non-lazy grid) is a
                    // per-frame Gaussian pass during scroll and blinks
                    RoundedRectangle(cornerRadius: 7)
                        .inset(by: 1)
                        .strokeBorder(LinearGradient(
                            colors: [.black.opacity(light ? 0.16 : 0.55), .clear],
                            startPoint: .top, endPoint: .bottom), lineWidth: 2)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .strokeBorder(Color.black.opacity(light ? 0.22 : 0.5), lineWidth: 1)
                )
                .overlay {
                    if track.arm {
                        // Same recipe as the stop-all cell so the armed
                        // "press to record" cue stays clearly visible
                        RoundedRectangle(cornerRadius: 7)
                            .fill(Color.red.opacity(0.18))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7)
                                    .strokeBorder(Color.red.opacity(0.4), lineWidth: 1)
                            )
                    }
                }
        }
    }

    var body: some View {
        Button {
            if clip?.hasClip == true {
                Haptics.launch()
                live.fireClip(track: track.id, scene: scene)
            } else if track.arm {
                // Empty slot on an armed track records into it, Launchpad-style
                Haptics.launch()
                live.fireSlot(track: track.id, scene: scene)
            } else {
                Haptics.tick()
                live.stopTrack(track.id)
            }
        } label: {
            ZStack(alignment: .leading) {
                cellBackground
                if clip?.hasClip == true {
                    HStack(spacing: 4) {
                        Image(systemName: isRecording ? "record.circle"
                              : isPlaying ? "speaker.wave.2.fill" : "play.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.black.opacity(0.85))
                        Text(clip?.name ?? "")
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                            .foregroundStyle(Color.black.opacity(0.9))
                    }
                    .padding(.horizontal, 6)
                }
            }
            .frame(width: cellW, height: rowH)
            // Queued/recording blink, Launchpad-style. Value-keyed so the
            // repeatForever survives unrelated state changes.
            .opacity(blinking ? 0.45 : 1)
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(ring, lineWidth: isRecording ? 2.5 : 2)
            )
            .animation(blinking
                ? .easeInOut(duration: 0.3).repeatForever(autoreverses: true)
                : .easeOut(duration: 0.15),
                value: blinking)
            .onAppear { blinking = isTriggered || isRecording }
            .onChange(of: isTriggered || isRecording) { _, active in
                blinking = active
            }
        }
        .buttonStyle(PressFeedbackStyle())
        .contextMenu {
            Button {
                live.selectClipSlot(track: track.id, scene: scene)
            } label: {
                Label("Select in Live", systemImage: "scope")
            }
            if clip?.hasClip == true {
                Button {
                    live.duplicateClip(track: track.id, scene: scene)
                } label: {
                    Label("Duplicate Below", systemImage: "plus.square.on.square")
                }
                Button {
                    live.doubleClipLoop(track: track.id, scene: scene)
                } label: {
                    Label("Double Loop Length", systemImage: "arrow.left.and.right.square")
                }
                // Audio clips only: MIDI clips have no warp/pitch/gain, and
                // AbletonOSC answers nil for them.
                if clip?.isMidi == false {
                    Button {
                        onWarpEdit()
                    } label: {
                        Label("Warp & Pitch…", systemImage: "waveform")
                    }
                }
                // Note quantise only applies to MIDI clips — quantizing an
                // audio clip re-warps the take, which isn't what this says.
                if clip?.isMidi == true {
                    Button {
                        live.quantizeClip(track: track.id, scene: scene)
                    } label: {
                        Label("Quantise Clip", systemImage: "wand.and.stars")
                    }
                }
                Button(role: .destructive) {
                    live.deleteClip(track: track.id, scene: scene)
                } label: {
                    Label("Delete Clip", systemImage: "trash")
                }
            }
        }
    }
}

/// Warp & Pitch editor for one audio clip — remote control of the
/// stretching Live already does (clip warp, transpose, gain), riding the
/// AbletonOSC clip API with two-way sync while open. The sound never
/// leaves the Mac; this panel just reaches it from the couch.
struct ClipWarpSheet: View {
    @Environment(LiveController.self) private var live
    let track: Int
    let scene: Int

    /// Live's Clip.warp_mode enum, minus 5 (legacy REX — read-only).
    private static let modes: [(value: Int, name: String)] = [
        (0, "Beats"), (1, "Tones"), (2, "Texture"),
        (3, "Re-Pitch"), (4, "Complex"), (6, "Complex Pro"),
    ]

    private var modeName: String {
        Self.modes.first { $0.value == live.warpEdit.warpMode }?.name
            ?? (live.warpEdit.warpMode == 5 ? "REX" : "—")
    }

    private var clip: ClipState? {
        guard live.clips.indices.contains(track),
              live.clips[track].indices.contains(scene) else { return nil }
        return live.clips[track][scene]
    }

    private func pitchButton(_ delta: Int, _ label: String) -> some View {
        Button {
            Haptics.tick()
            live.setClipPitchCoarse(live.warpEdit.pitchCoarse + delta)
        } label: {
            Text(label)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .frame(width: 40, height: 32)
                .foregroundStyle(.primary.opacity(0.7))
                .background(KeycapSurface(corner: 6))
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(clip?.color ?? .gray)
                    .frame(width: 16, height: 16)
                VStack(alignment: .leading, spacing: 1) {
                    Text(clip?.name.isEmpty == false ? clip!.name : "Clip \(scene + 1)")
                        .font(.headline)
                        .lineLimit(1)
                    Text(live.tracks.indices.contains(track) && !live.tracks[track].name.isEmpty
                         ? live.tracks[track].name : "Track \(track + 1)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if !live.warpEdit.loaded {
                    Text(live.isConnected ? "Syncing…" : "Not connected")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 12)

            Divider().overlay(Color.wvuGold.opacity(0.3))

            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    MicroLabel("Warp")
                        .frame(width: 44, alignment: .leading)
                    HardwareToggle(
                        selection: Binding(get: { live.warpEdit.warping },
                                           set: { live.setClipWarping($0) }),
                        options: [(false, "Off"), (true, "On")])
                    Spacer()
                    MicroLabel("Mode")
                    Menu {
                        ForEach(Self.modes, id: \.value) { mode in
                            Button {
                                live.setClipWarpMode(mode.value)
                            } label: {
                                if live.warpEdit.warpMode == mode.value {
                                    Label(mode.name, systemImage: "checkmark")
                                } else {
                                    Text(mode.name)
                                }
                            }
                        }
                    } label: {
                        LEDText(modeName, size: 12)
                            .padding(.horizontal, 10)
                            .frame(height: 32)
                            .background(LEDWell(corner: 6))
                    }
                    // Warp mode only means something while warping is on.
                    .disabled(!live.warpEdit.warping)
                    .opacity(live.warpEdit.warping ? 1 : 0.4)
                }

                HStack(spacing: 6) {
                    MicroLabel("Pitch")
                        .frame(width: 44, alignment: .leading)
                    pitchButton(-12, "-12")
                    pitchButton(-1, "-1")
                    LEDText(String(format: "%+d st", live.warpEdit.pitchCoarse),
                            size: 13, weight: .bold)
                        .frame(width: 64, height: 32)
                        .background(LEDWell(corner: 6))
                    pitchButton(1, "+1")
                    pitchButton(12, "+12")
                    Spacer()
                }

                HStack(spacing: 10) {
                    MicroLabel("Fine")
                        .frame(width: 44, alignment: .leading)
                    HardwareHFader(
                        value: Binding(get: { Double(live.warpEdit.pitchFine) },
                                       set: { live.setClipPitchFine(Float($0)) }),
                        range: -50...50)
                        .frame(maxWidth: 260)
                    LEDText(String(format: "%+.0f ct", live.warpEdit.pitchFine),
                            size: 12)
                        .frame(width: 58, height: 32)
                        .background(LEDWell(corner: 6))
                    Spacer()
                }

                HStack(spacing: 10) {
                    MicroLabel("Gain")
                        .frame(width: 44, alignment: .leading)
                    // Live's gain is a 0…1 slider value; the fader rounds
                    // to integers, so it runs 0…100 and maps down.
                    HardwareHFader(
                        value: Binding(get: { Double(live.warpEdit.gain) * 100 },
                                       set: { live.setClipGain(Float($0 / 100)) }),
                        range: 0...100)
                        .frame(maxWidth: 260)
                    LEDText(live.warpEdit.gainLabel.isEmpty ? "—" : live.warpEdit.gainLabel,
                            size: 12)
                        .minimumScaleFactor(0.7)
                        .frame(width: 58, height: 32)
                        .background(LEDWell(corner: 6))
                    Spacer()
                }
            }
            .padding(16)

            Spacer(minLength: 0)
        }
        .background(Color.wvuNavy)
    }
}
