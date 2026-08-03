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

/// One step of one lane. `on` is the only required field; everything else
/// is an optional per-step override (a parameter lock) falling back to the
/// lane/pad default. Codable with omitted nils, so old saves migrate and
/// future fields decode as absent. `ratchet` and `condition` are reserved —
/// stored and preserved now, played in a later round — so adding them
/// won't need another save-format migration.
struct SeqStep: Codable, Equatable {
    var on = false
    /// 1…127; nil = the pad/global default.
    var velocity: Int?
    /// 0..<1 chance the step fires; nil = always.
    var probability: Double?
    /// Off-grid shift in steps, −0.5…+0.5 (negative = early); nil = on-grid.
    var nudge: Double?
    /// Gate override in steps (0 = 50 ms stab); nil = the lane gate.
    var gate: Double?
    /// Sub-hits per step (2–4); nil = a single hit.
    var ratchet: Int?
    /// Trig condition (Elektron-style): 1 FILL, 2 not-FILL, 3 loop 1:2,
    /// 4 loop 2:2, 5 loop 1:4, 6 first loop only, 7 after first loop.
    /// nil = always.
    var condition: Int?

    /// Any per-step override present (drives the cell's lock tick).
    var hasLocks: Bool {
        velocity != nil || probability != nil || nudge != nil || gate != nil
            || ratchet != nil || condition != nil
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

    var pattern: [[SeqStep]] {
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
    private var playbackPattern: [[SeqStep]] = []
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
        // Same key, richer format: try [[SeqStep]] first, then migrate a
        // legacy [[Bool]] save (a bool can't decode as a SeqStep object,
        // so the fallback is unambiguous). Either way, pad rows to 64
        // steps and lane count up to 48.
        var rows: [[SeqStep]]?
        if let data = defaults.data(forKey: "seqPattern") {
            if let saved = try? JSONDecoder().decode([[SeqStep]].self, from: data) {
                rows = saved
            } else if let saved = try? JSONDecoder().decode([[Bool]].self, from: data) {
                rows = saved.map { $0.map { SeqStep(on: $0) } }
            }
        }
        if var rows {
            // Sanitize decoded lock values to their documented ranges: a
            // corrupted (but valid-JSON) save must not persist a nudge
            // that overflows the UInt64 stamp math or a 33-hour gate.
            func sane(_ s: SeqStep) -> SeqStep {
                var s = s
                s.velocity = s.velocity.map { max(1, min($0, 127)) }
                s.probability = s.probability.map { max(0.05, min($0, 1)) }
                s.nudge = s.nudge.map { max(-0.5, min($0, 0.5)) }
                s.gate = s.gate.map { max(0, min($0, 16)) }
                s.ratchet = s.ratchet.flatMap { $0 < 2 ? nil : min($0, 4) }
                s.condition = s.condition.flatMap { (1...7).contains($0) ? $0 : nil }
                return s
            }
            rows = rows.map { row in
                let row = row.map(sane)
                return row.count >= Self.maxSteps
                    ? Array(row.prefix(Self.maxSteps))
                    : row + Array(repeating: SeqStep(), count: Self.maxSteps - row.count)
            }
            let empty = Array(repeating: SeqStep(), count: Self.maxSteps)
            while rows.count < Self.lanes { rows.append(empty) }
            pattern = Array(rows.prefix(Self.lanes))
        } else {
            pattern = Array(repeating: Array(repeating: SeqStep(), count: Self.maxSteps),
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
        let pattern: [[SeqStep]]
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
        pattern[lane][step].on.toggle()
        syncPlayback()
    }

    /// Used by drag-painting: only mutates (and persists) on a real change.
    /// The caller records one undo snapshot per stroke. Painting a step
    /// off keeps its locks — repainting it on restores the old feel.
    func setStep(lane: Int, step: Int, on: Bool) {
        guard pattern[lane][step].on != on else { return }
        pattern[lane][step].on = on
        syncPlayback()
    }

    /// Reads one step's full record (the step editor's model).
    func stepValue(lane: Int, step: Int) -> SeqStep {
        pattern[lane][step]
    }

    /// Mutates one step in place. `recordUndo` is the editor's choice —
    /// a popover session records ONE snapshot on its first change, then
    /// streams slider updates without flooding the undo stack. No-op
    /// changes return early: no snapshot, no save, no redo-stack loss.
    func editStep(lane: Int, step: Int, recordUndo: Bool = false,
                  _ change: (inout SeqStep) -> Void) {
        var updated = pattern[lane][step]
        change(&updated)
        guard updated != pattern[lane][step] else { return }
        if recordUndo { recordUndoSnapshot() }
        pattern[lane][step] = updated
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
        // Fills stamp a fresh groove: locks reset with the steps.
        pattern[lane] = (0..<Self.maxSteps).map { SeqStep(on: hits.contains($0 % cycle)) }
        syncPlayback()
    }

    /// Random fill at the given hit density — a fresh roll every call.
    func fillLaneRandom(_ lane: Int, density: Double) {
        recordUndoSnapshot()
        pattern[lane] = (0..<Self.maxSteps).map { _ in
            SeqStep(on: Double.random(in: 0..<1) < density)
        }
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
        // Mutation flips whether steps fire; their locks stay put.
        pattern[lane] = pattern[lane].map { step in
            var step = step
            if Double.random(in: 0..<1) < strength { step.on.toggle() }
            return step
        }
        syncPlayback()
    }

    func clearLane(_ lane: Int) {
        recordUndoSnapshot()
        pattern[lane] = Array(repeating: SeqStep(), count: Self.maxSteps)
        syncPlayback()
    }

    func clearAll() {
        recordUndoSnapshot()
        pattern = Array(repeating: Array(repeating: SeqStep(), count: Self.maxSteps),
                        count: Self.lanes)
        syncPlayback()
    }

    func laneHasSteps(_ lane: Int) -> Bool {
        pattern[lane].prefix(stepCount).contains { $0.on }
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
        // Mirror playback into the printed clip: swing delays odd 16ths,
        // per-step nudge shifts its step, and shifted-late notes shorten
        // by the same amount — matching tick() — so consecutive gate-1
        // notes abut instead of overlapping and nothing spills past the
        // clip's loop length. Probability is deliberately NOT rolled:
        // export is deterministic — every authored step prints.
        let swingBeats = Float(Self.swingOffset(swing) * 0.25)
        func placed(_ step: Int, _ s: SeqStep, nominal: Float)
            -> (start: Float, duration: Float) {
            // Duration matches tick(): shorten by the swing shift plus
            // only a LATE nudge — an early nudge moves the onset, not the
            // length. Step 0's early nudge clamps to the loop start (the
            // clip can't wrap it before beat 1).
            let swingShift = step % 2 == 1 ? swingBeats : 0
            let nudgeBeats = Float(s.nudge ?? 0) * 0.25
            let start = max(0, Float(step) * 0.25 + swingShift + nudgeBeats)
            let duration = max(0.0125, nominal - swingShift - max(nudgeBeats, 0))
            return (start, duration)
        }
        for lane in 0..<Self.lanes {
            let laneGate = gate(forLane: lane)
            // Ratchets print as their sub-hits; conditions, like chance,
            // print deterministically (every authored step, one pass).
            func emit(_ step: Int, _ s: SeqStep, pitches: [Int], velocity v: Int) {
                let g = s.gate ?? laneGate
                let nominal = g <= 0 ? Float(0.25) : Float(0.25 * g)
                let p = placed(step, s, nominal: nominal)
                let ratchets = max(1, min(s.ratchet ?? 1, 4))
                // Mirror playback's window: sub-hits squeeze toward a
                // sooner next same-lane onset instead of spilling onto it.
                var windowB = Float(0.25)
                let nextIdx = (step + 1) % stepCount
                let nextS = pattern[lane][nextIdx]
                if nextS.on, ratchets > 1 {
                    let thisShift = (step % 2 == 1 ? swingBeats : 0)
                        + Float(s.nudge ?? 0) * 0.25
                    let nextShift = (nextIdx % 2 == 1 ? swingBeats : 0)
                        + Float(nextS.nudge ?? 0) * 0.25
                    windowB = max(0.02, min(0.25, 0.25 + nextShift - thisShift))
                }
                let slot = windowB / Float(ratchets)
                let subDuration = ratchets == 1 ? p.duration : min(p.duration, slot * 0.9)
                for k in 0..<ratchets {
                    let start = p.start + Float(k) * slot
                    for pitch in pitches where pitch <= 127 {
                        notes.append((pitch: pitch,
                                      start: start,
                                      duration: subDuration,
                                      velocity: v))
                    }
                }
            }
            if lane < Self.chordLaneBase {
                let pitch = min(baseNote + lane, 127)
                let padVel = Int(PadVelocities.velocity(for: pitch, fallback: Int(velocity)))
                for step in 0..<stepCount where pattern[lane][step].on {
                    let s = pattern[lane][step]
                    emit(step, s, pitches: [pitch],
                         velocity: s.velocity.map { max(1, min($0, 127)) } ?? padVel)
                }
            } else if let chord = chord(forLane: lane) {
                for step in 0..<stepCount where pattern[lane][step].on {
                    let s = pattern[lane][step]
                    emit(step, s, pitches: chord.notes,
                         velocity: s.velocity.map { max(1, min($0, 127)) } ?? Int(velocity))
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
        queue.async { [weak self] in
            self?.loopCount = 0
            self?.tick(gen)
        }
    }

    // MARK: - Trig conditions

    /// Loop passes since start (queue-confined); drives loop conditions.
    private var loopCount = 0
    /// Momentary FILL state, queue-synced like the playback snapshots.
    /// A held FILL takes effect one lookahead (~250 ms) later — the same
    /// constant shift the whole groove already rides.
    private var playbackFill = false

    func setFill(_ heldDown: Bool) {
        queue.async { [weak self] in self?.playbackFill = heldDown }
    }

    /// Pure trig-condition gate, evaluated at stamp time per fired step.
    private static func conditionPasses(_ condition: Int?, loop: Int, fill: Bool) -> Bool {
        switch condition {
        case 1: return fill            // FILL held
        case 2: return !fill           // unless FILL held
        case 3: return loop % 2 == 0   // 1:2 — odd-numbered passes
        case 4: return loop % 2 == 1   // 2:2 — even-numbered passes
        case 5: return loop % 4 == 0   // 1:4
        case 6: return loop == 0       // first pass only
        case 7: return loop > 0        // every pass after the first
        default: return true
        }
    }

    func stop() {
        isPlaying = false
        generation += 1
        currentStep = -1
        // A latched FILL (cancelled touch, view rotated away mid-hold)
        // must not survive the transport — stop is the reset everyone
        // reaches for.
        setFill(false)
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

        // Collect every voice the step fires, grouped by effective stamp:
        // un-nudged voices share the step stamp and leave in one packet
        // (no inter-note skew); a nudged step gets its own stamp+packet.
        var batches: [UInt64: [(note: UInt8, velocity: UInt8)]] = [:]
        for lane in 0..<Self.lanes where playbackPattern.indices.contains(lane) {
            let s = playbackPattern[lane][step]
            guard s.on else { continue }
            // Trig condition, then the probability roll — both resolve at
            // stamp time, one lookahead before they're heard, same as
            // hardware sequencers.
            guard Self.conditionPasses(s.condition, loop: loopCount, fill: playbackFill) else { continue }
            if let p = s.probability, Double.random(in: 0..<1) >= p { continue }
            // Nudge: signed fraction of a step. Late is unconditionally
            // safe; early spends lookahead margin, so clamp to 80% of it.
            let nudgeSeconds = max((s.nudge ?? 0) * interval, -look * 0.8)
            let voiceNanos = nudgeSeconds >= 0
                ? baseNanos + UInt64(nudgeSeconds * 1_000_000_000)
                : baseNanos - UInt64(-nudgeSeconds * 1_000_000_000)
            let g = s.gate ?? playbackGates[lane] ?? (lane >= Self.chordLaneBase ? 1 : 0)
            // Gate in steps; just shy of the nominal length so back-to-back
            // steps re-articulate. 0 = fixed 50 ms drum stab. Swung or
            // late-nudged steps give the shift back, or their off (stamped
            // from the shifted onset) would land after the next step's on
            // and chop it.
            var duration = g <= 0 ? 0.05
                : max(0.05, interval * g * 0.95 - swingDelay - max(nudgeSeconds, 0))
            // Short gates' offs dispatch before the next tick can claim the
            // note, so their off STAMP must also land before the next
            // same-lane onset — including one pulled early by a negative
            // nudge, or pushed late by swing — or the receiver chops it.
            // Long gates (dispatch after the next tick) keep their refcount
            // legato behavior untouched.
            // The window to the next same-lane onset also bounds the
            // ratchet spread below — sub-hits re-anchor later into the
            // step, so spacing them by the nominal interval would push
            // their trailing off past a sooner next onset (swing on this
            // step, or an early nudge on the next) and chop it.
            var window = interval
            let next = playbackPattern[lane][(step + 1) % playbackStepCount]
            if next.on {
                let swingSeconds = interval * Self.swingOffset(playbackSwing)
                let nextSwing = step % 2 == 0 ? swingSeconds : 0
                let nextShift = nextSwing + max((next.nudge ?? 0) * interval, -look * 0.8)
                let gap = interval + nextShift - swingDelay - nudgeSeconds
                window = max(0.02, min(interval, gap))
                if duration + nudgeSeconds < interval {
                    duration = min(duration, max(0.02, gap * 0.95))
                }
            }
            // Ratchets: N evenly spaced sub-hits inside the step, each a
            // real note-on at its own stamp. The refcount machinery merges
            // their releases into one trailing off — N retrigs then
            // silence, the classic figure. Sub-hits shorten to their slot.
            let ratchets = max(1, min(s.ratchet ?? 1, 4))
            let slot = window / Double(ratchets)
            let subDuration = ratchets == 1 ? duration : min(duration, slot * 0.9)
            var voices: [(note: UInt8, velocity: UInt8)] = []
            if lane < Self.chordLaneBase {
                let note = UInt8(min(base + lane, 127))
                let v = s.velocity.map { UInt8(max(1, min($0, 127))) }
                    ?? PadVelocities.velocity(for: Int(note), fallback: Int(vel))
                voices.append((note, v))
            } else if let chord = playbackChords.indices.contains(lane - Self.chordLaneBase)
                        ? playbackChords[lane - Self.chordLaneBase] : nil {
                let v = s.velocity.map { UInt8(max(1, min($0, 127))) } ?? vel
                voices = chord.notes.map { (UInt8(min($0, 127)), v) }
            }
            for k in 0..<ratchets {
                let hitNanos = voiceNanos + UInt64(Double(k) * slot * 1_000_000_000)
                let offHost = midi?.hostTime(uptimeNanos: hitNanos + UInt64(subDuration * 1_000_000_000)) ?? 0
                let offDelay = max(0.001, Double(k) * slot + subDuration + nudgeSeconds)
                for voice in voices {
                    trackOn(voice.note, offHost: offHost)
                    batches[hitNanos, default: []].append(voice)
                    scheduleOff(voice.note, after: offDelay)
                }
            }
        }
        for (nanos, fired) in batches.sorted(by: { $0.key < $1.key }) {
            midi?.noteOnBatch(fired, at: midi?.hostTime(uptimeNanos: nanos) ?? 0)
        }

        // Delay the playhead highlight by the same lookahead (plus the
        // step's swing delay) so it lines up with what's actually heard.
        DispatchQueue.main.asyncAfter(deadline: .now() + look + max(swingDelay, 0)) { [weak self] in
            guard let self, self.isPlaying else { return }
            self.currentStep = step
        }

        stepIndex = (step + 1) % playbackStepCount
        if stepIndex == 0 { loopCount += 1 }
        nextDeadline = nextDeadline + interval
        queue.asyncAfter(deadline: nextDeadline) { [weak self] in self?.tick(gen) }
    }

    /// Coalesced: pattern edits arrive at gesture rate (paint strokes,
    /// editor sliders) and a full 48×64 encode per sample would saturate
    /// the main thread — measured at multiple ms per pass. One deferred
    /// write covers a burst; the half-second loss window on a hard kill
    /// is the price.
    private var savePending = false

    private func save() {
        guard !savePending else { return }
        savePending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self else { return }
            self.savePending = false
            if let data = try? JSONEncoder().encode(self.pattern) {
                UserDefaults.standard.set(data, forKey: "seqPattern")
            }
        }
    }
}
