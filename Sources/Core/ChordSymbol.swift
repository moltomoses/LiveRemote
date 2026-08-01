import Foundation

// Chord symbols as text: "Cmaj7", "Bm7/2", "Aadd11/D", "Dmaj9 1-5-3-7".
//
// Two independent things are being spelled here, and they are NOT the same
// thing (a distinction the Chord AI grid makes by putting them on separate
// lines):
//
//   * the SLASH takes a note letter and names the bass — the inversion.
//     "Cmaj7/G" is the same four pitch classes with G at the bottom.
//   * the VOICING is how all the notes are arranged: which octave each tone
//     lands in, what gets doubled, what ends up on top. C-E-G-B, C-G-E-B and
//     G-B-C-E are one chord with three different voicings.
//
// So a trailing digit is a voicing (a preset index), a trailing degree list
// like "1-5-3-7" spells the arrangement literally from the bass up, and a
// slashed LETTER is the bass note. "E/5" is E major in voicing 5;
// "Aadd11/D" is A add11 over a D bass.

/// One chord tone: the scale degree it spells (1, 3, 5, 7, 9, 11, 13) and how
/// far above the root it sits in close position. Degrees carry the alteration
/// in the semitone, not the number — a b3 is `ChordTone(3, 3)`.
struct ChordTone: Equatable {
    let degree: Int
    let semitone: Int

    init(_ degree: Int, _ semitone: Int) {
        self.degree = degree
        self.semitone = semitone
    }
}

struct ChordQuality {
    let label: String       // builder picker label
    let suffix: String      // canonical suffix used when naming the chord
    let tones: [ChordTone]
    /// Everything the text parser accepts for this quality. Case matters:
    /// "M9" is major 9, "m9" is minor 9.
    let aliases: [String]

    var intervals: [Int] { tones.map(\.semitone) }

    func semitone(forDegree degree: Int) -> Int? {
        tones.first { $0.degree == degree }?.semitone
    }
}

