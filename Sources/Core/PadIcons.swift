import Foundation
import Observation

/// Drum-type identity for a pad, shown as a two-letter silkscreen badge
/// (KK, SN, CH…) in the pad's corner. Resolution order per pad: manual
/// override → sample-name keyword match → General MIDI map. The GM fallback
/// applies only on tracks with no drum rack (plugin instruments), where the
/// note number is all there is to go on.
enum DrumClass: String, CaseIterable, Identifiable {
    case kick, snare, clap, closedHat, openHat, ride, crash, tom
    case perc, shaker, rim, cowbell, bass, fx, vox

    var id: String { rawValue }

    /// The two-letter silkscreen legend.
    var badge: String {
        switch self {
        case .kick: return "KK"
        case .snare: return "SN"
        case .clap: return "CP"
        case .closedHat: return "CH"
        case .openHat: return "OH"
        case .ride: return "RD"
        case .crash: return "CR"
        case .tom: return "TM"
        case .perc: return "PC"
        case .shaker: return "SH"
        case .rim: return "RM"
        case .cowbell: return "CB"
        case .bass: return "BS"
        case .fx: return "FX"
        case .vox: return "VX"
        }
    }

    var label: String {
        switch self {
        case .kick: return "Kick"
        case .snare: return "Snare"
        case .clap: return "Clap"
        case .closedHat: return "Closed Hat"
        case .openHat: return "Open Hat"
        case .ride: return "Ride"
        case .crash: return "Crash"
        case .tom: return "Tom"
        case .perc: return "Perc"
        case .shaker: return "Shaker"
        case .rim: return "Rim"
        case .cowbell: return "Cowbell"
        case .bass: return "808 / Bass"
        case .fx: return "FX"
        case .vox: return "Vox"
        }
    }

    /// Best guess from a sample name ("808 Kick 3", "HH_Closed.wav"…).
    /// Full words match anywhere; two-letter producer codes (BD, SD, HH…)
    /// only as whole tokens, so "sdrum" can't read as a snare.
    static func classify(_ name: String) -> DrumClass? {
        let lower = name.lowercased()
        let tokens = Set(lower.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init))
        func has(_ words: String...) -> Bool { words.contains { lower.contains($0) } }
        func code(_ codes: String...) -> Bool { codes.contains { tokens.contains($0) } }
        // Whole token, optionally pluralized or numbered ("tom", "toms",
        // "tom2") — protects short words that substring-match everywhere
        // ("stomp", "custom", "shatter").
        func word(_ w: String) -> Bool {
            tokens.contains {
                $0 == w || $0 == w + "s"
                    || ($0.hasPrefix(w) && $0.count > w.count
                        && $0.dropFirst(w.count).allSatisfy(\.isNumber))
            }
        }

