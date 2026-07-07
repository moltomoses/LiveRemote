import SwiftUI
import Observation

/// A switchable color palette. `gold` is the accent, `blue` the chrome
/// (transport bar, track strips), `navy` the app background, `surface`
/// raised elements (pads, faders, buttons).
struct ThemePalette: Identifiable, Equatable {
    /// Background treatment: `classic` is the two-glow gradient, `swirl`
    /// layers drifting color blobs and an angular wash for a painterly look,
    /// `hardware` is the flat machined-chassis radial (Carbon design system).
    enum Flair { case classic, swirl, hardware }
    /// Chassis surface treatment layered over the flair: `brushed` adds
    /// metal grain, a diagonal sheen and an amber bloom (Titanium Brushed
    /// handoff); `flat` is the untextured Carbon finish.
    enum Texture { case flat, brushed }

    let id: String
    let gold: Color
    let blue: Color
    let navy: Color
    let surface: Color
    let isLight: Bool
    var flair: Flair = .classic
    /// Hardware-material tokens (see Hardware.swift). Optional so existing
    /// palettes keep working: nil falls back to blue / near-black / gold.
    var panel: Color? = nil
    var ledWell: Color? = nil
    var accentBright: Color? = nil
    var texture: Texture = .flat
    /// Stronger LED treatment (brighter well borders, outer glows, hotter
    /// value halos) — the Titanium Brushed display spec.
    var hotLEDs = false
    /// Warm fixed-light ink for dim labels/micro-labels (nil = cool white).
    var dimInk: Color? = nil
    /// Off-state step-cell + empty clip-slot shades; nil = the Carbon
    /// blue-blacks hardcoded before these tokens existed.
    var stepOff: Color? = nil
    var stepOffDeep: Color? = nil
    var emptySlotFill: Color? = nil

    private static func rgb(_ hex: UInt32) -> Color {
        Color(red: Double((hex >> 16) & 0xFF) / 255,
              green: Double((hex >> 8) & 0xFF) / 255,
              blue: Double(hex & 0xFF) / 255)
    }

    // WVU palette: Old Gold (PMS 124) and WVU Blue (PMS 295).
    static let wvu = ThemePalette(
        id: "WVU", gold: rgb(0xEAAA00), blue: rgb(0x002855),
        navy: rgb(0x001630), surface: rgb(0x0A3A6E), isLight: false)

    /// Same hues, pushed near-black for late nights.
    static let midnight = ThemePalette(
        id: "WVU Midnight", gold: rgb(0xEAAA00), blue: rgb(0x00182E),
        navy: rgb(0x000810), surface: rgb(0x052446), isLight: false)

    /// Light mode: gold accent darkened for contrast on white.
    static let daylight = ThemePalette(
        id: "Daylight", gold: rgb(0xC28A00), blue: rgb(0xD7E1ED),
        navy: rgb(0xEDF2F8), surface: rgb(0xFFFFFF), isLight: true)

    /// Neutral graphite with amber accent — the studio-hardware design
    /// system's home palette (machined chassis, keycaps, LED displays).
    static let carbon = ThemePalette(
        id: "Carbon", gold: rgb(0xFF9F0A), blue: rgb(0x1B2026),
        navy: rgb(0x0E1116), surface: rgb(0x2A3038), isLight: false,
        flair: .hardware,
        panel: rgb(0x14181D), ledWell: rgb(0x07090B), accentBright: rgb(0xFFB33E))

    /// The Titanium Brushed final direction: Carbon's hardware system in
    /// deep brushed titanium — warm near-black metal, warm-gray keycaps,
    /// amber LEDs with stronger glow, grain + sheen chassis texture.
    static let titaniumBrushed = ThemePalette(
        id: "Titanium Brushed", gold: rgb(0xFF9F0A), blue: rgb(0x1C1B18),
        navy: rgb(0x0C0C0B), surface: rgb(0x2C2A26), isLight: false,
        flair: .hardware,
        panel: rgb(0x161512), ledWell: rgb(0x0B0A08), accentBright: rgb(0xFFB33E),
        texture: .brushed, hotLEDs: true,
        dimInk: rgb(0xE8E0D0),
        stepOff: rgb(0x141311), stepOffDeep: rgb(0x0D0C0A),
        emptySlotFill: rgb(0x131210))