enum ChordQualities {
    /// ORDER IS PERSISTED. `StoredChord.quality` is an index into this table
    /// (via `ChordBank.qualities`), so the first fourteen entries must keep
    /// their original order and new qualities may only be APPENDED — an
    /// insertion silently rewrites every chord a user already saved.
    static let all: [ChordQuality] = [
        ChordQuality(label: "Major", suffix: "", tones: [ChordTone(1, 0), ChordTone(3, 4), ChordTone(5, 7)],
                     aliases: ["maj", "M", "Δ"]),
        ChordQuality(label: "Minor", suffix: "m", tones: [ChordTone(1, 0), ChordTone(3, 3), ChordTone(5, 7)],
                     aliases: ["m", "min", "-"]),
        ChordQuality(label: "Diminished", suffix: "dim", tones: [ChordTone(1, 0), ChordTone(3, 3), ChordTone(5, 6)],
                     aliases: ["dim", "°", "o"]),
        ChordQuality(label: "Augmented", suffix: "aug", tones: [ChordTone(1, 0), ChordTone(3, 4), ChordTone(5, 8)],
                     aliases: ["aug", "+", "#5"]),
        ChordQuality(label: "Sus2", suffix: "sus2", tones: [ChordTone(1, 0), ChordTone(2, 2), ChordTone(5, 7)],
                     aliases: ["sus2"]),
        ChordQuality(label: "Sus4", suffix: "sus4", tones: [ChordTone(1, 0), ChordTone(4, 5), ChordTone(5, 7)],
                     aliases: ["sus4", "sus"]),
        ChordQuality(label: "6", suffix: "6", tones: [ChordTone(1, 0), ChordTone(3, 4), ChordTone(5, 7), ChordTone(6, 9)],
                     aliases: ["6", "maj6", "M6"]),
        ChordQuality(label: "Minor 6", suffix: "m6", tones: [ChordTone(1, 0), ChordTone(3, 3), ChordTone(5, 7), ChordTone(6, 9)],
                     aliases: ["m6", "min6", "-6"]),
        ChordQuality(label: "Dominant 7", suffix: "7", tones: [ChordTone(1, 0), ChordTone(3, 4), ChordTone(5, 7), ChordTone(7, 10)],
                     aliases: ["7", "dom7"]),
        ChordQuality(label: "Major 7", suffix: "maj7", tones: [ChordTone(1, 0), ChordTone(3, 4), ChordTone(5, 7), ChordTone(7, 11)],
                     aliases: ["maj7", "M7", "Δ7", "Δ"]),
        ChordQuality(label: "Minor 7", suffix: "m7", tones: [ChordTone(1, 0), ChordTone(3, 3), ChordTone(5, 7), ChordTone(7, 10)],
                     aliases: ["m7", "min7", "-7"]),
        ChordQuality(label: "9", suffix: "9", tones: [ChordTone(1, 0), ChordTone(3, 4), ChordTone(5, 7), ChordTone(7, 10), ChordTone(9, 14)],
                     aliases: ["9", "dom9"]),
        ChordQuality(label: "Add 9", suffix: "add9", tones: [ChordTone(1, 0), ChordTone(3, 4), ChordTone(5, 7), ChordTone(9, 14)],
                     aliases: ["add9", "add2"]),
        ChordQuality(label: "Minor 9", suffix: "m9", tones: [ChordTone(1, 0), ChordTone(3, 3), ChordTone(5, 7), ChordTone(7, 10), ChordTone(9, 14)],
                     aliases: ["m9", "min9", "-9"]),

        // --- appended 2026-07-25 for text entry; append only, never insert ---
        ChordQuality(label: "Major 9", suffix: "maj9", tones: [ChordTone(1, 0), ChordTone(3, 4), ChordTone(5, 7), ChordTone(7, 11), ChordTone(9, 14)],
                     aliases: ["maj9", "M9", "Δ9"]),
        ChordQuality(label: "6/9", suffix: "6/9", tones: [ChordTone(1, 0), ChordTone(3, 4), ChordTone(5, 7), ChordTone(6, 9), ChordTone(9, 14)],
                     aliases: ["6/9", "69", "6add9", "M69"]),
        ChordQuality(label: "Add 11", suffix: "add11", tones: [ChordTone(1, 0), ChordTone(3, 4), ChordTone(5, 7), ChordTone(11, 17)],
                     aliases: ["add11", "add4"]),
        ChordQuality(label: "Minor 11", suffix: "m11", tones: [ChordTone(1, 0), ChordTone(3, 3), ChordTone(5, 7), ChordTone(7, 10), ChordTone(9, 14), ChordTone(11, 17)],
                     aliases: ["m11", "min11", "-11"]),
        ChordQuality(label: "11", suffix: "11", tones: [ChordTone(1, 0), ChordTone(3, 4), ChordTone(5, 7), ChordTone(7, 10), ChordTone(9, 14), ChordTone(11, 17)],
                     aliases: ["11", "dom11"]),
        ChordQuality(label: "13", suffix: "13", tones: [ChordTone(1, 0), ChordTone(3, 4), ChordTone(5, 7), ChordTone(7, 10), ChordTone(9, 14), ChordTone(13, 21)],
                     aliases: ["13", "dom13"]),
        ChordQuality(label: "Major 13", suffix: "maj13", tones: [ChordTone(1, 0), ChordTone(3, 4), ChordTone(5, 7), ChordTone(7, 11), ChordTone(9, 14), ChordTone(13, 21)],
                     aliases: ["maj13", "M13", "Δ13"]),
        ChordQuality(label: "Minor 13", suffix: "m13", tones: [ChordTone(1, 0), ChordTone(3, 3), ChordTone(5, 7), ChordTone(7, 10), ChordTone(9, 14), ChordTone(13, 21)],
                     aliases: ["m13", "min13", "-13"]),
        ChordQuality(label: "Minor/Major 7", suffix: "mMaj7", tones: [ChordTone(1, 0), ChordTone(3, 3), ChordTone(5, 7), ChordTone(7, 11)],
                     aliases: ["mMaj7", "mM7", "minmaj7", "-Δ7"]),
        ChordQuality(label: "Diminished 7", suffix: "dim7", tones: [ChordTone(1, 0), ChordTone(3, 3), ChordTone(5, 6), ChordTone(7, 9)],
                     aliases: ["dim7", "°7", "o7"]),
        ChordQuality(label: "Half-Diminished", suffix: "m7b5", tones: [ChordTone(1, 0), ChordTone(3, 3), ChordTone(5, 6), ChordTone(7, 10)],
                     aliases: ["m7b5", "min7b5", "ø", "ø7", "-7b5"]),
        ChordQuality(label: "7 Sus4", suffix: "7sus4", tones: [ChordTone(1, 0), ChordTone(4, 5), ChordTone(5, 7), ChordTone(7, 10)],
                     aliases: ["7sus4", "7sus"]),
        ChordQuality(label: "Augmented 7", suffix: "aug7", tones: [ChordTone(1, 0), ChordTone(3, 4), ChordTone(5, 8), ChordTone(7, 10)],
                     aliases: ["aug7", "7#5", "+7"]),
        ChordQuality(label: "7b9", suffix: "7b9", tones: [ChordTone(1, 0), ChordTone(3, 4), ChordTone(5, 7), ChordTone(7, 10), ChordTone(9, 13)],
                     aliases: ["7b9"]),
        ChordQuality(label: "7#9", suffix: "7#9", tones: [ChordTone(1, 0), ChordTone(3, 4), ChordTone(5, 7), ChordTone(7, 10), ChordTone(9, 15)],
                     aliases: ["7#9"]),
        ChordQuality(label: "7#11", suffix: "7#11", tones: [ChordTone(1, 0), ChordTone(3, 4), ChordTone(5, 7), ChordTone(7, 10), ChordTone(9, 14), ChordTone(11, 18)],
                     aliases: ["7#11"]),
    ]

