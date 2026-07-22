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
    /// Painted livery band across the chassis (the striped-faceplate
    /// signature) — drawn by the hardware background under the texture
    /// layers so it reads as enamel on the metal.
    var stripe: Color? = nil
    /// Display-hue split: LED readouts, captions, well borders, and meter
    /// fills use this ink when set, letting a palette pick its display
    /// color for the dark wells independently of the chassis accent (the
    /// 12-bit sampler's red segments over cobalt silkscreen). nil = gold.
    var ledInk: Color? = nil
    var ledInkBright: Color? = nil
    /// Multiplies LED bloom radius and opacity above the `hotLEDs` baseline.
    /// 2.4 is the house style — displays should read as emitting light, not
    /// as being tinted, which is what sells them on an OLED in a dark room.
    /// An explicit value here therefore means "deviates on purpose"; 1 is
    /// the pre-glow rendering. Ignored entirely when `hotLEDs` is false —
    /// see `Bloom`.
    var glow: Double = 2.4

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

    // MARK: Light hardware finishes
    //
    // Daylight counterparts to the shipping metals. The rule that makes
    // them work (from the faceplate proposals): LED wells stay near-black —
    // like real silver-faced gear — so the display system ports untouched.
    // dimInk stays nil so MicroLabel falls back to .primary, which the
    // light color scheme flips to dark engraved legends.

    /// Light of Titanium Brushed: clear-anodized face, warm amber displays.
    static let aluminum = ThemePalette(
        id: "Aluminum", gold: rgb(0xE08800), blue: rgb(0xCFCAC1),
        navy: rgb(0xD6D2CA), surface: rgb(0xEFECE5), isLight: true,
        flair: .hardware,
        panel: rgb(0xC7C2B9), ledWell: rgb(0x16130E), accentBright: rgb(0xFF9F0A),
        texture: .brushed, hotLEDs: true,
        stepOff: rgb(0xBDB8AE), stepOffDeep: rgb(0xB0AB9F),
        emptySlotFill: rgb(0xC0BBB1),
        // Warm ink on a warm pale face: the house 2.4 bloom pools into a
        // yellow-brown patch instead of light. Cool-ink lights don't do this.
        glow: 1)

    /// Light of Console Brass: cream desk metal, brass legends.
    static let ivoryConsole = ThemePalette(
        id: "Ivory Console", gold: rgb(0xA97F1F), blue: rgb(0xE2D9C4),
        navy: rgb(0xE9E1CE), surface: rgb(0xF7F1E2), isLight: true,
        flair: .hardware,
        panel: rgb(0xDCD2BB), ledWell: rgb(0x171207), accentBright: rgb(0xD4A93C),
        texture: .brushed, hotLEDs: true,
        stepOff: rgb(0xD2C7AD), stepOffDeep: rgb(0xC6BA9E),
        emptySlotFill: rgb(0xD6CCB4))

    /// Light of Obsidian Ice: cold stainless, ice-blue displays.
    static let arcticSteel = ThemePalette(
        id: "Arctic Steel", gold: rgb(0x0E86C8), blue: rgb(0xD4D9DE),
        navy: rgb(0xDDE1E5), surface: rgb(0xF2F4F6), isLight: true,
        flair: .hardware,
        panel: rgb(0xCDD2D8), ledWell: rgb(0x0A0E14), accentBright: rgb(0x64D2FF),
        texture: .brushed, hotLEDs: true,
        stepOff: rgb(0xC3C9CF), stepOffDeep: rgb(0xB6BDC4),
        emptySlotFill: rgb(0xC8CED4))

    /// Light of Rose Aluminum: blush-anodized, rose displays.
    static let roseQuartz = ThemePalette(
        id: "Rose Quartz", gold: rgb(0xC4576E), blue: rgb(0xDFD4D4),
        navy: rgb(0xE6DCDC), surface: rgb(0xF5EEEE), isLight: true,
        flair: .hardware,
        panel: rgb(0xD8CCCC), ledWell: rgb(0x150E10), accentBright: rgb(0xF08FA4),
        texture: .brushed, hotLEDs: true,
        stepOff: rgb(0xCEC1C1), stepOffDeep: rgb(0xC1B3B3),
        emptySlotFill: rgb(0xD2C6C6))

    /// Light of Tidal: pale seafoam chassis, teal sonar displays.
    static let seafoamDesk = ThemePalette(
        id: "Seafoam Desk", gold: rgb(0x0FA08C), blue: rgb(0xCFDAD5),
        navy: rgb(0xD8E2DE), surface: rgb(0xF0F5F3), isLight: true,
        flair: .hardware,
        panel: rgb(0xC8D4CF), ledWell: rgb(0x0A1210), accentBright: rgb(0x2DE0C8),
        texture: .brushed, hotLEDs: true,
        stepOff: rgb(0xBECBC5), stepOffDeep: rgb(0xB1BFB8),
        emptySlotFill: rgb(0xC3CFC9))

    /// Light of Carbon: matte paper white, one amber dot of heat. The
    /// Braun one — flat, no glow, quiet.
    static let galleryWhite = ThemePalette(
        id: "Gallery White", gold: rgb(0xF08C00), blue: rgb(0xE4E1DA),
        navy: rgb(0xECEAE4), surface: rgb(0xFAF9F5), isLight: true,
        flair: .hardware,
        panel: rgb(0xDFDCD4), ledWell: rgb(0x121110), accentBright: rgb(0xFFA51F),
        stepOff: rgb(0xD5D2C9), stepOffDeep: rgb(0xC9C5BB),
        emptySlotFill: rgb(0xD9D6CD))

    // MARK: Old-gear tributes (no trademarks)

    /// After the FET limiter: blue-black brushed steel, the painted blue
    /// band, warm meter-lamp glow.
    static let blueStripe = ThemePalette(
        id: "Blue Stripe", gold: rgb(0xFFC96B), blue: rgb(0x1A1E28),
        navy: rgb(0x121419), surface: rgb(0x272C38), isLight: false,
        flair: .hardware,
        panel: rgb(0x0F1218), ledWell: rgb(0x0A0806), accentBright: rgb(0xFFE0A0),
        texture: .brushed, hotLEDs: true,
        dimInk: rgb(0xF2ECDC),
        stepOff: rgb(0x10131A), stepOffDeep: rgb(0x0A0D13),
        emptySlotFill: rgb(0x0E1117),
        stripe: rgb(0x33456B))

    /// After the opto compressor: cream enamel, oxide-brown legends,
    /// tungsten VU warmth. Light, and deliberately not hot — meter lamps
    /// glow inward, not out.
    static let opticalCream = ThemePalette(
        id: "Optical Cream", gold: rgb(0xC87F2E), blue: rgb(0xDFD4B8),
        navy: rgb(0xE6DCC2), surface: rgb(0xF3ECD8), isLight: true,
        flair: .hardware,
        panel: rgb(0xD9CDAE), ledWell: rgb(0x191307), accentBright: rgb(0xE8A84E),
        texture: .brushed,
        stepOff: rgb(0xCFC2A2), stepOffDeep: rgb(0xC2B494),
        emptySlotFill: rgb(0xD3C7A8))

    /// After the 1980 drum box: charcoal rubber, signal-orange heat.
    /// (The famous four-color pad row would need per-bank pad tints —
    /// deferred with the stripe token.)
    static let eightOhEight = ThemePalette(
        id: "Eight-Oh-Eight", gold: rgb(0xFF5A1F), blue: rgb(0x19191B),
        navy: rgb(0x1B1B1D), surface: rgb(0x2C2C2F), isLight: false,
        flair: .hardware,
        panel: rgb(0x131315), ledWell: rgb(0x120705), accentBright: rgb(0xFF8A50),
        hotLEDs: true,
        dimInk: rgb(0xEFE9DC),
        stepOff: rgb(0x121214), stepOffDeep: rgb(0x0C0C0E),
        emptySlotFill: rgb(0x101012))

    /// After its 1983 successor: silver face, safety orange, flat plastic.
    static let nineOhNine = ThemePalette(
        id: "Nine-Oh-Nine", gold: rgb(0xE8641C), blue: rgb(0xCCC9C0),
        navy: rgb(0xD5D2C9), surface: rgb(0xEFEDE6), isLight: true,
        flair: .hardware,
        panel: rgb(0xC6C3BA), ledWell: rgb(0x140B06), accentBright: rgb(0xFF8A3C),
        hotLEDs: true,
        stepOff: rgb(0xBCB8AE), stepOffDeep: rgb(0xAFABA0),
        emptySlotFill: rgb(0xC0BCB2))

    /// After the 12-bit sampler: putty gray, cobalt silkscreen, red
    /// seven-segment displays — the display hue split from the chassis
    /// accent via ledInk, exactly like the real unit.
    static let twelveHundred = ThemePalette(
        id: "Twelve-Hundred", gold: rgb(0x2E4E9E), blue: rgb(0xC1BBAD),
        navy: rgb(0xC9C4B6), surface: rgb(0xE8E3D6), isLight: true,
        flair: .hardware,
        panel: rgb(0xBBB5A6), ledWell: rgb(0x0E0C14), accentBright: rgb(0x6C8AE8),
        hotLEDs: true,
        stepOff: rgb(0xB1AB9C), stepOffDeep: rgb(0xA49E8E),
        emptySlotFill: rgb(0xB5AFA0),
        ledInk: rgb(0xE5484D), ledInkBright: rgb(0xF2807E),
        // Red ink on putty is the worst case for a wide bloom — it reads as
        // a pink stain on the chassis. Keep the halo tight.
        glow: 1)

    /// After the 1971 semi-modular's first run: blue-gray crinkle housing,
    /// tangerine accents. The family's first mid-tone chassis.
    static let greyMeanie = ThemePalette(
        id: "Grey Meanie", gold: rgb(0xF2762E), blue: rgb(0x434C55),
        navy: rgb(0x49525C), surface: rgb(0x5A646F), isLight: false,
        flair: .hardware,
        panel: rgb(0x3D454E), ledWell: rgb(0x0B0D10), accentBright: rgb(0xFFA063),
        dimInk: rgb(0xEDEBE4),
        stepOff: rgb(0x39414A), stepOffDeep: rgb(0x313943),
        emptySlotFill: rgb(0x373F48))

    /// After the 1982 drum computer: cream molded face, oxide-red legends,
    /// red seven-segment displays, painted red livery band.
    static let drumComputer = ThemePalette(
        id: "Drum Computer", gold: rgb(0xC23B2E), blue: rgb(0xE0D8C2),
        navy: rgb(0xE8E1CE), surface: rgb(0xF5EFDE), isLight: true,
        flair: .hardware,
        panel: rgb(0xD9D1B8), ledWell: rgb(0x150808), accentBright: rgb(0xE8635A),
        hotLEDs: true,
        stepOff: rgb(0xCFC6AA), stepOffDeep: rgb(0xC2B899),
        emptySlotFill: rgb(0xD3CAAE),
        stripe: rgb(0xB8433A))

    /// After the 1994 beat machine: putty-gray chassis, gray rubber pads,
    /// green LCD ink split from the chassis accent via ledInk.
    static let threeThousand = ThemePalette(
        id: "Three-Thousand", gold: rgb(0x1F7A42), blue: rgb(0xC7C4BC),
        navy: rgb(0xCFCCC4), surface: rgb(0xEBE9E2), isLight: true,
        flair: .hardware,
        panel: rgb(0xC0BDB4), ledWell: rgb(0x06120A), accentBright: rgb(0x35C46C),
        hotLEDs: true,
        stepOff: rgb(0xBDB9AF), stepOffDeep: rgb(0xB0ACA1),
        emptySlotFill: rgb(0xC1BDB3),
        ledInk: rgb(0x40E873), ledInkBright: rgb(0x96FFAE))

    /// After the 1974 tape delay: deep green enamel over brushed steel,
    /// warm amber lamp glow.
    static let tapeEcho = ThemePalette(
        id: "Tape Echo", gold: rgb(0xFFB042), blue: rgb(0x16241C),
        navy: rgb(0x0A120D), surface: rgb(0x2A4232), isLight: false,
        flair: .hardware,
        panel: rgb(0x101B14), ledWell: rgb(0x0A0B06), accentBright: rgb(0xFFD07E),
        texture: .brushed, hotLEDs: true,
        dimInk: rgb(0xE6E9D8),
        stepOff: rgb(0x101A13), stepOffDeep: rgb(0x0A110C),
        emptySlotFill: rgb(0x0E1811))

    /// After the 1983 FM keyboard: umber-black membrane face, backlit
    /// mint LCD. Flat — no grain on molded plastic.
    static let algorithm = ThemePalette(
        id: "Algorithm", gold: rgb(0x3EE6B0), blue: rgb(0x1C1917),
        navy: rgb(0x0C0B09), surface: rgb(0x322E28), isLight: false,
        flair: .hardware,
        panel: rgb(0x141210), ledWell: rgb(0x04100C), accentBright: rgb(0x8AF5D2),
        hotLEDs: true,
        dimInk: rgb(0xE4E8E2),
        stepOff: rgb(0x131110), stepOffDeep: rgb(0x0C0B0A),
        emptySlotFill: rgb(0x100E0D))

    /// After the classic British preamp: storm blue-gray steel, red knob
    /// accent, cream engraved legends, brushed grain.
    static let seventyThree = ThemePalette(
        id: "Seventy-Three", gold: rgb(0xF05045), blue: rgb(0x222A32),
        navy: rgb(0x0F141A), surface: rgb(0x364049), isLight: false,
        flair: .hardware,
        panel: rgb(0x192028), ledWell: rgb(0x0E0808), accentBright: rgb(0xFF8A7E),
        texture: .brushed, hotLEDs: true,
        dimInk: rgb(0xEDE6D4),
        stepOff: rgb(0x141A20), stepOffDeep: rgb(0x0D1218),
        emptySlotFill: rgb(0x12181E))

    /// After the 1982 wavetable synth: royal-blue chassis, ice-cyan
    /// legends and displays.
    static let waveBlue = ThemePalette(
        id: "Wave Blue", gold: rgb(0x6FD2FF), blue: rgb(0x152355),
        navy: rgb(0x0A1330), surface: rgb(0x24397A), isLight: false,
        flair: .hardware,
        panel: rgb(0x101C46), ledWell: rgb(0x040A18), accentBright: rgb(0xA8E6FF),
        hotLEDs: true,
        dimInk: rgb(0xDCE6F5),
        stepOff: rgb(0x101B40), stepOffDeep: rgb(0x0A1230),
        emptySlotFill: rgb(0x0E1838))

    /// After the tapeless studio: jet black, red function keys,
    /// phosphor-green display ink split from the red accent.
    static let terminal = ThemePalette(
        id: "Terminal", gold: rgb(0xFF453A), blue: rgb(0x121212),
        navy: rgb(0x060606), surface: rgb(0x262626), isLight: false,
        flair: .hardware,
        panel: rgb(0x0D0D0D), ledWell: rgb(0x041006), accentBright: rgb(0xFF7A70),
        hotLEDs: true,
        stepOff: rgb(0x111111), stepOffDeep: rgb(0x0B0B0B),
        emptySlotFill: rgb(0x0F0F0F),
        ledInk: rgb(0x46F06E), ledInkBright: rgb(0x9CFFB4))

    /// After the 1973 west-coast suitcase: mid slate-blue panel, magenta
    /// accent — the family's second mid-tone chassis after Grey Meanie.
    static let easel = ThemePalette(
        id: "Easel", gold: rgb(0xFF5FA2), blue: rgb(0x47505E),
        navy: rgb(0x4E5765), surface: rgb(0x626C7A), isLight: false,
        flair: .hardware,
        panel: rgb(0x414A57), ledWell: rgb(0x0C0E12), accentBright: rgb(0xFF9AC6),
        hotLEDs: true,
        dimInk: rgb(0xECEDF0),
        stepOff: rgb(0x3E4754), stepOffDeep: rgb(0x363E4A),
        emptySlotFill: rgb(0x3C4551))

    /// After the 1964 combo organ: cherry-oxide tolex, warm cream legends
    /// and lamp-white LEDs.
    static let compactRed = ThemePalette(
        id: "Compact Red", gold: rgb(0xF5E7C8), blue: rgb(0x481318),
        navy: rgb(0x290A0D), surface: rgb(0x6B1F26), isLight: false,
        flair: .hardware,
        panel: rgb(0x390E13), ledWell: rgb(0x120708), accentBright: rgb(0xFFF6E0),
        texture: .brushed, hotLEDs: true,
        dimInk: rgb(0xF2E4D6),
        stepOff: rgb(0x3F1116), stepOffDeep: rgb(0x320D11),
        emptySlotFill: rgb(0x3B1015))

    /// After the 1971 semi-modular's first run — the one before Grey
    /// Meanie: marine-blue crinkle housing, tangerine sliders, cream
    /// silkscreen. Flat, because crinkle paint has no sheen.
    static let blueMarvin = ThemePalette(
        id: "Blue Marvin", gold: rgb(0xFF8A3D), blue: rgb(0x2F4A61),
        navy: rgb(0x35526B), surface: rgb(0x44647F), isLight: false,
        flair: .hardware,
        panel: rgb(0x284156), ledWell: rgb(0x070D12), accentBright: rgb(0xFFB27A),
        dimInk: rgb(0xE9EFF4),
        stepOff: rgb(0x243C50), stepOffDeep: rgb(0x1E3446),
        emptySlotFill: rgb(0x223A4D))

    /// After the 1977 Japanese flagship poly: warm walnut chassis with the
    /// blue-green tab bank — brown metal, teal displays.
    static let eighty = ThemePalette(
        id: "Eighty", gold: rgb(0x2FC2AE), blue: rgb(0x241A12),
        navy: rgb(0x0F0A07), surface: rgb(0x3C2C1E), isLight: false,
        flair: .hardware,
        panel: rgb(0x1A120C), ledWell: rgb(0x04100E), accentBright: rgb(0x7FEBDA),
        texture: .brushed, hotLEDs: true,
        dimInk: rgb(0xEEE2CE),
        stepOff: rgb(0x1B140D), stepOffDeep: rgb(0x110C08),
        emptySlotFill: rgb(0x181109))

    /// After the 1979 eight-voice: black brushed faceplate, cream
    /// silkscreen, the royal-blue livery band, red status LEDs — the
    /// display hue split from the chassis ink via ledInk.
    static let exAy = ThemePalette(
        id: "Ex-Ay", gold: rgb(0xF2EADA), blue: rgb(0x151413),
        navy: rgb(0x070706), surface: rgb(0x2A2825), isLight: false,
        flair: .hardware,
        panel: rgb(0x111010), ledWell: rgb(0x100505), accentBright: rgb(0xFFFFF2),
        texture: .brushed, hotLEDs: true,
        dimInk: rgb(0xF2EADA),
        stepOff: rgb(0x121110), stepOffDeep: rgb(0x0B0A0A),
        emptySlotFill: rgb(0x100F0E),
        stripe: rgb(0x2A4EA8),
        ledInk: rgb(0xE8483A), ledInkBright: rgb(0xFF8478))

    /// After the 1988 sampling drum machine — the Three-Thousand's
    /// forebear: ivory molded chassis, slate-blue panel graphics, and the
    /// yellow-green electroluminescent LCD backlight.
    static let sixty = ThemePalette(
        id: "Sixty", gold: rgb(0x3E5A7A), blue: rgb(0xE0D9C8),
        navy: rgb(0xE8E2D3), surface: rgb(0xF6F1E5), isLight: true,
        flair: .hardware,
        panel: rgb(0xD6CEBB), ledWell: rgb(0x0C1006), accentBright: rgb(0x6E8CB0),
        hotLEDs: true,
        stepOff: rgb(0xCEC5B1), stepOffDeep: rgb(0xC1B8A3),
        emptySlotFill: rgb(0xD2C9B6),
        ledInk: rgb(0xB8D63C), ledInkBright: rgb(0xDCF07E))

    // MARK: Cool-instrument finishes
    //
    // The Rack Cobalt / Obsidian Ice / Studio Slate line: neutral or
    // blue-tinted chassis, cool blue-to-cyan displays, no warm dimInk. Each
    // dark finish has a light counterpart that keeps the near-black LED
    // wells, so the display system ports across the pair unchanged. All ten
    // run glow above 1 — this family is meant to look lit.

    /// Deep blue-black steel with saturated azure displays — Rack Cobalt
    /// with the chassis pushed blue and the grain turned on.
    static let sapphire = ThemePalette(
        id: "Sapphire", gold: rgb(0x2E90FF), blue: rgb(0x121A26),
        navy: rgb(0x060A12), surface: rgb(0x223247), isLight: false,
        flair: .hardware,
        panel: rgb(0x0D1420), ledWell: rgb(0x03070F), accentBright: rgb(0x8CC4FF),
        texture: .brushed, hotLEDs: true,
        stepOff: rgb(0x0F1620), stepOffDeep: rgb(0x090E16),
        emptySlotFill: rgb(0x0D131C))

    /// Polished charcoal under near-white ice displays — the coldest of the
    /// family, where the readouts go almost to white.
    static let glacier = ThemePalette(
        id: "Glacier", gold: rgb(0xA8E0FF), blue: rgb(0x14171A),
        navy: rgb(0x08090B), surface: rgb(0x282C31), isLight: false,
        flair: .hardware,
        panel: rgb(0x101316), ledWell: rgb(0x040A10), accentBright: rgb(0xE0F4FF),
        hotLEDs: true,
        stepOff: rgb(0x111417), stepOffDeep: rgb(0x0A0C0F),
        emptySlotFill: rgb(0x0F1215),
        glow: 2.1)

    /// Near-black with periwinkle-indigo readouts — the bridge between the
    /// cobalt rack and the violet boutique synth.
    static let indigo = ThemePalette(
        id: "Indigo", gold: rgb(0x7B7CFF), blue: rgb(0x14141C),
        navy: rgb(0x08080E), surface: rgb(0x272736), isLight: false,
        flair: .hardware,
        panel: rgb(0x101018), ledWell: rgb(0x06060E), accentBright: rgb(0xB0B0FF),
        hotLEDs: true,
        stepOff: rgb(0x111119), stepOffDeep: rgb(0x0A0A10),
        emptySlotFill: rgb(0x0F0F16),
        glow: 1.9)

    /// Deep slate-blue desk with aqua channel displays — Studio Slate taken
    /// colder and wetter.
    static let harbor = ThemePalette(
        id: "Harbor", gold: rgb(0x3FD0E8), blue: rgb(0x141E24),
        navy: rgb(0x080E12), surface: rgb(0x25373F), isLight: false,
        flair: .hardware,
        panel: rgb(0x0E1519), ledWell: rgb(0x030C10), accentBright: rgb(0x96EAF7),
        texture: .brushed, hotLEDs: true,
        stepOff: rgb(0x101A1E), stepOffDeep: rgb(0x0A1114),
        emptySlotFill: rgb(0x0E171B),
        glow: 2.0)

    /// True black under electric cyan — the loudest display in the set, and
    /// the reference for what the glow token can do.
    static let voltage = ThemePalette(
        id: "Voltage", gold: rgb(0x2BE9FF), blue: rgb(0x0E1113),
        navy: rgb(0x030405), surface: rgb(0x22282B), isLight: false,
        flair: .hardware,
        panel: rgb(0x0A0D0F), ledWell: rgb(0x02090C), accentBright: rgb(0x9BF6FF),
        hotLEDs: true,
        stepOff: rgb(0x0C0F11), stepOffDeep: rgb(0x06080A),
        emptySlotFill: rgb(0x0A0D0F))

    /// Light of Sapphire: cool porcelain face, deep azure engraving.
    static let porcelainBlue = ThemePalette(
        id: "Porcelain Blue", gold: rgb(0x0A63C4), blue: rgb(0xCFD8E4),
        navy: rgb(0xD9E1EA), surface: rgb(0xF1F5F9), isLight: true,
        flair: .hardware,
        panel: rgb(0xC5CFDD), ledWell: rgb(0x03070F), accentBright: rgb(0x2E90FF),
        texture: .brushed, hotLEDs: true,
        stepOff: rgb(0xBCC7D6), stepOffDeep: rgb(0xAFBBCB),
        emptySlotFill: rgb(0xC1CBD9))

    /// Light of Glacier: bleached cool white, deep ice engraving.
    static let glacierWhite = ThemePalette(
        id: "Glacier White", gold: rgb(0x1E7FA8), blue: rgb(0xDCE4E8),
        navy: rgb(0xE6ECEF), surface: rgb(0xF7FAFB), isLight: true,
        flair: .hardware,
        panel: rgb(0xD1DADF), ledWell: rgb(0x040A10), accentBright: rgb(0x64C8F0),
        hotLEDs: true,
        stepOff: rgb(0xC8D2D8), stepOffDeep: rgb(0xBBC6CD),
        emptySlotFill: rgb(0xCDD7DC),
        glow: 2.1)

    /// Light of Indigo: chalk-lavender face, ink-indigo engraving.
    static let chalkIndigo = ThemePalette(
        id: "Chalk Indigo", gold: rgb(0x3A3AC4), blue: rgb(0xD6D6E4),
        navy: rgb(0xE0E0EC), surface: rgb(0xF3F3F9), isLight: true,
        flair: .hardware,
        panel: rgb(0xCACADB), ledWell: rgb(0x06060E), accentBright: rgb(0x7B7CFF),
        hotLEDs: true,
        stepOff: rgb(0xC2C2D4), stepOffDeep: rgb(0xB5B5C9),
        emptySlotFill: rgb(0xC7C7D8),
        glow: 1.9)

    /// Light of Harbor: sea-mist gray face, deep aqua engraving.
    static let harborMist = ThemePalette(
        id: "Harbor Mist", gold: rgb(0x0E7A94), blue: rgb(0xD0DBDF),
        navy: rgb(0xDAE4E8), surface: rgb(0xF0F5F7), isLight: true,
        flair: .hardware,
        panel: rgb(0xC6D2D7), ledWell: rgb(0x030C10), accentBright: rgb(0x3FD0E8),
        texture: .brushed, hotLEDs: true,
        stepOff: rgb(0xBDCAD0), stepOffDeep: rgb(0xB0BEC5),
        emptySlotFill: rgb(0xC2CFD4),
        glow: 2.0)

    /// Light of Voltage: arc-white face, teal-cyan engraving.
    static let arcWhite = ThemePalette(
        id: "Arc White", gold: rgb(0x00808F), blue: rgb(0xDCE6E8),
        navy: rgb(0xE8F0F2), surface: rgb(0xF9FCFD), isLight: true,
        flair: .hardware,
        panel: rgb(0xD0DCDF), ledWell: rgb(0x02090C), accentBright: rgb(0x2BE9FF),
        hotLEDs: true,
        stepOff: rgb(0xC7D4D7), stepOffDeep: rgb(0xBAC8CC),
        emptySlotFill: rgb(0xCCD8DB))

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

    /// The shipping list: thirty finishes, curated down from fifty-five so
    /// the picker stays scannable — twelve dark metals ordered by hue, two
    /// light metals, twelve old-gear tributes, and the four cool-instrument
    /// finishes. Everything cut stays defined below and can be restored by
    /// adding its name back here; the cuts were near-duplicates of a
    /// stronger sibling, not failures. Six of the thirty are light finishes,
    /// which suits a mostly-dark-room instrument.
    ///
    /// The legacy WVU/classic palettes stay defined
    /// but unlisted — restore any of them by adding it back here (saved ids
    /// that aren't listed fall back to Titanium Brushed via `named`).
    static let all: [ThemePalette] = [
        titaniumBrushed, obsidianIce, brushedSteel, modularYellow,
        consoleBrass, vintageVU, acidBox, tidal, studioSlate, rackCobalt,
        ultraviolet, synthwaveSteel,
        // Light finishes
        aluminum, arcticSteel,
        // Old-gear tributes
        blueStripe, eightOhEight, twelveHundred, threeThousand, tapeEcho,
        seventyThree, waveBlue, terminal, compactRed, blueMarvin,
        eighty, exAy,
        // Cool-instrument finishes
        sapphire, voltage, porcelainBlue, arcWhite,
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

/// Scales every LED bloom by the current palette's `glow` multiplier.
///
/// Each call site keeps its own hand-tuned base values — the relationship
/// between the wells, the readouts and the faders is deliberate — and this
/// only stretches them together. Opacity clamps at 1 so a hot palette
/// saturates rather than overflowing; radius is free to grow, which is what
/// actually reads as "glowier" once opacity has topped out.
enum Bloom {
    /// Palettes that opted out of `hotLEDs` are never scaled. Their well
    /// halos are hardcoded to `.clear` at radius 0, so a multiplier could
    /// only brighten their borders and faders — leaving trim that glows
    /// around displays that can't. Quiet finishes stay quiet by
    /// construction, whatever `glow` says.
    static var scale: Double {
        let palette = ThemeStore.shared.current
        return palette.hotLEDs ? palette.glow : 1
    }
    static func opacity(_ base: Double) -> Double { min(1, base * scale) }
    static func radius(_ base: Double) -> CGFloat { CGFloat(base * scale) }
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
    /// LED display ink — gold unless the palette splits its display hue.
    static var wvuLEDInk: Color {
        let palette = ThemeStore.shared.current
        return palette.ledInk ?? palette.gold
    }
    /// Bright gradient partner of the display ink (glows, meter fills).
    static var wvuLEDInkBright: Color {
        let palette = ThemeStore.shared.current
        if let ink = palette.ledInk { return palette.ledInkBright ?? ink }
        return palette.accentBright ?? palette.gold
    }
    /// Dim LED ink (off/idle readouts). LED wells stay near-black in every
    /// palette, but light palettes darken their accent for paper contrast —
    /// fading THAT to 35% vanishes on the well, so lighten instead of fade.
    /// A split display ink was chosen FOR the dark well, so it dims the
    /// classic way — the lighten path would render idle brighter than lit.
    static var wvuGoldDimLED: Color {
        let palette = ThemeStore.shared.current
        if let ink = palette.ledInk { return ink.opacity(0.35) }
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
            // Warm-white hairlines catch the light on dark metal; on light
            // metal the grain is the shadow side, so the lines go dark.
            let ink = (ThemeStore.shared.current.isLight
                       ? Color.black
                       : Color(red: 1, green: 248 / 255, blue: 230 / 255))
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
        // Light chassis: soften the machined black edge and the drop
        // shadow — a 60% black border on ivory rubber reads as a marker
        // outline, not an edge.
        let light = ThemeStore.shared.current.isLight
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
                                 .black.opacity(light ? 0.10 : (pressed ? 0.32 : 0.35))],
                        startPoint: .top, endPoint: .bottom))
            )
            .overlay(
                RoundedRectangle(cornerRadius: corner)
                    .strokeBorder(
                        selected ? AnyShapeStyle(Color.wvuGold)
                                 : AnyShapeStyle(Color.black.opacity(light ? 0.28 : 0.6)),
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
            .shadow(color: .black.opacity(light ? (pressed ? 0.12 : 0.28) : (pressed ? 0.2 : 0.5)),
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
            if let stripe = palette.stripe {
                // Painted livery band, tucked under the tab strip. This
                // background is each PAGE's backdrop — its y=0 already sits
                // at the tab strip's bottom edge, so the tuck offset is
                // small (148 here once landed the band mid-content). Drawn
                // before the grain/sheen so the texture rides over it —
                // enamel on the metal, not a floating UI element.
                VStack(spacing: 0) {
                    Spacer().frame(height: 10)
                    Rectangle()
                        .fill(stripe)
                        .frame(height: 16)
                        .overlay(alignment: .top) {
                            Color.black.opacity(0.3).frame(height: 1)
                        }
                        .overlay(alignment: .bottom) {
                            Color.white.opacity(0.07).frame(height: 1)
                        }
                    Spacer(minLength: 0)
                }
            }
            if palette.texture == .brushed {
                // Brushed metal: horizontal hairline grain plus one diagonal
                // sheen band (~115°) across the chassis. On light metal the
                // band reads as shade, not shine.
                BrushedGrain()
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.30),
                        .init(color: palette.isLight
                                ? Color.black.opacity(0.04)
                                : Color(red: 1, green: 248 / 255, blue: 230 / 255)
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