    /// Polished black glass with ice-blue LEDs — the cold counterpart to
    /// Titanium Brushed: no grain (obsidian is polished), hot displays.
    static let obsidianIce = ThemePalette(
        id: "Obsidian Ice", gold: rgb(0x64D2FF), blue: rgb(0x121316),
        navy: rgb(0x060608), surface: rgb(0x26262B), isLight: false,
        flair: .hardware,
        panel: rgb(0x101114), ledWell: rgb(0x05060A), accentBright: rgb(0x9BE2FF),
        hotLEDs: true)

    /// Vintage console: warm bakelite-brown metal, phosphor-green VU
    /// displays, brushed grain — the late-night tape-machine look.
    static let vintageVU = ThemePalette(
        id: "Vintage VU", gold: rgb(0x50E170), blue: rgb(0x201C16),
        navy: rgb(0x0E0C08), surface: rgb(0x322C22), isLight: false,
        flair: .hardware,
        panel: rgb(0x181510), ledWell: rgb(0x090A06), accentBright: rgb(0x8FF5A3),
        texture: .brushed, hotLEDs: true,
        dimInk: rgb(0xE8E0D0),
        stepOff: rgb(0x14120D), stepOffDeep: rgb(0x0D0B08),
        emptySlotFill: rgb(0x131108))

    /// The Synthwave palette on the hardware chassis: violet metal,
    /// hot-pink neon LEDs, brushed sheen.
    static let synthwaveSteel = ThemePalette(
        id: "Synthwave Steel", gold: rgb(0xFF2D95), blue: rgb(0x1D1430),
        navy: rgb(0x0C0718), surface: rgb(0x2F2149), isLight: false,
        flair: .hardware,
        panel: rgb(0x150E24), ledWell: rgb(0x0A0512), accentBright: rgb(0xFF6EB4),
        texture: .brushed, hotLEDs: true,
        dimInk: rgb(0xE0D4F2),
        stepOff: rgb(0x161024), stepOffDeep: rgb(0x0D0918),
        emptySlotFill: rgb(0x120C1E))

    /// Vintage British console: espresso chassis, brass displays, cream
    /// legends — the large-format-desk look.
    static let consoleBrass = ThemePalette(
        id: "Console Brass", gold: rgb(0xE2B34A), blue: rgb(0x1E1A14),
        navy: rgb(0x0D0B07), surface: rgb(0x322D24), isLight: false,
        flair: .hardware,
        panel: rgb(0x171410), ledWell: rgb(0x0A0805), accentBright: rgb(0xF5D07E),
        texture: .brushed, hotLEDs: true,
        dimInk: rgb(0xEFE6D2),
        stepOff: rgb(0x15120C), stepOffDeep: rgb(0x0C0A07),
        emptySlotFill: rgb(0x120F0A))

    /// Matte-black drum machine with classic red seven-segment displays.
    /// Flat rubber finish — no grain.
    static let redline = ThemePalette(
        id: "Redline", gold: rgb(0xFF453A), blue: rgb(0x191919),
        navy: rgb(0x0A0A0A), surface: rgb(0x2B2B2B), isLight: false,
        flair: .hardware,
        panel: rgb(0x131313), ledWell: rgb(0x0A0404), accentBright: rgb(0xFF7A70),
        hotLEDs: true)

    /// Brushed stainless with white-silver LEDs — the minimal one.
    static let brushedSteel = ThemePalette(
        id: "Brushed Steel", gold: rgb(0xE5E5EA), blue: rgb(0x141416),
        navy: rgb(0x070708), surface: rgb(0x2A2A2E), isLight: false,
        flair: .hardware,
        panel: rgb(0x0F0F11), ledWell: rgb(0x060608), accentBright: rgb(0xFFFFFF),
        texture: .brushed, hotLEDs: true)