    /// Aliases longest-first so "m7b5" wins over "m7" and "7sus4" over "7".
    /// Case-sensitive by construction: "M9" and "m9" are different chords.
    static let aliasTable: [(alias: String, index: Int)] = {
        var pairs: [(String, Int)] = []
        for (i, q) in all.enumerated() {
            for a in q.aliases { pairs.append((a, i)) }
            if !q.suffix.isEmpty && !q.aliases.contains(q.suffix) { pairs.append((q.suffix, i)) }
        }
        return pairs.sorted { $0.0.count > $1.0.count }.map { (alias: $0.0, index: $0.1) }
    }()
}

/// How the tones get arranged. `.preset` picks a stock shape; `.degrees`
/// spells the arrangement literally from the bass up, so "1-5-3-7" is
/// C-G-E-B and "5-7-1-3" is G-B-C-E.
enum ChordVoicing: Equatable {
    case preset(Int)
    case degrees([Int])

    /// Preset 0-4 line up with the 1-5 voicing numbers Chord AI prints under
    /// each chord — our reading of that ladder, not their exact library, so
    /// the builder always shows the resulting notes for comparison.
    /// No quartal entry: stacking fourths needs scale tones the chord symbol
    /// doesn't carry, so a chord-tones-only version just reproduces Close.
    static let presetNames = ["Close", "Drop 2", "Drop 3", "Spread", "Wide",
                             "Shell", "Rootless", "Octaves"]

    var displayName: String {
        switch self {
        case .preset(let i):
            return Self.presetNames.indices.contains(i) ? Self.presetNames[i] : "Close"
        case .degrees(let d):
            return d.map(String.init).joined(separator: "-")
        }
    }

    /// Round-trips through `StoredChord.spec`.
    var specToken: String {
        switch self {
        case .preset(let i): return String(i + 1)
        case .degrees(let d): return d.map(String.init).joined(separator: "-")
        }
    }
}

