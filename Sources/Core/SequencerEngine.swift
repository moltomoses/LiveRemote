import Foundation
import Observation
import CoreMIDI

/// Per-pad (MIDI note) velocities, shared by the Pads tab and the sequencer.
/// Notes without an explicit value fall back to the global pad velocity.
enum PadVelocities {
    static let key = "padNoteVelocities"

    static func load() -> [Int: Int] {
        let dict = UserDefaults.standard.dictionary(forKey: key) as? [String: Int] ?? [:]
        return Dictionary(uniqueKeysWithValues: dict.compactMap { k, v in Int(k).map { ($0, v) } })
    }

    static func set(_ velocity: Int, for note: Int) {
        var dict = UserDefaults.standard.dictionary(forKey: key) as? [String: Int] ?? [:]
        dict[String(note)] = velocity
        UserDefaults.standard.set(dict, forKey: key)
    }

    static func velocity(for note: Int, fallback: Int) -> UInt8 {
        let dict = UserDefaults.standard.dictionary(forKey: key) as? [String: Int] ?? [:]
        return UInt8(max(1, min(dict[String(note)] ?? fallback, 127)))
    }
}

/// Polyphonic 32-lane step sequencer (Launchpad Pro style) spanning two pad
/// banks. Each lane is one drum pad; any combination of lanes can be active
/// on a step. The clock runs on a dedicated queue with absolute deadlines so
/// UI work never drags timing, and the step interval tracks Live's tempo on
/// every tick.
@Observable
final class SequencerEngine {
    /// Lanes 0–31 are drum pads (two banks); lanes 32–47 trigger the
    /// custom chord slots from the Keys tab.
    static let drumLanes = 32
    static let chordLaneBase = 32
    static let lanes = 48
    static let maxSteps = 64

    var pattern: [[Bool]] {
        didSet { save() }
    }
    var stepCount = 32 {
        didSet { UserDefaults.standard.set(stepCount, forKey: "seqStepCount") }
    }
    var isPlaying = false
    var currentStep = -1
    var selectedLane = 0

    // Wired up by the app at launch.
    var midi: MIDIEngine?
    var tempo: () -> Float = { 120 }

    private let queue = DispatchQueue(label: "sequencer", qos: .userInteractive)
    private var playbackPattern: [[Bool]] = []
    private var playbackStepCount = 32
    private var stepIndex = 0
    private var nextDeadline: DispatchTime = .now()
    private var generation = 0   // invalidates queued ticks after stop()

    /// Custom chords for lanes 32–47, snapshotted onto the clock queue with
    /// the pattern. Refresh after edits on the Keys tab.
    private var chordBank: [StoredChord?] = ChordBank.load()
    private var playbackChords: [StoredChord?] = []

    func refreshChords() {
        chordBank = ChordBank.load()
        syncPlayback()
    }

    func chord(forLane lane: Int) -> StoredChord? {
        let slot = lane - Self.chordLaneBase
        guard chordBank.indices.contains(slot) else { return nil }
        return chordBank[slot]
    }

    // MARK: - Per-lane note length (gate)

    /// Gate per lane, in steps: 0 = drum stab (50 ms), 1 = one 16th,
    /// 16 = 4 beats. Defaults: drums stab, chords one step.
    private var laneGates: [Int: Double] = {
        let dict = UserDefaults.standard.dictionary(forKey: "seqLaneGates") as? [String: Double] ?? [:]
        return Dictionary(uniqueKeysWithValues: dict.compactMap { k, v in Int(k).map { ($0, v) } })
    }()
    private var playbackGates: [Int: Double] = [:]

    func gate(forLane lane: Int) -> Double {
        laneGates[lane] ?? (lane >= Self.chordLaneBase ? 1 : 0)
    }

