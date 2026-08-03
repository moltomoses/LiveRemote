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

            // Pan — double-tap to recenter. The CH chip beside the label
            // designates the MIDI channel this track's instrument listens
            // on; selecting the track routes keys/pads/sequencer there.
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    MicroLabel("Pan")
                    Spacer(minLength: 4)
                    MidiChannelChip(track: track.id)
                        .helpTap(.mixerMidiChannel)
                }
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

/// LED chip designating the MIDI channel this track plays on. Tap for a
/// 1–16 picker (Off clears). While the track is selected, everything the
/// app sends — keys, pads, sequencer, arp, and forwarded hardware input —
/// goes out on the designated channel; it lights gold to say so. "—"
/// means no designation: channel 1, hardware input passed through as-is.
private struct MidiChannelChip: View {
    @Environment(LiveController.self) private var live
    @Environment(MIDIEngine.self) private var midi
    let track: Int

    var body: some View {
        let channel = midi.channel(forTrack: track)
        let isRouting = channel != nil && live.resolvedSelectedTrack == track
        Menu {
            Picker("MIDI Channel", selection: Binding(
                get: { channel ?? 0 },
                set: { Haptics.tick(); midi.setChannel($0 == 0 ? nil : $0, forTrack: track) }
            )) {
                Text("Off").tag(0)
                ForEach(1...16, id: \.self) { ch in
                    Text("Channel \(ch)").tag(ch)
                }
            }
        } label: {
            LEDText(channel.map { "CH \($0)" } ?? "CH —",
                    size: 9, weight: .bold, glow: isRouting, dim: channel == nil)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(LEDWell(corner: 4))
        }
        .buttonStyle(.plain)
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