    /// Deep petrol chassis with bright teal displays — submarine sonar.
    static let tidal = ThemePalette(
        id: "Tidal", gold: rgb(0x2DE0C8), blue: rgb(0x14201F),
        navy: rgb(0x081010), surface: rgb(0x27403C), isLight: false,
        flair: .hardware,
        panel: rgb(0x101A19), ledWell: rgb(0x051010), accentBright: rgb(0x7FF2E2),
        texture: .brushed, hotLEDs: true,
        stepOff: rgb(0x0E1615), stepOffDeep: rgb(0x081010),
        emptySlotFill: rgb(0x0D1413))

    /// Warm slate with copper-orange LEDs — sunset-desk warmth without
    /// drifting into the Vintage VU brown.
    static let copperline = ThemePalette(
        id: "Copperline", gold: rgb(0xFF7A3C), blue: rgb(0x1C1714),
        navy: rgb(0x0C0908), surface: rgb(0x2F2822), isLight: false,
        flair: .hardware,
        panel: rgb(0x151110), ledWell: rgb(0x0A0605), accentBright: rgb(0xFFA36B),
        texture: .brushed, hotLEDs: true,
        dimInk: rgb(0xF0DFCE),
        stepOff: rgb(0x14100C), stepOffDeep: rgb(0x0C0907),
        emptySlotFill: rgb(0x110E0A))

    /// Big British desk: blue-gray chassis, powder-blue channel LEDs.
    static let studioSlate = ThemePalette(
        id: "Studio Slate", gold: rgb(0x5C9CE6), blue: rgb(0x161B22),
        navy: rgb(0x090C10), surface: rgb(0x2A3340), isLight: false,
        flair: .hardware,
        panel: rgb(0x10141A), ledWell: rgb(0x060A10), accentBright: rgb(0x9CC4F0),
        texture: .brushed, hotLEDs: true,
        stepOff: rgb(0x10151C), stepOffDeep: rgb(0x0A0D12),
        emptySlotFill: rgb(0x0E1218))

    /// Seventies synth: walnut side-cheeks, ivory legends glowing warm.
    static let walnutIvory = ThemePalette(
        id: "Walnut & Ivory", gold: rgb(0xF2E3C2), blue: rgb(0x231A12),
        navy: rgb(0x0F0A06), surface: rgb(0x3A2E20), isLight: false,
        flair: .hardware,
        panel: rgb(0x1A130C), ledWell: rgb(0x0B0704), accentBright: rgb(0xFFF6E0),
        texture: .brushed, hotLEDs: true,
        dimInk: rgb(0xF0E8D8),
        stepOff: rgb(0x171009), stepOffDeep: rgb(0x0D0906),
        emptySlotFill: rgb(0x140E08))

    /// The little silver box that started acid house: plastic gray,
    /// squelching yellow-green LEDs. Flat — it's injection-molded.
    static let acidBox = ThemePalette(
        id: "Acid Box", gold: rgb(0xAEEA00), blue: rgb(0x17181A),
        navy: rgb(0x0A0B0C), surface: rgb(0x2C2E31), isLight: false,
        flair: .hardware,
        panel: rgb(0x121315), ledWell: rgb(0x0A0C04), accentBright: rgb(0xD4FF4F),
        hotLEDs: true)

    /// Nineties rack processor: matte black 1U steel, cobalt displays.
    static let rackCobalt = ThemePalette(
        id: "Rack Cobalt", gold: rgb(0x3D7BFF), blue: rgb(0x131418),
        navy: rgb(0x08090C), surface: rgb(0x272A31), isLight: false,
        flair: .hardware,
        panel: rgb(0x0F1116), ledWell: rgb(0x04060C), accentBright: rgb(0x7AA5FF),
        hotLEDs: true)