enum ChordVoicer {
    /// Absolute MIDI notes for `tones` rooted at `root`, arranged by `voicing`,
    /// with an optional slash bass underneath. Output is deduplicated and
    /// ascending — the arrangement lives in which octave each tone landed in,
    /// which the absolute pitches already carry.
    static func notes(tones: [ChordTone], root: Int, voicing: ChordVoicing,
                      bassClass: Int? = nil) -> [Int] {
        var out: [Int]
        switch voicing {
        case .degrees(let list):
            out = stack(degrees: list, tones: tones, root: root)
        case .preset(let index):
            out = preset(index, tones: tones, root: root)
        }
        if out.isEmpty { out = tones.map { root + $0.semitone } }

        // Slash bass: nearest octave of that pitch class strictly below the
        // lowest voiced note, so the named note really is the bottom.
        if let bassClass, let lowest = out.min() {
            let pc = ((bassClass % 12) + 12) % 12
            var bass = lowest - (((lowest % 12) - pc + 12) % 12)
            if bass >= lowest { bass -= 12 }
            out.append(bass)
        }
        return Array(Set(out)).filter { (0...127).contains($0) }.sorted()
    }

    /// Places each degree above the previous note — literally "starting from
    /// the bass going up". Degrees the chord doesn't contain are skipped; a
    /// repeated degree lands an octave higher, so "1-5-3-1" doubles the root.
    private static func stack(degrees: [Int], tones: [ChordTone], root: Int) -> [Int] {
        var out: [Int] = []
        for degree in degrees {
            guard let semitone = tones.first(where: { $0.degree == degree })?.semitone else { continue }
            let pc = ((semitone % 12) + 12) % 12
            var note = root + pc
            if let last = out.last {
                while note <= last { note += 12 }
            }
            out.append(note)
        }
        return out
    }

    private static func preset(_ index: Int, tones: [ChordTone], root: Int) -> [Int] {
        let close = tones.map { root + $0.semitone }.sorted()
        func degreeNotes(_ degrees: [Int]) -> [Int] {
            stack(degrees: degrees, tones: tones, root: root)
        }
        switch index {
        case 1:   // Drop 2 — second voice from the top drops an octave
            guard close.count >= 3 else { return close }
            var v = close
            v[v.count - 2] -= 12
            return v
        case 2:   // Drop 3 — third voice from the top drops an octave
            guard close.count >= 4 else { return preset(1, tones: tones, root: root) }
            var v = close
            v[v.count - 3] -= 12
            return v
        case 3:   // Spread — root and 5th low, the colour tones stacked above
            var v = [root]
            if let fifth = tones.first(where: { $0.degree == 5 })?.semitone {
                v.append(root + fifth)
            }
            let uppers = tones.filter { $0.degree != 1 && $0.degree != 5 }
                              .sorted { $0.semitone < $1.semitone }
                              .map(\.degree)
            for note in stackAbove(degrees: uppers, tones: tones, root: root, floor: v.last ?? root) {
                v.append(note)
            }
            return v
        case 4:   // Wide — bass root with the whole close chord an octave up
            return [root] + close.map { $0 + 12 }
        case 5:   // Shell — root, 3rd, 7th (guide tones, no 5th)
            let v = degreeNotes([1, 3, 7])
            return v.count >= 2 ? v : close
        case 6:   // Rootless — 3rd, 5th, 7th, 9th; the bass player has the root
            let v = degreeNotes([3, 5, 7, 9])
            return v.count >= 3 ? v : close
        case 7:   // Octaves — the close chord doubled an octave up
            return close + close.map { $0 + 12 }
        default:  // Close — plain stack of thirds from the root
            return close
        }
    }

