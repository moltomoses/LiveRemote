import SwiftUI

struct MixerView: View {
    @Environment(LiveController.self) private var live

    var body: some View {
        Group {
            if live.tracks.isEmpty {
                LiveEmptyState(title: "No Tracks", icon: "slider.vertical.3")
            } else {
                // One top-level GeometryReader so the available height (and the
                // tab-bar underlap inset) is known on the very first layout
                // pass. The height is pinned on the ScrollView itself, not just
                // its content: a content-only frame change inside an unchanged
                // scroll viewport is what failed to re-layout on cold launch.
                GeometryReader { geo in
                    let panelHeight: CGFloat = live.selectedTrack >= 0 ? DevicePanel.height : 0
                    let stripHeight = max(240, geo.size.height - geo.safeAreaInsets.bottom - panelHeight)
                    VStack(spacing: 0) {
                        ScrollView(.horizontal) {
                            HStack(alignment: .center, spacing: 16) {
                                ForEach(live.tracks) { track in
                                    // Sends need vertical room; on squat
                                    // layouts (iPhone landscape) they yield
                                    // to the fader rather than clip it.
                                    TrackStrip(track: track,
                                               showSends: stripHeight >= 320)
                                }
                            }
                            .padding(.horizontal)
                            .padding(.vertical, 8)
                            .frame(height: stripHeight)
                            .padding(.top, geo.safeAreaInsets.top)
                        }
                        .frame(height: stripHeight)
                        // iPadOS 26 floats the tab bar at the top: the inset is
                        // already consumed above this view, but it still
                        // propagates into the ScrollView, which would shove the
                        // content down inside the pinned frame and clip the
                        // bottom of every strip. Ignore the spurious inset (the
                        // frame expands up by exactly that amount) and push the
                        // content back below the bar with explicit padding.
                        // Both are no-ops on iPhone, where the top inset is 0.
                        .ignoresSafeArea(.container, edges: .top)
                        if live.selectedTrack >= 0 {
                            DevicePanel()
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.clear)
        .refreshable { live.refresh() }
        .onAppear {
            if ProcessInfo.processInfo.environment["SELECT_TRACK"] == "1" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    live.selectTrack(0)
                }
            }
        }
    }
}

/// One mixer channel: a machined chassis panel holding the track's name
/// chip, pan pot, volume fader, and M/S/arm keycaps (hardware spec 3c).
private struct TrackStrip: View {
    @Environment(LiveController.self) private var live
    let track: TrackState
    let showSends: Bool

    var body: some View {
        VStack(spacing: 10) {
            // Name chip in the track's Live color — tap selects the track
            // in Live (browser loads target the selection)
            Text(track.name.isEmpty ? "Track \(track.id + 1)" : track.name)
                .font(.system(size: 12, weight: .bold))
                .lineLimit(1)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity)
                .frame(height: 28)
                .background(track.color)
                .foregroundStyle(Color.black.opacity(0.9))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .onTapGesture { Haptics.tick(); live.selectTrack(track.id) }

            // Routing: Live's MIDI/Audio From and Audio/MIDI To, set from
            // the popovers. On MIDI tracks the input channel choice also
            // drives the app's own send channel.
            HStack(spacing: 6) {
                RoutingControl(track: track.id, direction: .input)
                    .helpTap(.mixerMidiChannel)
                RoutingControl(track: track.id, direction: .output)
                    .helpTap(.mixerOutRouting)
            }

            // Pan — double-tap to recenter
            VStack(alignment: .leading, spacing: 5) {
                MicroLabel("Pan")
                PanSlider(
                    value: Binding(
                        get: { track.pan },
                        set: { live.setPan(track: track.id, $0) }
                    )
                )
                .helpTap(.mixerPan)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Send levels into the return tracks (A, B, ...) — hidden when
            // the set has no returns or the script predates the endpoint
            if showSends, !live.returnNames.isEmpty {
                VStack(spacing: 4) {
                    ForEach(Array(live.returnNames.prefix(4).enumerated()),
                            id: \.offset) { s, _ in
                        HStack(spacing: 6) {
                            MicroLabel(String(Character(UnicodeScalar(UInt8(65 + s)))))
                                .frame(width: 12, alignment: .leading)
                            SendSlider(value: Binding(
                                get: {
                                    let sends = live.sendValues[track.id] ?? []
                                    return sends.indices.contains(s) ? sends[s] : 0
                                },
                                set: { live.setSend(track: track.id, send: s, $0) }
                            ))
                        }
                    }
                }
                .helpTap(.mixerSends)
            }

            // Fills all remaining strip height — the strip row itself is
            // pinned to the visible area, so this can't overflow the screen
            VolumeFader(
                value: Binding(
                    get: { track.volume },
                    set: { live.setVolume(track: track.id, $0) }
                )
            )
            .frame(maxHeight: .infinity)
            .helpTap(.mixerFader)

            HStack(spacing: 6) {
                StripToggle(label: "M", isOn: track.mute, onColor: .orange) {
                    live.toggleMute(track: track.id)
                }
                StripToggle(label: "S", isOn: track.solo, onColor: .blue) {
                    live.toggleSolo(track: track.id)
                }
                // Arm reads as a record dot, not a glyph
                StripToggle(label: nil, isOn: track.arm, onColor: .red) {
                    live.toggleArm(track: track.id)
                }
            }
        }
        .padding(12)
        .frame(width: 150)
        // shadowed: false — a drop-shadow filter per strip re-renders on
        // every scrolled frame of the horizontal row
        .background(PanelSurface(corner: 12, shadowed: false))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(live.selectedTrack == track.id ? Color.wvuGold : .clear,
                              lineWidth: 2)
        )
    }
}

/// Which half of Live's routing section a control edits.
private enum RoutingDirection { case input, output }

/// Half-width routing button: IN reads back the channel Live's track
/// listens on ("IN CH 2", "IN ALL", audio "IN 1/2") and lights gold while
/// the app is retargeting its output there (designated + selected); OUT
/// shows the destination ("OUT MAIN", "OUT A-REVERB"). Tap opens the
/// matching routing popover.
private struct RoutingControl: View {
    @Environment(LiveController.self) private var live
    @Environment(MIDIEngine.self) private var midi
    let track: Int
    let direction: RoutingDirection
    @State private var showPopover = false