    /// Modern boutique synth: charcoal metal, violet backlit everything.
    static let ultraviolet = ThemePalette(
        id: "Ultraviolet", gold: rgb(0x9F7BFF), blue: rgb(0x18151F),
        navy: rgb(0x0B0910), surface: rgb(0x2E2839), isLight: false,
        flair: .hardware,
        panel: rgb(0x120F19), ledWell: rgb(0x080512), accentBright: rgb(0xC2A6FF),
        texture: .brushed, hotLEDs: true,
        stepOff: rgb(0x120E1A), stepOffDeep: rgb(0x0B0812),
        emptySlotFill: rgb(0x0F0C16))

    /// Eurorack case: graphite rails, taxi-yellow patch LEDs.
    static let modularYellow = ThemePalette(
        id: "Modular Yellow", gold: rgb(0xFFD60A), blue: rgb(0x191813),
        navy: rgb(0x0B0A07), surface: rgb(0x2E2C24), isLight: false,
        flair: .hardware,
        panel: rgb(0x131209), ledWell: rgb(0x0B0A03), accentBright: rgb(0xFFE566),
        hotLEDs: true,
        dimInk: rgb(0xECE6D4))

    /// Vintage combo-organ tolex: oxblood leather, champagne-gold trim.
    static let oxblood = ThemePalette(
        id: "Oxblood", gold: rgb(0xE8C87A), blue: rgb(0x211114),
        navy: rgb(0x0E0709), surface: rgb(0x362026), isLight: false,
        flair: .hardware,
        panel: rgb(0x180C0F), ledWell: rgb(0x0B0506), accentBright: rgb(0xF7E0A8),
        texture: .brushed, hotLEDs: true,
        dimInk: rgb(0xF0DFD2),
        stepOff: rgb(0x160D10), stepOffDeep: rgb(0x0C0709),
        emptySlotFill: rgb(0x120B0D))

    /// This generation's anodized aluminum: warm graphite, rose-gold LEDs.
    static let roseAluminum = ThemePalette(
        id: "Rose Aluminum", gold: rgb(0xF08FA4), blue: rgb(0x1B1719),
        navy: rgb(0x0C0A0B), surface: rgb(0x322A2E), isLight: false,
        flair: .hardware,
        panel: rgb(0x141113), ledWell: rgb(0x0C0608), accentBright: rgb(0xFFBECB),
        texture: .brushed, hotLEDs: true,
        dimInk: rgb(0xF2E4E0))

    /// Field-broadcast gear: olive-drab housing, warm amber indicators.
    static let fieldOlive = ThemePalette(
        id: "Field Olive", gold: rgb(0xFFC24D), blue: rgb(0x171A10),
        navy: rgb(0x0A0C06), surface: rgb(0x2D3321), isLight: false,
        flair: .hardware,
        panel: rgb(0x111409), ledWell: rgb(0x0A0B04), accentBright: rgb(0xFFDA8A),
        texture: .brushed, hotLEDs: true,
        dimInk: rgb(0xE9E6CE),
        stepOff: rgb(0x12140B), stepOffDeep: rgb(0x0B0C06),
        emptySlotFill: rgb(0x0F1108))

    /// Every LED dimmed for the dark stage: true black, quiet gray
    /// readouts, no glow. The stealth finish.
    static let blackout = ThemePalette(
        id: "Blackout", gold: rgb(0x8E8E93), blue: rgb(0x101012),
        navy: rgb(0x040405), surface: rgb(0x222226), isLight: false,
        flair: .hardware,
        panel: rgb(0x0C0C0E), ledWell: rgb(0x050506), accentBright: rgb(0xC7C7CC))

    /// Deep violet with hot pink accent.
    static let synthwave = ThemePalette(
        id: "Synthwave", gold: rgb(0xFF2D95), blue: rgb(0x241247),
        navy: rgb(0x120826), surface: rgb(0x3A1F6E), isLight: false)

    /// Dark green with mint accent.
    static let forest = ThemePalette(
        id: "Forest", gold: rgb(0x34C759), blue: rgb(0x0B2E20),
        navy: rgb(0x051710), surface: rgb(0x175C3C), isLight: false)