    /// Same ascending stack as `stack(degrees:)` but starting above a given
    /// note rather than at the root.
    private static func stackAbove(degrees: [Int], tones: [ChordTone], root: Int,
                                   floor: Int) -> [Int] {
        var out: [Int] = []
        var last = floor
        for degree in degrees {
            guard let semitone = tones.first(where: { $0.degree == degree })?.semitone else { continue }
            let pc = ((semitone % 12) + 12) % 12
            var note = root + pc
            while note <= last { note += 12 }
            out.append(note)
            last = note
        }
        return out
    }

}

/// A chord symbol parsed out of text.
struct ChordSymbol: Equatable {
    var rootClass: Int
    var qualityIndex: Int
    var bassClass: Int?
    var voicing: ChordVoicing
    var octave: Int

    var quality: ChordQuality { ChordQualities.all[qualityIndex] }

    /// Root MIDI note. Octave numbering matches the rest of the app
    /// (Ableton convention — note 60 is C3).
    var rootNote: Int { (octave + 2) * 12 + rootClass }

    var notes: [Int] {
        ChordVoicer.notes(tones: quality.tones, root: rootNote, voicing: voicing,
                          bassClass: bassClass == rootClass ? nil : bassClass)
    }

    /// "Bm7", "Aadd11/D" — the name shown on the pad. The voicing is
    /// deliberately not in here; it doesn't change what the chord IS.
    var name: String {
        let base = NoteNames.names[rootClass] + quality.suffix
        guard let bassClass, bassClass != rootClass else { return base }
        return base + "/" + NoteNames.names[bassClass]
    }

    /// Canonical round-trip text, e.g. "Cmaj7/G@3 1-5-3-7".
    var spec: String {
        var s = NoteNames.names[rootClass] + quality.suffix
        if let bassClass, bassClass != rootClass { s += "/" + NoteNames.names[bassClass] }
        s += "@\(octave) " + voicing.specToken
        return s
    }

    var stored: StoredChord {
        StoredChord(name: name, notes: notes,
                    rootClass: rootClass, octave: octave, quality: qualityIndex,
                    bassClass: bassClass ?? rootClass,
                    voicing: { if case .preset(let i) = voicing { return i } else { return nil } }(),
                    spec: spec)
    }
}

enum ChordParser {
    /// Parses one chord symbol. Accepted shapes:
    ///
    ///   Cmaj7            root + quality
    ///   Aadd11/D         slash LETTER  → bass note (inversion)
    ///   E/5   E 5        trailing DIGIT → voicing preset 1-9
    ///   Cmaj7 1-5-3-7    degree list    → arrangement spelled bass-up
    ///   Dmaj9@4          @N             → octave register
    ///
    /// `defaultOctave` applies when the text doesn't carry an `@`.
    static func parse(_ raw: String, defaultOctave: Int = 3) -> ChordSymbol? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        // Chord AI prints the voicing on its own line under the chord name.
        text = text.replacingOccurrences(of: "\n", with: " ")

        var octave = defaultOctave
        var voicing: ChordVoicing?
        var bassClass: Int?

        // @N register, anywhere in the token
        if let at = text.firstIndex(of: "@") {
            let after = text[text.index(after: at)...]
            let digits = after.prefix { $0.isNumber || $0 == "-" }
            if let o = Int(digits) { octave = max(-2, min(6, o)) }
            text = String(text[..<at]) + after.dropFirst(digits.count)
            text = text.trimmingCharacters(in: .whitespaces)
        }

        // Trailing voicing token, space-separated: "E 5" or "Cmaj7 1-5-3-7"
        let parts = text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        if parts.count >= 2, let v = parseVoicing(parts[parts.count - 1]) {
            voicing = v
            text = parts.dropLast().joined(separator: " ")
        } else {
            text = parts.joined(separator: " ")
        }