    /// "Ch. 2" → "CH 2", "All Channels" → "ALL"; audio names ("1/2") as-is.
    static func shortChannel(_ name: String) -> String {
        if name == "All Channels" { return "ALL" }
        if name.hasPrefix("Ch. ") { return "CH " + name.dropFirst(4) }
        return name.uppercased()
    }

    var body: some View {
        let r = live.routing[track]
        let designated = midi.channel(forTrack: track)
        let label: String
        let glow: Bool
        let dim: Bool
        switch direction {
        case .input:
            let liveChannel = r?.inputChannel ?? ""
            label = liveChannel.isEmpty
                ? (designated.map { "IN CH \($0)" } ?? "IN —")
                : "IN " + Self.shortChannel(liveChannel)
            glow = designated != nil && live.resolvedSelectedTrack == track
            dim = liveChannel.isEmpty && designated == nil
        case .output:
            let type = r?.outputType ?? ""
            label = type.isEmpty ? "OUT —" : "OUT " + type.uppercased()
            glow = false
            dim = type.isEmpty
        }
        return Button {
            Haptics.tick()
            switch direction {
            case .input: live.queryInputRouting(track: track)
            case .output: live.queryOutputRouting(track: track)
            }
            showPopover = true
        } label: {
            LEDText(label, size: 9, weight: .bold, glow: glow, dim: dim)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .frame(height: 26)
                .background(LEDWell(corner: 6))
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showPopover, arrowEdge: .top) {
            RoutingPopover(track: track, direction: direction)
                .presentationCompactAdaptation(.popover)
        }
    }
}

/// Mini send-level slider: a 5pt LED track, drag anywhere to set the
/// level absolutely, double-tap to zero. Reach beats knob ballistics at
/// this size — it's the strip's third hand, not a precision trim.
private struct SendSlider: View {
    @Binding var value: Float

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            LEDTrack(level: Double(min(max(value, 0), 1)), thickness: 5)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 2)
                        .onChanged { g in
                            value = Float(min(max(g.location.x / max(w, 1), 0), 1))
                        }
                )
                .simultaneousGesture(
                    TapGesture(count: 2).onEnded {
                        value = 0
                        Haptics.tick()
                    }
                )
        }
        .frame(height: 14)
    }
}

