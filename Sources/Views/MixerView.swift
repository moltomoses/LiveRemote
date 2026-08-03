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
                                    TrackStrip(track: track)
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

            // Input routing: Live's MIDI From / Audio From for this track,
            // set directly from the popover. On MIDI tracks the channel
            // choice also drives the app's own send channel.
            RoutingControl(track: track.id)
                .helpTap(.mixerMidiChannel)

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

/// Full-width input-routing button: reads back the channel Live's track
/// actually listens on ("IN · CH 2", "IN · ALL", audio "IN · 1/2"); tap
/// opens the routing popover. Lights gold while the app is retargeting
/// its output to this track's channel (designated + selected).
private struct RoutingControl: View {
    @Environment(LiveController.self) private var live
    @Environment(MIDIEngine.self) private var midi
    let track: Int
    @State private var showPopover = false

    /// "Ch. 2" → "CH 2", "All Channels" → "ALL"; audio names ("1/2") as-is.
    static func shortChannel(_ name: String) -> String {
        if name == "All Channels" { return "ALL" }
        if name.hasPrefix("Ch. ") { return "CH " + name.dropFirst(4) }
        return name.uppercased()
    }

    var body: some View {
        let designated = midi.channel(forTrack: track)
        let liveChannel = live.routing[track]?.inputChannel ?? ""
        let isRouting = designated != nil && live.resolvedSelectedTrack == track
        let label = liveChannel.isEmpty
            ? (designated.map { "IN · CH \($0)" } ?? "IN · —")
            : "IN · " + Self.shortChannel(liveChannel)
        Button {
            Haptics.tick()
            live.queryInputRouting(track: track)
            showPopover = true
        } label: {
            LEDText(label, size: 10, weight: .bold, glow: isRouting,
                    dim: liveChannel.isEmpty && designated == nil)
                .frame(maxWidth: .infinity)
                .frame(height: 26)
                .background(LEDWell(corner: 6))
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showPopover, arrowEdge: .top) {
            RoutingPopover(track: track)
                .presentationCompactAdaptation(.popover)
        }
    }
}

/// Live's routing section for one track, editable from the iPad: input
/// port (MIDI From / Audio From), input channel, and monitor state. On
/// MIDI tracks, picking a channel also designates the app's send channel
/// so the strip and Live can't drift apart.
private struct RoutingPopover: View {
    @Environment(LiveController.self) private var live
    @Environment(MIDIEngine.self) private var midi
    let track: Int

    private var state: LiveController.RoutingState {
        live.routing[track] ?? LiveController.RoutingState()
    }

    private var trackName: String {
        guard let t = live.tracks.first(where: { $0.id == track }) else {
            return "Track \(track + 1)"
        }
        return t.name.isEmpty ? "Track \(t.id + 1)" : t.name
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            MicroLabel(state.hasMidiInput ? "MIDI From · \(trackName)"
                                          : "Audio From · \(trackName)")

            if !state.detailLoaded {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 60)
            } else {
                // Input port — Live's first routing dropdown
                Menu {
                    ForEach(state.availableTypes, id: \.self) { name in
                        Button {
                            Haptics.tick()
                            live.setInputRoutingType(track: track, name)
                        } label: {
                            if name == state.inputType {
                                Label(name, systemImage: "checkmark")
                            } else {
                                Text(name)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(state.inputType.isEmpty ? "—" : state.inputType)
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

                // Input channel — Live's second dropdown, as a chip grid
                if !state.availableChannels.isEmpty {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6),
                                             count: 6),
                              spacing: 6) {
                        ForEach(state.availableChannels, id: \.self) { name in
                            let isOn = name == state.inputChannel
                            Button {
                                Haptics.tick()
                                live.setInputRoutingChannel(track: track, name)
                                syncDesignation(to: name)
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