    // MARK: WVU dark variants — heavier gold, swirled backgrounds

    /// Gold-forward: brighter gold, deep navy, big swirling gold washes.
    static let goldRush = ThemePalette(
        id: "WVU Gold Rush", gold: rgb(0xF2B313), blue: rgb(0x03284F),
        navy: rgb(0x021026), surface: rgb(0x0E4076), isLight: false, flair: .swirl)

    /// Coal black with molten gold — coal-country WVU.
    static let coal = ThemePalette(
        id: "WVU Coal & Gold", gold: rgb(0xEAAA00), blue: rgb(0x16181C),
        navy: rgb(0x070809), surface: rgb(0x282B31), isLight: false, flair: .swirl)

    /// Navy drifting violet at dusk, warm gold up top.
    static let twilight = ThemePalette(
        id: "WVU Twilight", gold: rgb(0xFFC233), blue: rgb(0x1B2350),
        navy: rgb(0x0B0F2B), surface: rgb(0x2D3674), isLight: false, flair: .swirl)

    /// Twilight gone full night: near-black indigo, ember gold.
    static let dusk = ThemePalette(
        id: "WVU Dusk", gold: rgb(0xFFB31F), blue: rgb(0x11163A),
        navy: rgb(0x030516), surface: rgb(0x1F2860), isLight: false, flair: .swirl)

    // MARK: WVU light variants

    /// Warm gold-washed paper.
    static let cream = ThemePalette(
        id: "WVU Cream", gold: rgb(0xA67C00), blue: rgb(0xEFE4C8),
        navy: rgb(0xFAF5E7), surface: rgb(0xFFFFFF), isLight: true, flair: .swirl)

    /// Cool morning blue with old-gold accents.
    static let sky = ThemePalette(
        id: "WVU Sky", gold: rgb(0xB8860B), blue: rgb(0xCBDDF2),
        navy: rgb(0xE4EEF9), surface: rgb(0xFFFFFF), isLight: true, flair: .swirl)

    /// Sunrise: gold-tinted chrome on bright paper.
    static let dawn = ThemePalette(
        id: "WVU Gold Dawn", gold: rgb(0x9A7100), blue: rgb(0xF2DFAC),
        navy: rgb(0xFCF7EA), surface: rgb(0xFFFFFF), isLight: true, flair: .swirl)

    // MARK: Modern Apple-hardware looks

    /// macOS Tahoe's Liquid Glass: cool near-black with icy translucent
    /// slate surfaces and a frosted blue glow.
    static let liquidGlass = ThemePalette(
        id: "Liquid Glass", gold: rgb(0x5EB1FF), blue: rgb(0x141B29),
        navy: rgb(0x0A0D14), surface: rgb(0x2C3B57), isLight: false)

    /// MacBook Pro Space Black: true black chassis, graphite controls,
    /// silver-white accent. The minimal one.
    static let spaceBlack = ThemePalette(
        id: "Space Black", gold: rgb(0xE5E5EA), blue: rgb(0x131316),
        navy: rgb(0x050506), surface: rgb(0x26262B), isLight: false)

    /// Natural titanium: warm gray metal with a champagne accent.
    static let titanium = ThemePalette(
        id: "Titanium", gold: rgb(0xD8C8A8), blue: rgb(0x1C1B19),
        navy: rgb(0x101012), surface: rgb(0x34322E), isLight: false)

    /// Apple-keynote gradient: deep indigo drifting violet, purple accent.
    static let aurora = ThemePalette(
        id: "Aurora", gold: rgb(0xB180FF), blue: rgb(0x1E1660),
        navy: rgb(0x0D0A2A), surface: rgb(0x3A2D8F), isLight: false, flair: .swirl)

    /// Starlight: warm silver-champagne light mode.
    static let starlight = ThemePalette(
        id: "Starlight", gold: rgb(0x8E7440), blue: rgb(0xEAE4D8),
        navy: rgb(0xF7F4EE), surface: rgb(0xFFFFFF), isLight: true, flair: .swirl)

