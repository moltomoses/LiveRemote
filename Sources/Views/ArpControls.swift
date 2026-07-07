import SwiftUI

extension HelpInfo {
    static let arp = HelpInfo(
        title: "Arpeggiator",
        tap: "Cycles held keys and chord pads as a tempo-locked arpeggio. The LED chip sets rate, direction, and octave span.")
    static let noteRepeat = HelpInfo(
        title: "Note Repeat",
        tap: "Retriggers held pads on a tempo-locked grid — MPC-style rolls. The LED chip sets the rate.")
}

/// The OFF/ON switch for one arp style, bound to the engine's persisted flag.
struct ArpToggle: View {
    @Environment(ArpEngine.self) private var arp
    let style: ArpEngine.Style

    var body: some View {
        @Bindable var arp = arp
        HardwareToggle(selection: style == .cycle ? $arp.keysArpOn : $arp.padRepeatOn,
                       options: [(false, "Off"), (true, "On")])
            .helpTap(style == .cycle ? .arp : .noteRepeat)
    }
}

/// LED chip showing the current rate; tapping opens the settings popover.
/// `.cycle` surfaces also get direction and octave-span controls.
/// `arrowEdge` is the popover-arrow side: `.top` opens the panel below the
/// chip (header placements); pass `.bottom` when the chip sits near the
/// screen bottom (the Pads rail) so the panel opens upward instead of
/// landing offscreen — iOS honours the requested edge rather than flipping.
struct ArpRateChip: View {
    @Environment(ArpEngine.self) private var arp
    let showsCycleControls: Bool
    var arrowEdge: Edge = .top
    @State private var showSettings = false

    var body: some View {
        Button {
            Haptics.tick()
            showSettings = true
        } label: {
            LEDText(ArpEngine.rates[arp.rateIndex].label, size: 11, weight: .bold)
                .frame(width: 48, height: 32)
                .background(LEDWell(corner: 6))
        }
        .popover(isPresented: $showSettings, arrowEdge: arrowEdge) {
            ArpSettingsPopover(showsCycleControls: showsCycleControls)
                .presentationCompactAdaptation(.popover)
        }
    }
}

/// Label + switch + rate chip in a row — drops into the existing header
/// HStacks on both tabs.
struct ArpControlCluster: View {
    let label: String
    let style: ArpEngine.Style

    var body: some View {
        MicroLabel(label)
        ArpToggle(style: style)
        ArpRateChip(showsCycleControls: style == .cycle)
    }
}

private struct ArpSettingsPopover: View {
    @Environment(ArpEngine.self) private var arp
    let showsCycleControls: Bool

    var body: some View {
        @Bindable var arp = arp
        VStack(alignment: .leading, spacing: 10) {
            MicroLabel("Rate")
            HardwareToggle(selection: $arp.rateIndex,
                           options: ArpEngine.rates.indices.map { ($0, ArpEngine.rates[$0].label) },
                           textSize: 10)
            if showsCycleControls {
                MicroLabel("Direction")
                HardwareToggle(selection: $arp.mode,
                               options: ArpEngine.Mode.allCases.map { ($0, $0.label) },
                               textSize: 10)
                MicroLabel("Octaves")
                HardwareToggle(selection: $arp.octaves,
                               options: [(1, "1"), (2, "2"), (3, "3")])
            }
        }
        .padding(14)
        .frame(width: 330)
    }
}