        // Order matters: "bass drum" must win over "bass", "rimshot" must be
        // checked before "snare" packs that name rims "Snare Rim", and hats
        // split open/closed inside one branch.
        if has("kick", "bassdrum", "bass drum") || code("bd", "kck", "kik") { return .kick }
        if has("rimshot", "rim shot", "sidestick", "side stick") || code("rim", "rs") { return .rim }
        if has("snare", "snr") || code("sd", "sn") { return .snare }
        if has("clap") || code("cp", "clp") { return .clap }
        if word("hat") || has("hihat", "hi-hat") || code("hh") {
            return has("open") || code("oh", "ohh") ? .openHat : .closedHat
        }
        if code("oh") { return .openHat }
        if code("ch") { return .closedHat }
        if has("ride") || code("rd") { return .ride }
        if has("crash", "splash", "china", "cym") || code("cr", "cy") { return .crash }
        if word("tom") || has("tomtom", "floortom", "floor")
            || code("tm", "ft", "mt", "ht", "lt") { return .tom }
        if has("shaker", "shake", "maraca", "cabasa") { return .shaker }
        if has("cowbell", "cow bell") || code("cb") { return .cowbell }
        if has("conga", "bongo", "timbale", "clave", "block", "agogo", "guiro",
               "cuica", "triangle", "tamb", "perc") { return .perc }
        if has("vox", "vocal", "voice", "chant", "shout") { return .vox }
        if has("riser", "sweep", "impact", "reverse", "noise", "zap", "laser")
            || code("fx") { return .fx }
        if has("sub", "bass") || code("808") { return .bass }
        return nil
    }

    /// General MIDI percussion defaults — the fallback for plugin tracks,
    /// where Live exposes no per-pad names. Wrong for chromatic samplers,
    /// which is exactly what per-pad overrides are for.
    static func generalMIDI(note: Int) -> DrumClass? {
        switch note {
        case 35, 36: return .kick
        case 37: return .rim
        case 38, 40: return .snare
        case 39: return .clap
        case 41, 43, 45, 47, 48, 50: return .tom
        case 42, 44: return .closedHat
        case 46: return .openHat
        case 49, 52, 55, 57: return .crash
        case 51, 53, 59: return .ride
        case 54, 58: return .perc          // tambourine, vibraslap
        case 56: return .cowbell
        case 60...68: return .perc         // bongos, congas, timbales, agogôs
        case 69, 70: return .shaker        // cabasa, maracas
        case 71...81: return .perc         // güiro, claves, blocks, cuíca…
        default: return nil
        }
    }
}

/// Per-pad icon overrides, persisted in UserDefaults. Two keyings, matching
/// how pads are identified: drum-rack pads by their sample name (the
/// override follows the sample to any track or bank), plugin pads by
/// instrument name + note (the note is all a plugin pad has). The stored
/// empty string means "explicitly hidden".
@Observable
final class PadIconStore {
    static let shared = PadIconStore()

    private static let sampleKey = "padIconsBySample"
    private static let noteKey = "padIconsByInstrumentNote"

    private var bySample: [String: String]
    private var byNote: [String: String]

    private init() {
        bySample = UserDefaults.standard.dictionary(forKey: Self.sampleKey)
            as? [String: String] ?? [:]
        byNote = UserDefaults.standard.dictionary(forKey: Self.noteKey)
            as? [String: String] ?? [:]
    }

    private func noteKey(_ instrument: String?, _ note: Int) -> String {
        "\(instrument ?? "?")#\(note)"
    }

    /// Raw stored override: class rawValue, "" (hidden), or nil (auto).
    func overrideValue(note: Int, sampleName: String?, instrumentName: String?) -> String? {
        if let sampleName { return bySample[sampleName] }
        return byNote[noteKey(instrumentName, note)]
    }

    /// nil = back to auto; hidden = no badge at all.
    func set(_ cls: DrumClass?, hidden: Bool = false,
             note: Int, sampleName: String?, instrumentName: String?) {
        let value: String? = hidden ? "" : cls?.rawValue
        if let sampleName {
            bySample[sampleName] = value
            UserDefaults.standard.set(bySample, forKey: Self.sampleKey)
        } else {
            byNote[noteKey(instrumentName, note)] = value
            UserDefaults.standard.set(byNote, forKey: Self.noteKey)
        }
    }

    /// What automatic resolution would show, ignoring any override.
    /// `hasDrumRack` gates the GM fallback: a rack's EMPTY pads stay blank
    /// rather than wearing GM guesses that belong to another instrument.
    func autoClass(note: Int, sampleName: String?, hasDrumRack: Bool) -> DrumClass? {
        if let sampleName { return DrumClass.classify(sampleName) }
        return hasDrumRack ? nil : DrumClass.generalMIDI(note: note)
    }

    /// The badge a pad should wear: override → classifier → GM.
    func resolve(note: Int, sampleName: String?, instrumentName: String?,
                 hasDrumRack: Bool) -> DrumClass? {
        if let value = overrideValue(note: note, sampleName: sampleName,
                                     instrumentName: instrumentName) {
            return value.isEmpty ? nil : DrumClass(rawValue: value)
        }
        return autoClass(note: note, sampleName: sampleName, hasDrumRack: hasDrumRack)
    }
}