    /// The shipping list: twenty hardware-family finishes, ordered by hue —
    /// neutrals, warm metals, greens, blues, violets, pinks. The legacy
    /// WVU/classic palettes above stay defined but unlisted — restore any
    /// of them by adding it back here (saved ids that aren't listed fall
    /// back to Titanium Brushed via `named`).
    static let all: [ThemePalette] = [
        titaniumBrushed, carbon, obsidianIce, brushedSteel, blackout,
        redline, modularYellow, copperline, fieldOlive, consoleBrass,
        walnutIvory, oxblood, vintageVU, acidBox, tidal,
        studioSlate, rackCobalt, ultraviolet, synthwaveSteel, roseAluminum,
    ]

    static func named(_ id: String?) -> ThemePalette {
        all.first { $0.id == id } ?? .titaniumBrushed
    }
}

@Observable
final class ThemeStore {
    static let shared = ThemeStore()

    var current: ThemePalette {
        didSet { UserDefaults.standard.set(current.id, forKey: "appTheme") }
    }

    private init() {
        current = ThemePalette.named(UserDefaults.standard.string(forKey: "appTheme"))
    }
}

// The whole app refers to these names; they read through the observable
// store, so any view that uses them re-renders when the theme changes.
extension Color {
    static var wvuGold: Color { ThemeStore.shared.current.gold }
    static var wvuBlue: Color { ThemeStore.shared.current.blue }
    static var wvuNavy: Color { ThemeStore.shared.current.navy }
    static var wvuSurface: Color { ThemeStore.shared.current.surface }
    /// Rails, tab strip, device panel, keyboard bezel.
    static var wvuPanel: Color { ThemeStore.shared.current.panel ?? ThemeStore.shared.current.blue }
    /// Inset LED display background.
    static var wvuLED: Color {
        ThemeStore.shared.current.ledWell ?? Color(red: 0.027, green: 0.035, blue: 0.043)
    }
    /// Bright gradient partner of the accent (LED glows, meter fills).
    static var wvuGoldBright: Color {
        ThemeStore.shared.current.accentBright ?? ThemeStore.shared.current.gold
    }
    /// Dim LED ink (off/idle readouts). LED wells stay near-black in every
    /// palette, but light palettes darken their accent for paper contrast —
    /// fading THAT to 35% vanishes on the well, so lighten instead of fade.
    static var wvuGoldDimLED: Color {
        let palette = ThemeStore.shared.current
        return palette.isLight
            ? (palette.accentBright ?? palette.gold).opacity(0.65)
            : palette.gold.opacity(0.35)
    }
    /// Fixed-light ink for dim labels on chassis/wells — warm in metal
    /// palettes, cool white elsewhere. Fixed, never `.primary`: it sits on
    /// surfaces that stay dark in light themes too.
    static var wvuDimInk: Color {
        ThemeStore.shared.current.dimInk ?? .white
    }
    /// Off-state step cells (beat pair shading) and empty clip slots.
    static var wvuStepOff: Color {
        ThemeStore.shared.current.stepOff
            ?? Color(red: 18 / 255, green: 22 / 255, blue: 28 / 255)
    }
    static var wvuStepOffDeep: Color {
        ThemeStore.shared.current.stepOffDeep
            ?? Color(red: 12 / 255, green: 15 / 255, blue: 19 / 255)
    }
    static var wvuEmptySlot: Color {
        ThemeStore.shared.current.emptySlotFill
            ?? Color(red: 16 / 255, green: 20 / 255, blue: 26 / 255)
    }
}

/// Brushed-metal hairline grain: 1pt lines on a fixed period, drawn once
/// into a Canvas layer (never per-view — see the handoff's perf note).
struct BrushedGrain: View {
    var lineAlpha = 0.035
    var period: CGFloat = 4
    /// false = horizontal hairlines stacked vertically (chassis);
    /// true = vertical hairlines across the width (transport bar).
    var vertical = false