/// Live's routing section for one track, editable from the iPad. Input:
/// port (MIDI From / Audio From), channel, and monitor state — on MIDI
/// tracks, picking a channel also designates the app's send channel so
/// the strip and Live can't drift apart. Output: destination and channel
/// (Audio To / MIDI To) — Main and sends-only report no channels, so the
/// grid hides exactly like Live's second chooser.
private struct RoutingPopover: View {
    @Environment(LiveController.self) private var live
    @Environment(MIDIEngine.self) private var midi
    let track: Int
    let direction: RoutingDirection

    private var state: LiveController.RoutingState {
        live.routing[track] ?? LiveController.RoutingState()
    }

    private var trackName: String {
        guard let t = live.tracks.first(where: { $0.id == track }) else {
            return "Track \(track + 1)"
        }
        return t.name.isEmpty ? "Track \(t.id + 1)" : t.name
    }

    private var header: String {
        switch direction {
        case .input:
            return state.hasMidiInput ? "MIDI From · \(trackName)"
                                      : "Audio From · \(trackName)"
        case .output:
            return "Output · \(trackName)"
        }
    }

    private var loaded: Bool {
        direction == .input ? state.detailLoaded : state.outDetailLoaded
    }
    private var types: [String] {
        direction == .input ? state.availableTypes : state.availableOutTypes
    }
    private var currentType: String {
        direction == .input ? state.inputType : state.outputType
    }
    /// Blank channel names mean "no second chooser" (Main, Sends Only).
    private var channels: [String] {
        let list = direction == .input ? state.availableChannels
                                       : state.availableOutChannels
        return list.filter { !$0.isEmpty }
    }
    private var currentChannel: String {
        direction == .input ? state.inputChannel : state.outputChannel
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            MicroLabel(header)

            if !loaded {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 60)
            } else {
                // Port / destination — Live's first routing dropdown
                Menu {
                    ForEach(types, id: \.self) { name in
                        Button {
                            Haptics.tick()
                            switch direction {
                            case .input: live.setInputRoutingType(track: track, name)
                            case .output: live.setOutputRoutingType(track: track, name)
                            }
                        } label: {
                            if name == currentType {
                                Label(name, systemImage: "checkmark")
                            } else {
                                Text(name)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(currentType.isEmpty ? "—" : currentType)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .frame(maxWidth: .infinity)
                    .background(KeycapSurface(corner: 7))
                }
                .buttonStyle(.plain)

                // Channel — Live's second dropdown, as a chip grid. MIDI
                // input channels are compact ("ALL", 1–16, fixed 6-up);
                // output destinations can be long names, so they flow.
                if !channels.isEmpty {
                    let compact = channels.allSatisfy {
                        $0 == "All Channels" || $0.hasPrefix("Ch. ") || $0.count <= 5
                    }
                    LazyVGrid(columns: compact
                                ? Array(repeating: GridItem(.flexible(), spacing: 6), count: 6)
                                : [GridItem(.adaptive(minimum: 84), spacing: 6)],
                              spacing: 6) {
                        ForEach(channels, id: \.self) { name in
                            let isOn = name == currentChannel
                            Button {
                                Haptics.tick()
                                switch direction {
                                case .input:
                                    live.setInputRoutingChannel(track: track, name)
                                    syncDesignation(to: name)
                                case .output:
                                    live.setOutputRoutingChannel(track: track, name)
                                }
                            } label: {
                                Text(name == "All Channels"
                                     ? "ALL"
                                     : name.replacingOccurrences(of: "Ch. ", with: ""))
                                    .font(.system(size: 11, weight: .bold))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.6)
                                    .foregroundStyle(isOn ? Color.wvuGold : .primary.opacity(0.6))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 28)
                                    .background {
                                        if isOn {
                                            LEDWell(corner: 6)
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 6)
                                                        .strokeBorder(Color.wvuGold.opacity(0.35),
                                                                      lineWidth: 1)
                                                )
                                        } else {
                                            KeycapSurface(corner: 6)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if direction == .input {
                // Monitor — In / Auto / Off, exactly Live's radio group
                MicroLabel("Monitor")
                HStack(spacing: 6) {
                    ForEach(Array(["IN", "AUTO", "OFF"].enumerated()), id: \.offset) { i, name in
                        let isOn = state.monitor == i
                        Button {
                            Haptics.tick()
                            live.setMonitorState(track: track, i)
                        } label: {
                            Text(name)
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(isOn ? Color.black.opacity(0.85)
                                                      : .primary.opacity(0.6))
                                .frame(maxWidth: .infinity)
                                .frame(height: 28)
                                .background {
                                    if isOn {
                                        RoundedRectangle(cornerRadius: 7)
                                            .fill(Color.wvuGold)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 7)
                                                    .strokeBorder(Color.black.opacity(0.6),
                                                                  lineWidth: 1)
                                            )
                                    } else {
                                        KeycapSurface(corner: 7)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }

                if state.hasMidiInput {
                    Text("The app's keys, pads and sequencer follow the channel picked here while this track is selected.")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                }
            }
        }
        .padding(14)
        .frame(width: 300)
    }

    /// Keeps the app's send-channel designation in step with Live's input
    /// channel on MIDI tracks: "Ch. N" designates N, "All Channels" clears
    /// (any channel reaches the track, so the default passthrough is right).
    private func syncDesignation(to name: String) {
        guard state.hasMidiInput else { return }
        if name.hasPrefix("Ch. "), let n = Int(name.dropFirst(4)) {
            midi.setChannel(n, forTrack: track)
        } else {
            midi.setChannel(nil, forTrack: track)
        }
    }
}

/// Horizontal pan pot: 5pt inset track with a center detent tick and a
/// 16×16 keycap thumb. THUMB-drag only, relative to the value at touch-down
/// — the old UISlider behaved that way, and a track-wide drag would both
/// hijack the strips' horizontal scrolling and teleport the pan to wherever
/// a scroll swipe happened to land. Double-tap anywhere recenters.
private struct PanSlider: View {
    @Binding var value: Float   // -1 ... 1
    @State private var dragStart: Float?

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let frac = CGFloat(min(max((value + 1) / 2, 0), 1))
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.wvuLED)
                    .overlay(Capsule().strokeBorder(Color.black.opacity(0.7), lineWidth: 1))
                    .frame(height: 5)
                    .frame(maxWidth: .infinity)
                    // Center detent tick
                    .overlay(
                        Rectangle()
                            .fill(Color.white.opacity(0.25))
                            .frame(width: 1, height: 4)
                    )
                KeycapThumb(width: 16, height: 16)
                    // Generous finger target around the 16pt visual
                    .frame(width: 44, height: 16)
                    .contentShape(Rectangle())
                    .highPriorityGesture(
                        DragGesture(minimumDistance: 2)
                            .onChanged { g in
                                if dragStart == nil { dragStart = value }
                                let delta = Float(g.translation.width / max(w - 16, 1)) * 2
                                value = min(max((dragStart ?? 0) + delta, -1), 1)
                            }
                            .onEnded { _ in dragStart = nil }
                    )
                    .offset(x: (w - 16) * frac - 14)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .simultaneousGesture(
                TapGesture(count: 2).onEnded {
                    value = 0
                    Haptics.tick()
                }
            )
        }
        .frame(height: 16)
    }
}

/// Parameter sliders for the selected track's devices — the Logic Remote
/// "Smart Controls" equivalent, driven by Live's device API.
private struct DevicePanel: View {
    static let height: CGFloat = 270

    @Environment(LiveController.self) private var live

    // Skip parameter 0 ("Device On") and keep the panel manageable
    private var visibleParams: [LiveController.DeviceParam] {
        Array(live.deviceParams.dropFirst().prefix(12))
    }

    private var selectedTrackName: String {
        guard let track = live.tracks.first(where: { $0.id == live.selectedTrack }) else {
            return "Track \(live.selectedTrack + 1)"
        }
        return track.name.isEmpty ? "Track \(track.id + 1)" : track.name
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            MicroLabel("Devices · \(selectedTrackName)")
                .padding(.horizontal)
                .helpTap(.mixerDevices)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(live.deviceNames.indices, id: \.self) { i in
                        let isOn = live.selectedDevice == i
                        Button {
                            Haptics.tick()
                            live.selectDevice(i)
                        } label: {
                            Text(live.deviceNames[i])
                                .font(.system(size: 12, weight: .bold))
                                .lineLimit(1)
                                .foregroundStyle(isOn ? Color.wvuGold : .primary.opacity(0.6))
                                .padding(.horizontal, 12)
                                .frame(height: 28)
                                .background {
                                    if isOn {
                                        // Active device sits in a lit LED well
                                        LEDWell(corner: 7)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 7)
                                                    .strokeBorder(Color.wvuGold.opacity(0.35),
                                                                  lineWidth: 1)
                                            )
                                    } else {
                                        KeycapSurface(corner: 7)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }

            if live.deviceNames.isEmpty {
                Text("No devices on this track")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 16)],
                              spacing: 10) {
                        ForEach(visibleParams) { param in
                            ParamSlider(param: param)
                        }
                    }
                    .padding(.horizontal)
                }
            }
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(PanelSurface(corner: 12))
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
        .frame(height: Self.height)
    }
}

