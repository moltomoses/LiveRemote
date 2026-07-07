import Foundation
import Observation
import CoreMIDI

/// Live-input arpeggiator / note repeat. Surfaces route held notes here
/// instead of straight to MIDI; the engine retriggers them on a tempo-locked
/// grid. Two styles: `.cycle` steps through the held notes one at a time
/// (Keys tab and chord pads — a classic arp), `.repeatAll` retriggers every
/// held note each step (Pads tab — MPC note repeat, so drum rolls keep flams
/// intact when several pads are down).
///
/// The clock is the sequencer's proven scheme: a dedicated queue with
/// absolute deadlines (UI work never drags timing) and timestamp-scheduled
/// sends that RTP-MIDI honours on the Mac. Unlike the sequencer's fixed
/// 250 ms lookahead, the margin adapts to the step rate (see
/// `lookahead(interval:)`) — an arp is played live, so margin is felt as
/// touch latency on the roll's onset, but too little margin lets Wi-Fi
/// jitter smear steps into each other.
@Observable
final class ArpEngine {
    // Wired up by the app at launch.
    var midi: MIDIEngine?
    var tempo: () -> Float = { 120 }

    enum Style { case cycle, repeatAll }

    enum Mode: Int, CaseIterable {
        case up, down, upDown, asPlayed, random
        var label: String {
            switch self {
            case .up: "Up"
            case .down: "Down"
            case .upDown: "Up-Down"
            case .asPlayed: "Played"
            case .random: "Random"
            }
        }
    }

    /// Step lengths in Live beats (1 beat = a quarter note).
    static let rates: [(label: String, beats: Double)] = [
        ("1/4", 1.0), ("1/8", 0.5), ("1/8T", 1.0 / 3),
        ("1/16", 0.25), ("1/16T", 1.0 / 6), ("1/32", 0.125),
    ]

    /// Master switches, one per surface — flipping one off mid-hold must
    /// silence the arp (the surface's touch-up will no longer be routed
    /// here, so a lingering held set would repeat until a panic).
    var keysArpOn: Bool = UserDefaults.standard.bool(forKey: "keysArpOn") {
        didSet {
            UserDefaults.standard.set(keysArpOn, forKey: "keysArpOn")
            if !keysArpOn { releaseAll() }
        }
    }
    var padRepeatOn: Bool = UserDefaults.standard.bool(forKey: "padRepeatOn") {
        didSet {
            UserDefaults.standard.set(padRepeatOn, forKey: "padRepeatOn")
            if !padRepeatOn { releaseAll() }
        }
    }