        // Slash: a LETTER is the bass note, a DIGIT is the voicing. This is
        // the one place the two notations collide, and Chord AI's own
        // "Aadd11/D" next to "E / 5" is what settles it.
        if let slash = text.lastIndex(of: "/") {
            let tail = String(text[text.index(after: slash)...])
                .trimmingCharacters(in: .whitespaces)
            if let first = tail.first, first.isNumber {
                if voicing == nil, let v = parseVoicing(tail) { voicing = v }
                text = String(text[..<slash])
            } else if let pc = noteClass(tail) {
                bassClass = pc
                text = String(text[..<slash])
            }
            // Anything else (e.g. the "/9" inside "6/9") stays put for the
            // quality matcher below.
        }

        text = text.trimmingCharacters(in: .whitespaces)
        guard let (rootClass, rest) = parseRoot(text) else { return nil }
        guard let qualityIndex = parseQuality(rest) else { return nil }

        return ChordSymbol(rootClass: rootClass, qualityIndex: qualityIndex,
                           bassClass: bassClass, voicing: voicing ?? .preset(0),
                           octave: octave)
    }

    /// Splits a whole progression — "E/5, Bm7/2, DM9/4, A/1" — on commas,
    /// pipes, newlines or runs of spaces. Returns one entry per chord with
    /// the text that produced it, so the UI can show what failed to parse.
    static func parseProgression(_ raw: String, defaultOctave: Int = 3)
        -> [(text: String, chord: ChordSymbol?)] {
        let separators = CharacterSet(charactersIn: ",|\n\r\t")
        let tokens = raw.components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return tokens.map { (text: $0, chord: parse($0, defaultOctave: defaultOctave)) }
    }

    /// "1-5-3-7" → explicit arrangement; "4" → preset 4 (1-based in the text,
    /// 0-based internally); "drop2" / "spread" → named preset.
    static func parseVoicing(_ token: String) -> ChordVoicing? {
        let t = token.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return nil }

        if t.contains("-") {
            let degrees = t.split(separator: "-").compactMap { Int($0) }
            guard degrees.count >= 2, degrees.allSatisfy({ (1...13).contains($0) }) else { return nil }
            return .degrees(degrees)
        }
        if let n = Int(t) {
            guard (1...ChordVoicing.presetNames.count).contains(n) else { return nil }
            return .preset(n - 1)
        }
        let normalized = t.lowercased().replacingOccurrences(of: " ", with: "")
        let named: [String: Int] = [
            "close": 0, "closed": 0, "thirds": 0,
            "drop2": 1, "d2": 1,
            "drop3": 2, "d3": 2,
            "spread": 3, "open": 3,
            "wide": 4,
            "shell": 5, "guide": 5,
            "rootless": 6,
            "octaves": 7, "octave": 7, "oct": 7,
        ]
        return named[normalized].map { .preset($0) }
    }

    /// Leading note name → pitch class plus whatever followed it.
    private static func parseRoot(_ text: String) -> (Int, String)? {
        guard let first = text.first else { return nil }
        let letters: [Character: Int] = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]
        guard let base = letters[Character(first.uppercased())] else { return nil }
        var pc = base
        var rest = text.dropFirst()
        if let accidental = rest.first {
            if accidental == "#" || accidental == "♯" {
                pc += 1; rest = rest.dropFirst()
            } else if accidental == "b" || accidental == "♭" {
                // "b" is only an accidental when something follows that isn't
                // a quality of its own — "Bb" vs "B" then nothing. A bare
                // trailing "b" after a root letter is always a flat.
                pc -= 1; rest = rest.dropFirst()
            }
        }
        return (((pc % 12) + 12) % 12, String(rest))
    }

    /// Whole-string note name, for the bass side of a slash.
    static func noteClass(_ text: String) -> Int? {
        guard let (pc, rest) = parseRoot(text.trimmingCharacters(in: .whitespaces)),
              rest.isEmpty else { return nil }
        return pc
    }

    private static func parseQuality(_ text: String) -> Int? {
        let t = text.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return 0 }   // bare root = major triad
        for entry in ChordQualities.aliasTable where t == entry.alias {
            return entry.index
        }
        return nil
    }
}
