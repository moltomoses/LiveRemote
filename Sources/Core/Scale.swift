import Foundation
import Observation

/// Musical scales for scale lock: interval sets measured from the root.
enum ScaleType: Int, CaseIterable, Codable {
    case major, naturalMinor, dorian, phrygian, lydian, mixolydian
    case harmonicMinor, melodicMinor, majorPentatonic, minorPentatonic, blues

    var name: String {
        switch self {
        case .major: return "Major"
        case .naturalMinor: return "Minor"
        case .dorian: return "Dorian"
        case .phrygian: return "Phrygian"
        case .lydian: return "Lydian"
        case .mixolydian: return "Mixolydian"
        case .harmonicMinor: return "Harmonic Minor"
        case .melodicMinor: return "Melodic Minor"
        case .majorPentatonic: return "Major Pentatonic"
        case .minorPentatonic: return "Minor Pentatonic"
        case .blues: return "Blues"
        }
    }

    /// Short LED label for the chip.
    var abbr: String {
        switch self {
        case .major: return "MAJ"
        case .naturalMinor: return "MIN"
        case .dorian: return "DOR"
        case .phrygian: return "PHR"
        case .lydian: return "LYD"
        case .mixolydian: return "MIX"
        case .harmonicMinor: return "HMIN"
        case .melodicMinor: return "MMIN"
        case .majorPentatonic: return "PMAJ"
        case .minorPentatonic: return "PMIN"
        case .blues: return "BLU"
        }
    }

    var intervals: [Int] {
        switch self {
        case .major: return [0, 2, 4, 5, 7, 9, 11]
        case .naturalMinor: return [0, 2, 3, 5, 7, 8, 10]
        case .dorian: return [0, 2, 3, 5, 7, 9, 10]
        case .phrygian: return [0, 1, 3, 5, 7, 8, 10]
        case .lydian: return [0, 2, 4, 6, 7, 9, 11]
        case .mixolydian: return [0, 2, 4, 5, 7, 9, 10]
        case .harmonicMinor: return [0, 2, 3, 5, 7, 8, 11]
        case .melodicMinor: return [0, 2, 3, 5, 7, 9, 11]
        case .majorPentatonic: return [0, 2, 4, 7, 9]
        case .minorPentatonic: return [0, 3, 5, 7, 10]
        case .blues: return [0, 3, 5, 6, 7, 10]
        }
    }
}

/// App-wide scale state shared by the Pads and Seq surfaces — a
/// ThemeStore-style singleton so the sequencer can snapshot it for the
/// clock queue without environment plumbing. Disabled = plain chromatic
/// pads with no markings, exactly the pre-scale-lock app.
@Observable
final class ScaleStore {
    static let shared = ScaleStore()

    var enabled: Bool { didSet { persist(); onChange?() } }
    /// 0 = C … 11 = B.
    var root: Int { didSet { persist(); onChange?() } }
    var scale: ScaleType { didSet { persist(); onChange?() } }
    /// Push-style in-key layout: pads walk consecutive scale degrees
    /// (the root anchored at chromatic base 36, banks advancing by 16
    /// degrees) instead of chromatic semitones. Off = chromatic pads
    /// with in-scale/root markings.
    var inKey: Bool { didSet { persist(); onChange?() } }

    /// Wired by the app: the sequencer re-snapshots its clock-queue
    /// scale state whenever any of this changes.
    @ObservationIgnored var onChange: (() -> Void)?

    private init() {
        let d = UserDefaults.standard
        enabled = d.bool(forKey: "scaleEnabled")
        root = min(max(d.integer(forKey: "scaleRoot"), 0), 11)
        scale = ScaleType(rawValue: d.integer(forKey: "scaleType")) ?? .minorPentatonic
        inKey = d.bool(forKey: "scaleInKey")
    }

    private func persist() {
        let d = UserDefaults.standard
        d.set(enabled, forKey: "scaleEnabled")
        d.set(root, forKey: "scaleRoot")
        d.set(scale.rawValue, forKey: "scaleType")
        d.set(inKey, forKey: "scaleInKey")
    }

    /// Pad/degree index above chromatic base 36 → MIDI note under the
    /// current layout (chromatic unless enabled + in-key).
    func padNote(_ index: Int) -> Int {
        Self.mapped(index, enabled: enabled, inKey: inKey,
                    root: root, intervals: scale.intervals)
    }

    func inScale(_ pitch: Int) -> Bool {
        !enabled || scale.intervals.contains(((pitch % 12) - root + 12) % 12)
    }

    func isRoot(_ pitch: Int) -> Bool {
        enabled && ((pitch % 12) - root + 12) % 12 == 0
    }

    static func mapped(_ index: Int, enabled: Bool, inKey: Bool,
                       root: Int, intervals: [Int]) -> Int {
        guard enabled, inKey, !intervals.isEmpty else { return min(36 + index, 127) }
        let octave = index / intervals.count
        let degree = index % intervals.count
        return min(max(36 + root + octave * 12 + intervals[degree], 0), 127)
    }

    /// Whether the pad bank starting at chromatic index `bank * 16` can
    /// show `padCount` pads without any of them hitting the 127 clamp.
    /// The in-key layout climbs faster than chromatic (a 5-note
    /// pentatonic spans 12 semitones every 5 pads), so bank guards must
    /// ask the mapping, not the chromatic math — otherwise high banks
    /// collapse into rows of duplicate note-127 pads.
    func bankFits(_ bank: Int, padCount: Int) -> Bool {
        padNote(bank * 16 + padCount - 1) < 127
    }

    /// Frozen copy for the sequencer's clock queue.
    struct Snapshot {
        var enabled = false
        var inKey = false
        var root = 0
        var intervals: [Int] = []

        func padNote(_ index: Int) -> Int {
            ScaleStore.mapped(index, enabled: enabled, inKey: inKey,
                              root: root, intervals: intervals)
        }
    }

    func snapshot() -> Snapshot {
        Snapshot(enabled: enabled, inKey: inKey, root: root,
                 intervals: scale.intervals)
    }
}