    func setGate(_ steps: Double, forLane lane: Int) {
        laneGates[lane] = steps
        let dict = Dictionary(uniqueKeysWithValues: laneGates.map { (String($0.key), $0.value) })
        UserDefaults.standard.set(dict, forKey: "seqLaneGates")
        syncPlayback()
    }

    /// Playback scheduling lookahead, in seconds. Each step's notes are
    /// stamped this far ahead of their grid time, so RTP-MIDI plays them on
    /// schedule on the Mac even when Wi-Fi delivers the packet late/bursty
    /// (measured up to ~±145 ms of arrival jitter). It's a *constant* offset
    /// on playback — inaudible, since the whole groove shifts uniformly — in
    /// exchange for rock-solid spacing. Tunable via the "seqLookahead" key.
    private var lookahead: Double {
        let v = UserDefaults.standard.double(forKey: "seqLookahead")
        return v == 0 ? 0.25 : v
    }

    // MARK: - Swing

    /// Swing as a percentage of the 16th-note pair: 50 = straight,
    /// 58 = classic MPC-ish shuffle, 66.7 ≈ full triplet feel. Odd 16ths
    /// are delayed by (swing − 50)/50 of a step at playback and in the
    /// clip export. Write through setSwing — the property must never be
    /// reassigned inside its own didSet: under @Observable that recurses
    /// (the macro's computed accessors re-enter observers on
    /// self-assignment; verified stack overflow).
    var swing: Double = {
        let v = UserDefaults.standard.double(forKey: "seqSwing")
        return v == 0 ? 50 : min(max(v, 50), 75)
    }() {
        didSet {
            UserDefaults.standard.set(swing, forKey: "seqSwing")
            syncPlayback()
        }
    }

    /// Clamped entry point for the UI.
    func setSwing(_ value: Double) {
        swing = min(max(value, 50), 75)
    }
    private var playbackSwing: Double = 50

    /// The delay (in steps) a swung off-16th receives.
    private static func swingOffset(_ swing: Double) -> Double {
        (swing - 50) / 50
    }

    /// Note on/off with overlap tracking (queue-confined): when a long gate
    /// overlaps a retrigger of the same pitch, the note-off only fires once
    /// the last overlapping hit expires — legato instead of a chopped tail.
    private var activeNoteCounts: [UInt8: Int] = [:]
    /// Latest scheduled release time per note (host ticks), so an overlapped
    /// note releases once, at the last hit's gate end — and the off is
    /// timestamp-scheduled like the on.
    private var latestOffHost: [UInt8: MIDITimeStamp] = [:]

    /// Registers an overlapping voice; the actual note-on is batch-sent by
    /// the tick so a whole step leaves in one packet. `offHost` is when this
    /// voice's gate ends (host ticks).
    private func trackOn(_ note: UInt8, offHost: MIDITimeStamp) {
        activeNoteCounts[note, default: 0] += 1
        if offHost > (latestOffHost[note] ?? 0) { latestOffHost[note] = offHost }
    }

