import SwiftUI

/// PERFORM: big macro dials plus an assignable X/Y pad for the selected
/// track's device — Live's rack macros as a performance surface. Slice a
/// loop to a Drum Rack and this is the app's Slicex answer; on any other
/// rack it's the macro page touch controllers charge for.
struct PerformView: View {
    @Environment(LiveController.self) private var live

    /// X/Y pad assignments: indices into the visible macro list, persisted
    /// across launches. Index-based on purpose — "first two macros" is the
    /// convention racks are mapped around.
    @AppStorage("performXParam") private var xParam = 0
    @AppStorage("performYParam") private var yParam = 1

    /// Skip parameter 0 ("Device On"); racks surface Macros 1–8 next.
    private var macros: [LiveController.DeviceParam] {
        Array(live.deviceParams.dropFirst().prefix(8))
    }

    var body: some View {
        VStack(spacing: 10) {
            TrackChipRow()
            if live.selectedTrack < 0 {
                LiveEmptyState(title: "Select a Track", icon: "dial.high")
            } else if macros.isEmpty {
                LiveEmptyState(title: "No Device", icon: "dial.high")
            } else {
                DeviceChipRow()
                GeometryReader { geo in
                    let wide = geo.size.width >= 680
                    if wide {
                        HStack(alignment: .top, spacing: 14) {
                            MacroDialGrid(macros: macros, columns: 4)
                                .frame(width: geo.size.width * 0.56)
                            XYPadPanel(macros: macros, xParam: $xParam, yParam: $yParam)
                        }
                        .padding(.horizontal)
                    } else {
                        ScrollView {
                            VStack(spacing: 14) {
                                MacroDialGrid(macros: macros, columns: 2)
                                XYPadPanel(macros: macros, xParam: $xParam, yParam: $yParam)
                                    .frame(height: 280)
                            }
                            .padding(.horizontal)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .refreshable { live.refresh() }
    }
}

/// Track selector so the tab stands alone — no trip to the Mixer to aim
/// the macros. Tap selects (never toggles off: Perform with nothing
/// selected is a dead surface).
private struct TrackChipRow: View {
    @Environment(LiveController.self) private var live

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(live.tracks) { track in
                    let isOn = live.selectedTrack == track.id
                    Button {
                        Haptics.tick()
                        if live.selectedTrack != track.id {
                            live.selectTrack(track.id)
                        }
                    } label: {
                        Text(track.name.isEmpty ? "Track \(track.id + 1)" : track.name)
                            .font(.system(size: 11, weight: .bold))
                            .lineLimit(1)
                            .padding(.horizontal, 10)
                            .frame(height: 26)
                            .background(track.color.opacity(isOn ? 1 : 0.35))
                            .foregroundStyle(Color.black.opacity(isOn ? 0.9 : 0.6))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .strokeBorder(isOn ? Color.wvuGold : .clear, lineWidth: 1.5)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal)
        }
        .helpTap(.performTracks)
    }
}

/// The selected track's device chain — same chips as the Mixer's device
/// panel, so the dials can aim at any device, not just the first rack.
private struct DeviceChipRow: View {
    @Environment(LiveController.self) private var live

    var body: some View {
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
                            .frame(height: 26)
                            .background {
                                if isOn {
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
    }
}

private struct MacroDialGrid: View {
    let macros: [LiveController.DeviceParam]
    let columns: Int

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12),
                                 count: columns),
                  spacing: 12) {
            ForEach(macros) { param in
                MacroDial(param: param)
            }
        }
        .helpTap(.performDials)
    }
}

/// One macro as hardware: a 270° LED arc around an inset well, value
/// readout in the center, name beneath. Drag vertically — relative to the
/// value at touch-down, full range over 150pt, like a real encoder.
private struct MacroDial: View {
    @Environment(LiveController.self) private var live
    let param: LiveController.DeviceParam
    @State private var dragStart: Float?

    private var frac: Double {
        let span = max(param.max - param.min, 0.0001)
        return Double(min(max((param.value - param.min) / span, 0), 1))
    }

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                // Track arc, then the lit arc: 270° sweep opening at the
                // bottom, the convention every hardware knob follows.
                Circle()
                    .trim(from: 0, to: 0.75)
                    .stroke(Color.primary.opacity(0.15),
                            style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(135))
                Circle()
                    .trim(from: 0, to: 0.75 * frac)
                    .stroke(Color.wvuLEDInk,
                            style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(135))
                    .shadow(color: Color.wvuLEDInk.opacity(0.55), radius: 4)
                Circle()
                    .fill(Color.clear)
                    .background(LEDWell(corner: 60).clipShape(Circle()))
                    .padding(10)
                LEDText("\(Int((frac * 100).rounded()))", size: 16, weight: .bold)
            }
            .aspectRatio(1, contentMode: .fit)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { g in
                        if dragStart == nil { dragStart = param.value }
                        let span = max(param.max - param.min, 0.0001)
                        let delta = Float(-g.translation.height / 150) * span
                        let value = min(max((dragStart ?? 0) + delta, param.min), param.max)
                        live.setDeviceParam(param.id, value)
                    }
                    .onEnded { _ in dragStart = nil }
            )
            MicroLabel(param.name)
                .lineLimit(1)
        }
    }
}