/// One device parameter: 10pt name over a 6pt inset LED track with an
/// amber fill and a 16×16 keycap thumb. Drag anywhere on the track — the
/// value follows the finger.
private struct ParamSlider: View {
    @Environment(LiveController.self) private var live
    let param: LiveController.DeviceParam

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(param.name)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.primary.opacity(0.55))
                .lineLimit(1)
            GeometryReader { geo in
                let w = geo.size.width
                let span = max(param.max - param.min, 0.0001)
                let frac = CGFloat(min(max((param.value - param.min) / span, 0), 1))
                ZStack(alignment: .leading) {
                    LEDTrack(level: Double(frac), thickness: 6)
                    KeycapThumb(width: 16, height: 16)
                        .offset(x: (w - 16) * frac)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 2)
                        .onChanged { g in
                            let f = Float(min(max(g.location.x / max(w, 1), 0), 1))
                            live.setDeviceParam(param.id, param.min + f * span)
                        }
                )
            }
            .frame(height: 20)
        }
    }
}

/// Mute / solo / arm keycap: raised hardware key when off; the on state
/// fills the cap in the function color with near-black content.
private struct StripToggle: View {
    /// Keycap legend; nil renders the 9pt arm dot instead.
    let label: String?
    let isOn: Bool
    let onColor: Color
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.tick()
            action()
        } label: {
            Group {
                if let label {
                    Text(label)
                        .font(.system(size: 12, weight: .bold))
                } else {
                    Circle()
                        .frame(width: 9, height: 9)
                }
            }
            .foregroundStyle(isOn ? AnyShapeStyle(Color.black.opacity(0.85))
                                  : AnyShapeStyle(.primary.opacity(0.6)))
            .frame(width: 34, height: 30)
            .background {
                if isOn {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(onColor)
                        .overlay(
                            RoundedRectangle(cornerRadius: 7)
                                .strokeBorder(Color.black.opacity(0.6), lineWidth: 1)
                        )
                        .shadow(color: onColor.opacity(0.5), radius: 4)
                } else {
                    KeycapSurface(corner: 7)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

/// Vertical fader. Live's volume range is 0...1 where 0.85 = 0 dB (unity).
/// Hardware skin: 9pt inset LED track with an amber fill up to the volume,
/// a unity marker line, and a keycap thumb riding the fill top.
struct VolumeFader: View {
    @Binding var value: Float
    @State private var dragStart: Float?

    private let thumbHeight: CGFloat = 26

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            let frac = CGFloat(min(max(value, 0), 1))
            ZStack(alignment: .bottom) {
                LEDTrack(level: Double(frac), vertical: true, thickness: 9)
                // Unity gain marker
                Rectangle()
                    .fill(Color.white.opacity(0.5))
                    .frame(height: 1)
                    .offset(y: -0.85 * h)
                KeycapThumb(width: 44, height: thumbHeight, vertical: true)
                    .offset(y: -(h - thumbHeight) * frac)
            }
            .frame(maxWidth: .infinity)
            // Live readout while scrubbing — the normalized fader position
            .overlay(alignment: .top) {
                if dragStart != nil {
                    LEDText("\(Int((value * 100).rounded()))%", size: 11, weight: .bold)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(LEDWell(corner: 6))
                        .padding(.top, 4)
                }
            }
            .contentShape(Rectangle())
            // minimumDistance 2 lets a stationary double-tap through to the
            // reset gesture while a real scrub still tracks immediately.
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { drag in
                        if dragStart == nil { dragStart = value }
                        let delta = Float(-drag.translation.height / h)
                        value = min(max((dragStart ?? 0) + delta, 0), 1)
                    }
                    .onEnded { _ in dragStart = nil }
            )
            // Double-tap snaps to unity (0 dB ≈ 0.85 in Live's volume range)
            .simultaneousGesture(
                TapGesture(count: 2).onEnded {
                    value = 0.85
                    Haptics.tick()
                }
            )
        }
        .frame(minHeight: 120)
    }
}