    var body: some View {
        Canvas { ctx, size in
            let ink = Color(red: 1, green: 248 / 255, blue: 230 / 255)
                .opacity(lineAlpha)
            if vertical {
                var x: CGFloat = 0
                while x < size.width {
                    ctx.fill(Path(CGRect(x: x, y: 0, width: 1, height: size.height)),
                             with: .color(ink))
                    x += period
                }
            } else {
                var y: CGFloat = 0
                while y < size.height {
                    ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)),
                             with: .color(ink))
                    y += period
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// MPC-style rubber pad surface (hardware spec): vertical sheen, machined
/// black edge and a deep drop shadow; pressing flattens the shadow so the
/// pad reads as pushed in.
struct MPCPadSurface: View {
    var pressed = false
    var selected = false        // accent ring + light accent wash
    var corner: CGFloat = 10

    var body: some View {
        RoundedRectangle(cornerRadius: corner)
            .fill(pressed ? Color.wvuGold : Color.wvuSurface)
            .overlay {
                if selected && !pressed {
                    RoundedRectangle(cornerRadius: corner)
                        .fill(Color.wvuGold.opacity(0.10))
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: corner)
                    .fill(LinearGradient(
                        colors: [.white.opacity(pressed ? 0.08 : 0.14),
                                 .clear,
                                 .black.opacity(pressed ? 0.32 : 0.35)],
                        startPoint: .top, endPoint: .bottom))
            )
            .overlay(
                RoundedRectangle(cornerRadius: corner)
                    .strokeBorder(
                        selected ? AnyShapeStyle(Color.wvuGold)
                                 : AnyShapeStyle(Color.black.opacity(0.6)),
                        lineWidth: selected ? 2 : 1)
            )
            .overlay(
                // Inset top highlight — the rubber catching the light
                RoundedRectangle(cornerRadius: corner)
                    .inset(by: 1)
                    .strokeBorder(LinearGradient(
                        colors: [.white.opacity(pressed ? 0.06 : 0.14), .clear],
                        startPoint: .top, endPoint: .center), lineWidth: 1)
            )
            .shadow(color: .black.opacity(pressed ? 0.2 : 0.5),
                    radius: pressed ? 2 : 5, y: pressed ? 1 : 4)
    }
}

/// App-wide background: a navy→blue gradient with a soft accent glow and a
/// surface counter-glow anchored to a different corner per tab, so the
/// backdrop appears to shift as you move through the app.
struct WVUBackground: View {
    var tab: Int

    // Per-tab anchor (in unit space) for the accent glow; the counter-glow mirrors it.
    private static let anchors: [CGPoint] = [
        CGPoint(x: -0.35, y: -0.40),
        CGPoint(x: 0.40, y: -0.30),
        CGPoint(x: -0.30, y: 0.42),
        CGPoint(x: 0.38, y: 0.36),
        CGPoint(x: 0.00, y: -0.45),
    ]

    var body: some View {
        GeometryReader { geo in
            let palette = ThemeStore.shared.current
            ZStack {
                switch palette.flair {
                case .hardware:
                    hardwareChassis(geo, palette: palette)
                case .swirl:
                    LinearGradient(colors: [.wvuNavy, .wvuBlue],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    swirl(geo, palette: palette)
                case .classic:
                    LinearGradient(colors: [.wvuNavy, .wvuBlue],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    classicGlows(geo)
                }
            }
            .clipped()
            .animation(.easeInOut(duration: 0.9), value: tab)
        }
        .ignoresSafeArea()
    }

    /// Flat machined-metal backdrop: one radial falloff from the top center
    /// into near-black edges. No drifting glows — hardware doesn't shimmer.
    private func hardwareChassis(_ geo: GeometryProxy, palette: ThemePalette) -> some View {
        let span = max(geo.size.width, geo.size.height)
        return ZStack {
            palette.navy
            RadialGradient(
                stops: [
                    .init(color: palette.panel ?? palette.blue, location: 0),
                    .init(color: palette.navy, location: 0.6),
                    .init(color: palette.navy, location: 1),
                ],
                center: UnitPoint(x: 0.5, y: 0.05),
                startRadius: 0, endRadius: span * 0.9)
            RadialGradient(colors: [.clear, .black.opacity(palette.isLight ? 0.12 : 0.35)],
                           center: UnitPoint(x: 0.5, y: 0.05),
                           startRadius: span * 0.5, endRadius: span * 1.15)
            if palette.texture == .brushed {
                // Brushed metal: horizontal hairline grain plus one diagonal
                // sheen band (~115°) across the chassis.
                BrushedGrain()
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.30),
                        .init(color: Color(red: 1, green: 248 / 255, blue: 230 / 255)
                            .opacity(0.05), location: 0.46),
                        .init(color: .clear, location: 0.60),
                    ],
                    startPoint: UnitPoint(x: 0.15, y: 0),
                    endPoint: UnitPoint(x: 0.85, y: 1))
            }
        }
    }

    private func classicGlows(_ geo: GeometryProxy) -> some View {
        let anchor = Self.anchors[((tab % Self.anchors.count) + Self.anchors.count) % Self.anchors.count]
        let span = max(geo.size.width, geo.size.height)
        return ZStack {
            RadialGradient(colors: [Color.wvuGold.opacity(0.16), .clear],
                           center: .center, startRadius: 0, endRadius: span * 0.75)
                .frame(width: span * 1.5, height: span * 1.5)
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
                .offset(x: anchor.x * geo.size.width, y: anchor.y * geo.size.height)
            RadialGradient(colors: [Color.wvuSurface.opacity(0.55), .clear],
                           center: .center, startRadius: 0, endRadius: span * 0.7)
                .frame(width: span * 1.5, height: span * 1.5)
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
                .offset(x: -anchor.x * geo.size.width, y: -anchor.y * geo.size.height)
        }
    }

    /// Painterly variant: an angular wash plus a handful of soft color
    /// blobs at pseudo-random (but deterministic) anchors. The anchors are
    /// derived from the tab via the golden angle, so each tab gets its own
    /// arrangement and switching tabs drifts everything organically.
    private func swirl(_ geo: GeometryProxy, palette: ThemePalette) -> some View {
        let span = max(geo.size.width, geo.size.height)
        let dim = palette.isLight
        return ZStack {
            AngularGradient(
                colors: [
                    palette.gold.opacity(dim ? 0.14 : 0.20), .clear,
                    palette.surface.opacity(dim ? 0.60 : 0.40), .clear,
                    palette.gold.opacity(dim ? 0.08 : 0.12), .clear,
                ],
                center: .center,
                angle: .degrees(Double(tab) * 67))
                .scaleEffect(1.8)
                .blur(radius: 70)
            ForEach(0..<5, id: \.self) { i in
                let p = Self.blobAnchor(tab: tab, index: i)
                let isGold = i % 2 == 0
                Circle()
                    .fill(isGold
                          ? palette.gold.opacity(dim ? 0.16 : (i == 0 ? 0.30 : 0.18))
                          : palette.surface.opacity(dim ? 0.75 : 0.50))
                    .frame(width: span * (0.45 + 0.16 * Double(i % 3)),
                           height: span * (0.45 + 0.16 * Double(i % 3)))
                    .position(x: p.x * geo.size.width, y: p.y * geo.size.height)
                    .blur(radius: span * 0.09)
            }
        }
    }

    /// Golden-angle scatter: stable for a given (tab, blob) pair, no two
    /// blobs aligned, every tab a different constellation.
    private static func blobAnchor(tab: Int, index: Int) -> CGPoint {
        let t = Double(tab * 7 + index * 3 + 1)
        return CGPoint(x: 0.5 + 0.46 * cos(t * 2.39996323),
                       y: 0.5 + 0.46 * sin(t * 1.71))
    }
}