    private func scheduleOff(_ note: UInt8, after seconds: Double) {
        queue.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self else { return }
            let remaining = (self.activeNoteCounts[note] ?? 1) - 1
            self.activeNoteCounts[note] = remaining > 0 ? remaining : nil
            if remaining <= 0 {
                let host = self.latestOffHost[note] ?? 0
                self.latestOffHost[note] = nil
                self.midi?.noteOff(note, at: host)
            }
        }
    }

    init() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: "seqPattern"),
           let saved = try? JSONDecoder().decode([[Bool]].self, from: data) {
            // Migrate older saves: pad rows to 64 steps and lane count to 32
            var rows = saved.map { row in
                row.count >= Self.maxSteps
                    ? Array(row.prefix(Self.maxSteps))
                    : row + Array(repeating: false, count: Self.maxSteps - row.count)
            }
            let empty = Array(repeating: false, count: Self.maxSteps)
            while rows.count < Self.lanes { rows.append(empty) }
            pattern = Array(rows.prefix(Self.lanes))
        } else {
            pattern = Array(repeating: Array(repeating: false, count: Self.maxSteps),
                            count: Self.lanes)
        }
        let savedCount = defaults.integer(forKey: "seqStepCount")
        if savedCount == 16 || savedCount == 32 || savedCount == 64 { stepCount = savedCount }
    }

    private var baseNote: Int {
        36 + UserDefaults.standard.integer(forKey: "padBank") * 16
    }

    private var velocity: UInt8 {
        let v = UserDefaults.standard.double(forKey: "padVelocity")
        return UInt8(max(1, min(v == 0 ? 100 : v, 127)))
    }

    // MARK: - Undo / redo

    private struct Snapshot {
        let pattern: [[Bool]]
        let stepCount: Int
    }
    private var undoStack: [Snapshot] = []
    private var redoStack: [Snapshot] = []

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    /// Call before any pattern mutation. One snapshot = one undo step, so a
    /// whole paint stroke or fill counts as a single undo.
    func recordUndoSnapshot() {
        undoStack.append(Snapshot(pattern: pattern, stepCount: stepCount))
        if undoStack.count > 100 { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    func undo() {
        guard let snap = undoStack.popLast() else { return }
        redoStack.append(Snapshot(pattern: pattern, stepCount: stepCount))
        pattern = snap.pattern
        stepCount = snap.stepCount
        syncPlayback()
    }

    func redo() {
        guard let snap = redoStack.popLast() else { return }
        undoStack.append(Snapshot(pattern: pattern, stepCount: stepCount))
        pattern = snap.pattern
        stepCount = snap.stepCount
        syncPlayback()
    }

    // MARK: - Editing

    func toggle(lane: Int, step: Int) {
        recordUndoSnapshot()
        pattern[lane][step].toggle()
        syncPlayback()
    }

    /// Used by drag-painting: only mutates (and persists) on a real change.
    /// The caller records one undo snapshot per stroke.
    func setStep(lane: Int, step: Int, on: Bool) {
        guard pattern[lane][step] != on else { return }
        pattern[lane][step] = on
        syncPlayback()
    }

    /// Replaces the lane with a hit every `interval` steps starting at
    /// `offset` — the classic hi-hat fill, or the snare backbeat with
    /// (every: 8, offset: 4). Fills the full 64 steps so extending the
    /// pattern later keeps the groove going.
    func fillLane(_ lane: Int, every interval: Int, offset: Int = 0) {
        fillLane(lane, hits: [offset], cycle: interval)
    }

    /// Repeating-cycle fill: a hit at each of `hits` offsets within every
    /// `cycle` steps — covers grooves like dembow [3,6,11,14]/16 or son
    /// clave [0,3,6,10,12]/16.
    func fillLane(_ lane: Int, hits: [Int], cycle: Int) {
        recordUndoSnapshot()
        pattern[lane] = (0..<Self.maxSteps).map { hits.contains($0 % cycle) }
        syncPlayback()
    }

    /// Random fill at the given hit density — a fresh roll every call.
    func fillLaneRandom(_ lane: Int, density: Double) {
        recordUndoSnapshot()
        pattern[lane] = (0..<Self.maxSteps).map { _ in Double.random(in: 0..<1) < density }
        syncPlayback()
    }

    /// Euclidean fill: `hits` onsets spread as evenly as possible over a
    /// `cycle`-step loop (E(3,8) = tresillo, E(5,16) covers a bossa feel).
    /// Bresenham formulation — an onset wherever the accumulator wraps —
    /// which yields the same necklaces as Bjorklund's algorithm.
    func fillLaneEuclidean(_ lane: Int, hits: Int, cycle: Int) {
        let k = min(max(hits, 0), cycle)
        guard k > 0, cycle > 0 else { clearLane(lane); return }
        let offsets = (0..<cycle).filter { ($0 * k) % cycle < k }
        fillLane(lane, hits: offsets, cycle: cycle)
    }

    /// Mutates the lane in place: each of the 64 steps flips with
    /// probability `strength` — small values nudge the groove sideways,
    /// large ones churn it. A fresh roll every call; one undo step each.
    func mutateLane(_ lane: Int, strength: Double) {
        recordUndoSnapshot()
        pattern[lane] = pattern[lane].map {
            Double.random(in: 0..<1) < strength ? !$0 : $0
        }
        syncPlayback()
    }

    func clearLane(_ lane: Int) {
        recordUndoSnapshot()
        pattern[lane] = Array(repeating: false, count: Self.maxSteps)
        syncPlayback()
    }

    func clearAll() {
        recordUndoSnapshot()
        pattern = Array(repeating: Array(repeating: false, count: Self.maxSteps),
                        count: Self.lanes)
        syncPlayback()
    }

    func laneHasSteps(_ lane: Int) -> Bool {
        pattern[lane].prefix(stepCount).contains(true)
    }

    var hasAnySteps: Bool {
        (0..<Self.lanes).contains { laneHasSteps($0) }
    }

    /// Pattern length in Live beats (16 steps = 1 bar = 4 beats).
    var lengthBeats: Float { Float(stepCount) / 4 }

    /// The active steps as Live clip notes — (pitch, start, duration,
    /// velocity) in beats, for printing the pattern into a session clip.
    func exportNotes() -> [(pitch: Int, start: Float, duration: Float, velocity: Int)] {
        var notes: [(pitch: Int, start: Float, duration: Float, velocity: Int)] = []
        // Mirror playback's swing into the printed clip: odd 16ths late by
        // the swung fraction of a step (0.25 beats), and shortened by the
        // same amount — matching tick() — so consecutive gate-1 notes abut
        // instead of overlapping and the last swung note stays inside the
        // clip's loop length.
        let swingBeats = Float(Self.swingOffset(swing) * 0.25)
        func start(_ step: Int) -> Float {
            Float(step) * 0.25 + (step % 2 == 1 ? swingBeats : 0)
        }
        func swung(_ step: Int, _ nominal: Float) -> Float {
            step % 2 == 1 ? max(0.0125, nominal - swingBeats) : nominal
        }
        for lane in 0..<Self.lanes {
            let g = gate(forLane: lane)
            let duration = g <= 0 ? Float(0.25) : Float(0.25 * g)   // beats
            if lane < Self.chordLaneBase {
                let pitch = min(baseNote + lane, 127)
                let vel = Int(PadVelocities.velocity(for: pitch, fallback: Int(velocity)))
                for step in 0..<stepCount where pattern[lane][step] {
                    notes.append((pitch: pitch,
                                  start: start(step),
                                  duration: swung(step, duration),
                                  velocity: vel))
                }
            } else if let chord = chord(forLane: lane) {
                let vel = Int(velocity)
                for step in 0..<stepCount where pattern[lane][step] {
                    for pitch in chord.notes where pitch <= 127 {
                        notes.append((pitch: pitch,
                                      start: start(step),
                                      duration: swung(step, duration),
                                      velocity: vel))
                    }
                }
            }
        }
        return notes
    }

    /// Doubles the pattern length, copying the existing steps into the new
    /// half (16→32, 32→64) — the Move/Launchpad "duplicate" workflow.
    func duplicatePattern() {
        guard stepCount < Self.maxSteps else { return }
        recordUndoSnapshot()
        let half = stepCount
        var copy = pattern
        for lane in 0..<Self.lanes {
            for step in 0..<half {
                copy[lane][half + step] = copy[lane][step]
            }
        }
        pattern = copy
        stepCount = half * 2
        syncPlayback()
    }

    // MARK: - Transport

    func togglePlayback() {
        isPlaying ? stop() : start()
    }

    func start() {
        guard !isPlaying else { return }
        isPlaying = true
        stepIndex = 0
        generation += 1
        let gen = generation
        syncPlayback()
        nextDeadline = .now()
        queue.async { [weak self] in self?.tick(gen) }
    }

    func stop() {
        isPlaying = false
        generation += 1
        currentStep = -1
    }

    private func syncPlayback() {
        let snapshot = pattern
        let count = stepCount
        let chords = chordBank
        let gates = laneGates
        let sw = swing
        queue.async { [weak self] in
            self?.playbackPattern = snapshot
            self?.playbackStepCount = count
            self?.playbackChords = chords
            self?.playbackGates = gates
            self?.playbackSwing = sw
        }
    }

    private func tick(_ gen: Int) {
        guard gen == generation else { return }
        let step = stepIndex
        let base = baseNote
        let vel = velocity
        // 16th note at current tempo; re-read every tick so tempo changes apply live
        let interval = 15.0 / Double(max(tempo(), 20))

        // Schedule the step to play `lookahead` after its absolute grid time
        // (the deadline, not "now", so queue wobble never leaks into timing).
        // RTP-MIDI honours the timestamp on the Mac, absorbing arrival jitter.
        let look = lookahead
        let lookNanos = UInt64(look * 1_000_000_000)
        // Swing delays the odd 16ths; the stamp moves, the deadline chain
        // doesn't — the grid stays straight underneath.
        let swingDelay = step % 2 == 1
            ? interval * Self.swingOffset(playbackSwing) : 0
        let baseNanos = nextDeadline.uptimeNanoseconds + lookNanos
            + UInt64(max(swingDelay, 0) * 1_000_000_000)
        let stepHost = midi?.hostTime(uptimeNanos: baseNanos) ?? 0

        // Collect every voice the step fires, then send all note-ons in one
        // packet so simultaneous hits leave together (no inter-note skew).
        var fired: [(note: UInt8, velocity: UInt8)] = []
        for lane in 0..<Self.lanes where playbackPattern.indices.contains(lane) && playbackPattern[lane][step] {
            let g = playbackGates[lane] ?? (lane >= Self.chordLaneBase ? 1 : 0)
            // Gate in steps; just shy of the nominal length so back-to-back
            // steps re-articulate. 0 = fixed 50 ms drum stab. A swung step
            // gives its swing delay back, or its off (stamped from the
            // swung onset) would land after the next unswung step's on and
            // chop it.
            let duration = g <= 0 ? 0.05
                : max(0.05, interval * g * 0.95 - swingDelay)
            let offHost = midi?.hostTime(uptimeNanos: baseNanos + UInt64(duration * 1_000_000_000)) ?? 0
            if lane < Self.chordLaneBase {
                let note = UInt8(min(base + lane, 127))
                let v = PadVelocities.velocity(for: Int(note), fallback: Int(vel))
                trackOn(note, offHost: offHost)
                fired.append((note, v))
                scheduleOff(note, after: duration)
            } else if let chord = playbackChords.indices.contains(lane - Self.chordLaneBase)
                        ? playbackChords[lane - Self.chordLaneBase] : nil {
                for n in chord.notes.map({ UInt8(min($0, 127)) }) {
                    trackOn(n, offHost: offHost)
                    fired.append((n, vel))
                    scheduleOff(n, after: duration)
                }
            }
        }
        midi?.noteOnBatch(fired, at: stepHost)

        // Delay the playhead highlight by the same lookahead (plus the
        // step's swing delay) so it lines up with what's actually heard.
        DispatchQueue.main.asyncAfter(deadline: .now() + look + max(swingDelay, 0)) { [weak self] in
            guard let self, self.isPlaying else { return }
            self.currentStep = step
        }

        stepIndex = (step + 1) % playbackStepCount
        nextDeadline = nextDeadline + interval
        queue.asyncAfter(deadline: nextDeadline) { [weak self] in self?.tick(gen) }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(pattern) {
            UserDefaults.standard.set(data, forKey: "seqPattern")
        }
    }
}