/// Assignable X/Y performance pad: one finger drives two macros at once —
/// the surface Live doesn't have. Assignments live in the menus above it.
private struct XYPadPanel: View {
    @Environment(LiveController.self) private var live
    let macros: [LiveController.DeviceParam]
    @Binding var xParam: Int
    @Binding var yParam: Int

    private func param(_ index: Int) -> LiveController.DeviceParam? {
        macros.indices.contains(index) ? macros[index] : nil
    }

    private func frac(_ p: LiveController.DeviceParam) -> CGFloat {
        let span = max(p.max - p.min, 0.0001)
        return CGFloat(min(max((p.value - p.min) / span, 0), 1))
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                AxisMenu(axis: "X", selection: $xParam, macros: macros)
                AxisMenu(axis: "Y", selection: $yParam, macros: macros)
            }
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                let x = param(xParam).map(frac) ?? 0.5
                let y = param(yParam).map(frac) ?? 0.5
                ZStack {
                    LEDWell(corner: 12)
                    // Quarter grid, the FL/touchAble idiom
                    Path { p in
                        for i in 1..<4 {
                            let gx = w * CGFloat(i) / 4
                            p.move(to: CGPoint(x: gx, y: 0))
                            p.addLine(to: CGPoint(x: gx, y: h))
                            let gy = h * CGFloat(i) / 4
                            p.move(to: CGPoint(x: 0, y: gy))
                            p.addLine(to: CGPoint(x: w, y: gy))
                        }
                    }
                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                    // Crosshair puck at the current values; Y is inverted
                    // (up = more), matching every synth X/Y surface.
                    Circle()
                        .strokeBorder(Color.wvuLEDInk, lineWidth: 2)
                        .background(Circle().fill(Color.wvuLEDInk.opacity(0.25)))
                        .frame(width: 28, height: 28)
                        .shadow(color: Color.wvuLEDInk.opacity(0.6), radius: 5)
                        .position(x: x * w, y: (1 - y) * h)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { g in
                            let fx = Float(min(max(g.location.x / max(w, 1), 0), 1))
                            let fy = Float(min(max(1 - g.location.y / max(h, 1), 0), 1))
                            if let px = param(xParam) {
                                live.setDeviceParam(px.id, px.min + fx * (px.max - px.min))
                            }
                            if let py = param(yParam), yParam != xParam {
                                live.setDeviceParam(py.id, py.min + fy * (py.max - py.min))
                            }
                        }
                )
            }
            .helpTap(.performXY)
        }
    }
}

/// One axis assignment: "X · MACRO NAME" over the macro list.
private struct AxisMenu: View {
    let axis: String
    @Binding var selection: Int
    let macros: [LiveController.DeviceParam]

    var body: some View {
        Menu {
            ForEach(macros.indices, id: \.self) { i in
                Button {
                    Haptics.tick()
                    selection = i
                } label: {
                    if i == selection {
                        Label(macros[i].name, systemImage: "checkmark")
                    } else {
                        Text(macros[i].name)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(axis)
                    .font(.system(size: 10, weight: .heavy))
                    .foregroundStyle(Color.wvuGold)
                Text(macros.indices.contains(selection)
                     ? macros[selection].name.uppercased() : "—")
                    .font(.system(size: 10, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .frame(height: 24)
            .frame(maxWidth: .infinity)
            .background(KeycapSurface(corner: 6))
        }
        .buttonStyle(.plain)
    }
}