    var mode: Mode = Mode(rawValue: UserDefaults.standard.integer(forKey: "arpMode")) ?? .up {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: "arpMode"); syncSettings() }
    }
    /// Shared by both styles — the Pads repeat rate and Keys arp rate are
    /// one setting, like a hardware controller's single time-division row.
    var rateIndex: Int = {
        let v = UserDefaults.standard.object(forKey: "arpRate") as? Int
        return ArpEngine.rates.indices.contains(v ?? -1) ? v! : 3   // default 1/16
    }() {
        didSet { UserDefaults.standard.set(rateIndex, forKey: "arpRate"); syncSettings() }
    }
    /// Octave span for `.cycle` (1 = held notes as-is).
    var octaves: Int = max(1, min(UserDefaults.standard.object(forKey: "arpOctaves") as? Int ?? 1, 3)) {
        didSet { UserDefaults.standard.set(octaves, forKey: "arpOctaves"); syncSettings() }
    }

    /// True while the clock is running — drives the LED on the toggle.
    var isRunning = false

    // MARK: - Input (main thread)

    private struct Held: Equatable {
        let note: UInt8
        let velocity: UInt8
    }
    /// In press order — `.asPlayed` is the order you put fingers down.
    private var held: [Held] = []
    private var style: Style = .cycle

    /// Routes a touch-down. The first held note starts the clock; the first
    /// step sounds one lookahead later, which reads as the attack of the
    /// roll rather than latency.
    func noteOn(_ note: UInt8, velocity: UInt8, style: Style) {
        if self.style != style {
            // Tab switched with something latched (shouldn't survive the
            // pager's touch-up, but never mix styles in one run)
            releaseAll()
            self.style = style
            syncSettings()
        }
        held.removeAll { $0.note == note }
        held.append(Held(note: note, velocity: velocity))
        syncHeld()
        if !isRunning { startClock() }
    }

    func noteOff(_ note: UInt8) {
        held.removeAll { $0.note == note }
        syncHeld()
        if held.isEmpty { stopClock() }
    }

    /// Clears all input and halts the clock. Notes already sounding release
    /// themselves through their scheduled gate-offs.
    func releaseAll() {
        held.removeAll()
        syncHeld()
        stopClock()
    }

    // MARK: - Clock (dedicated queue, absolute deadlines)

    private let queue = DispatchQueue(label: "arp", qos: .userInteractive)
    private var playbackHeld: [Held] = []
    /// Queue-confined copies of the knob settings — the tick must never
    /// read main-thread-written properties directly (same discipline as the
    /// sequencer's syncPlayback snapshots).
    private var playbackStyle: Style = .cycle
    private var playbackMode: Mode = .up
    private var playbackOctaves = 1
    private var playbackRate = 3
    private var stepPos = 0
    private var nextDeadline: DispatchTime = .now()
    /// Invalidates queued ticks after stop. Queue-confined: bumping it on
    /// main (as the sequencer does) leaves a window where a stale tick can
    /// pass the guard and double-chain — rare for the sequencer's manual
    /// transport, but the arp restarts on every phrase and legato glide.
    private var generation = 0

    /// Scheduling margin for one step. Stamps must beat Wi-Fi delivery
    /// jitter (measured up to ~±145 ms on this rig — the reason the
    /// sequencer sits at 250 ms), but an arp is played live, so margin is
    /// felt as latency on the roll's onset. The original fixed 80 ms left
    /// up to ~65 ms of lateness un-absorbed — over half a 1/16 step, an
    /// audible stutter. Now one full step, clamped: the most margin that
    /// keeps a late packet from smearing into the following step, with a
    /// 100 ms floor for very fast rates and a 250 ms (sequencer-grade)
    /// ceiling where slow rates mask the onset delay anyway. Tunable via
    /// the "arpLookahead" default.
    private func lookahead(interval: Double) -> Double {
        let v = UserDefaults.standard.double(forKey: "arpLookahead")
        if v > 0 { return v }
        return min(0.25, max(0.10, interval))
    }

    private func syncHeld() {
        let snapshot = held
        queue.async { [weak self] in self?.playbackHeld = snapshot }
    }

    private func syncSettings() {
        let s = style, m = mode, o = octaves, r = rateIndex
        queue.async { [weak self] in
            guard let self else { return }
            self.playbackStyle = s
            self.playbackMode = m
            self.playbackOctaves = o
            self.playbackRate = r
        }
    }

    private func startClock() {
        isRunning = true
        syncSettings()
        queue.async { [weak self] in
            guard let self else { return }
            self.generation += 1
            self.stepPos = 0
            self.nextDeadline = .now()
            self.tick(self.generation)
        }
    }

    private func stopClock() {
        isRunning = false
        queue.async { [weak self] in self?.generation += 1 }
    }

    /// Note on/off with overlap tracking (queue-confined) — same legato
    /// scheme as the sequencer: a retrigger of a still-sounding pitch only
    /// releases once the last overlapping hit's gate ends.
    private var activeNoteCounts: [UInt8: Int] = [:]
    private var latestOffHost: [UInt8: MIDITimeStamp] = [:]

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

    /// The `.cycle` sequence for the current held set: sorted (or as-played)
    /// notes expanded across the octave span. Rebuilt every tick — the held
    /// set is tiny, and it means adding/removing fingers reshapes the run
    /// immediately.
    private func cycleSequence() -> [Held] {
        let base: [Held]
        switch playbackMode {
        case .asPlayed, .random:
            base = playbackHeld
        case .up, .upDown:
            base = playbackHeld.sorted { $0.note < $1.note }
        case .down:
            base = playbackHeld.sorted { $0.note > $1.note }
        }
        var seq: [Held] = []
        for oct in 0..<max(1, playbackOctaves) {
            for h in base {
                let n = Int(h.note) + oct * 12
                if n <= 127 { seq.append(Held(note: UInt8(n), velocity: h.velocity)) }
            }
        }
        if playbackMode == .upDown, seq.count > 2 {
            // Classic exclusive up-down: endpoints aren't doubled
            seq += seq.dropFirst().dropLast().reversed()
        }
        return seq
    }

    private func tick(_ gen: Int) {
        guard gen == generation else { return }
        guard !playbackHeld.isEmpty else { return }

        // Re-read every tick so tempo and rate changes apply live
        let rate = Self.rates.indices.contains(playbackRate) ? playbackRate : 3
        let interval = Self.rates[rate].beats * 60.0 / Double(max(tempo(), 20))
        let look = lookahead(interval: interval)
        let baseNanos = nextDeadline.uptimeNanoseconds + UInt64(look * 1_000_000_000)
        let stepHost = midi?.hostTime(uptimeNanos: baseNanos) ?? 0
        // Just shy of the step so back-to-back hits re-articulate; floor of
        // 50 ms gives gated/choked samples something to play at fast rates.
        let duration = max(0.05, interval * 0.6)
        let offHost = midi?.hostTime(uptimeNanos: baseNanos + UInt64(duration * 1_000_000_000)) ?? 0

        var fired: [(note: UInt8, velocity: UInt8)] = []
        switch playbackStyle {
        case .repeatAll:
            fired = playbackHeld.map { ($0.note, $0.velocity) }
        case .cycle:
            let seq = cycleSequence()
            if !seq.isEmpty {
                let pick = playbackMode == .random ? seq.randomElement()! : seq[stepPos % seq.count]
                fired = [(pick.note, pick.velocity)]
            }
        }
        for f in fired {
            trackOn(f.note, offHost: offHost)
            scheduleOff(f.note, after: duration)
        }
        midi?.noteOnBatch(fired, at: stepHost)

        stepPos += 1
        nextDeadline = nextDeadline + interval
        queue.asyncAfter(deadline: nextDeadline) { [weak self] in self?.tick(gen) }
    }
}
