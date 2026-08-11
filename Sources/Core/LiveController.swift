import Foundation
import Observation
import SwiftUI

struct TrackState: Identifiable {
    let id: Int
    var name: String = ""
    var volume: Float = 0.85
    var pan: Float = 0
    var mute = false
    var solo = false
    var arm = false
    var color: Color = .gray
    var playingSlotIndex: Int = -1
}

struct SceneState: Identifiable {
    let id: Int
    var name: String = ""
    /// Live's scene color; nil until Live reports one (0 = unassigned —
    /// no palette color is pure black, so 0 reads as "no color").
    var color: Color?
}

struct ClipState {
    var hasClip = false
    var name = ""
    var color: Color = .gray
    /// Launch is queued (Launchpad flashes these until the quantization
    /// boundary); fed by the clip_slot is_triggered listener.
    var isTriggered = false
    /// Clip is recording right now (armed track, red pulse).
    var isRecording = false
    /// MIDI clip (note quantise applies); audio clips hide the option.
    var isMidi = false
}

@Observable
@MainActor
final class LiveController {
    private let osc = OSCClient()
    private var heartbeatTimer: Timer?
    private var lastReplyDate = Date.distantPast
    /// Set when a dropout is detected; the first reply after it triggers a
    /// full resync, because an AbletonOSC restart forgets every start_listen.
    private var needsResync = false
    /// Forces refreshTracks on the next num_tracks reply even when the count
    /// is unchanged — per-track listeners also die with an AbletonOSC restart,
    /// and a same-size set would otherwise never re-subscribe them.
    private var resubscribeTracks = false
    /// Heartbeat ticks with no reply; every third one rebuilds the sockets
    /// (re-resolving the hostname — the Mac's address can change).
    private var silentTicks = 0
    /// Healthy heartbeat ticks since the last resync; drives the periodic
    /// re-subscribe that bounds listener staleness.
    private var ticksSinceResync = 0

    var host: String {
        didSet { UserDefaults.standard.set(host, forKey: "liveHost") }
    }
    var isConnected = false
    /// Network-level state of the OSC socket, for Setup diagnostics:
    /// distinguishes "can't reach the Mac" from "Mac reachable, OSC silent".
    var socketState: OSCClient.SocketState = .waiting
    /// Last time anything arrived from AbletonOSC (nil = never this launch).
    var lastHeard: Date?
    var isPlaying = false
    var tempo: Float = 120
    var metronome = false
    var recordMode = false
    var loop = false
    var countInDuration = 0          // 0=None, 1=1 Bar, 2=2 Bars, 3=4 Bars
    var recordQuantization = 0       // Live's RecordingQuantization enum, 0...8
    var sessionRecord = false
    var punchIn = false
    var punchOut = false
    var arrangementOverdub = false
    /// Ableton Link on the Mac (the key-command grid's LINK toggle).
    var linkEnabled = false
    /// Playhead position in quarter-note beats, updated by the beat listener
    /// (one message per beat) rather than a continuous time listener.
    var currentBeat = 0
    var sigNumerator = 4
    var sigDenominator = 4
    /// Arrangement loop region and song extent, in beats. The retired
    /// arrangement ribbon drew these; the listeners still populate them for
    /// whatever punch/loop UI wants them next.
    var loopStart: Float = 0
    var loopLength: Float = 0
    var songLength: Float = 0

    struct CuePoint: Identifiable {
        let id: Int            // index in Live's cue_points list (jump target)
        let name: String
        let time: Float        // arrangement position in beats
    }
    /// Arrangement locators, sorted by time.
    var cuePoints: [CuePoint] = []
    /// Whether Live has recently played MIDI available to capture. Needs the
    /// vendored can_capture_midi endpoint; stays true (button enabled) on
    /// older script builds that never reply.
    var canCaptureMidi = true

    struct BrowserItem: Identifiable {
        let id: Int            // index within its folder
        let name: String
        let isFolder: Bool
        let isLoadable: Bool
    }
    var browserPath: [Int] = []
    var browserNames: [String] = []  // breadcrumb labels matching browserPath
    var browserItems: [BrowserItem] = []
    var browserTotal = 0
    var browserLoading = false

    /// One library search hit. `path` addresses the item from the category
    /// roots, exactly like `browserPath` + a child index — so load/preview
    /// take it directly and a folder hit can become the browsing location.
    struct BrowserSearchResult: Identifiable {
        let id: Int              // result index within the current reply set
        let path: [Int]
        let pathNames: [String]  // one name per path component; last = item
        let isFolder: Bool
        let isLoadable: Bool
        var name: String { pathNames.last ?? "" }
        var breadcrumb: String { pathNames.dropLast().joined(separator: " › ") }
    }
    var browserSearchQuery = ""
    var browserSearchResults: [BrowserSearchResult] = []
    var browserSearchTotal = 0
    var browserSearching = false
    /// The script capped the walk (results / nodes / time budget) — the
    /// list is the best matches, not everything.
    var browserSearchTruncated = false
    /// The connected script predates /live/browser/search; the search UI
    /// shows an update hint instead of an empty result.
    var browserSearchUnsupported = false

    struct DeviceParam: Identifiable {
        let id: Int
        var name = ""
        var value: Float = 0
        var min: Float = 0
        var max: Float = 1
    }
    var selectedTrack = -1
    var deviceNames: [String] = []
    var selectedDevice = 0
    var deviceParams: [DeviceParam] = []
    var tracks: [TrackState] = []
    /// Sample names from the first drum rack on each track, keyed by MIDI note.
    var drumPadNames: [Int: [Int: String]] = [:]
    var numScenes = 0
    /// Scene names/colors for the Session grid's launch column.
    var scenes: [SceneState] = []
    /// clips[trackIndex][sceneIndex]
    var clips: [[ClipState]] = []
    var lastError = ""

    /// Warp/pitch/gain values for the one open clip editor (Session
    /// context menu → Warp & Pitch). Device-panel pattern: fetched on
    /// open, listened while open, dropped on close — nothing per-cell.
    struct ClipWarpState {
        var warping = false
        var warpMode = 0
        var pitchCoarse = 0
        var pitchFine: Float = 0
        var gain: Float = 0
        /// Live's human-readable gain ("-3.2 dB") — display truth; `gain`
        /// is the 0…1 control value.
        var gainLabel = ""
        /// First reply landed — the sheet shows a syncing hint until then.
        var loaded = false
    }
    var warpEdit = ClipWarpState()
    /// Clip the warp editor targets; -1 = closed. Also the stale-reply
    /// drop guard, like the device panel's selectedTrack/selectedDevice.
    var warpTrack = -1
    var warpScene = -1
    /// Wall-clock of the last local set per property. Listener echoes and
    /// heartbeat polls inside this window are the user's own edit bouncing
    /// back — applying them mid-drag makes the slider fight the finger.
    private var warpSetTimes: [String: Date] = [:]
    /// Same guard, for tempo. Live's listener fires on every set and the
    /// reply lands about a tick later carrying a value the finger has already
    /// moved past, so an ungated echo makes the BPM readout stutter — or, on
    /// a held − / +, increment from a stale base and stall.
    private var tempoSetTime = Date.distantPast

    static let maxScenes = 24

    init() {
        host = UserDefaults.standard.string(forKey: "liveHost") ?? ""
        osc.onMessage = { [weak self] message in
            Task { @MainActor in
                self?.handle(message)
            }
        }
        osc.onSocketState = { [weak self] state in
            Task { @MainActor in
                self?.socketState = state
            }
        }
        connect()
    }

    // MARK: - Connection

    func connect() {
        // No Mac configured yet (first run): don't dial or start the
        // heartbeat — the Setup hint points at the host field instead.
        guard !host.isEmpty else {
            osc.disconnect()
            heartbeatTimer?.invalidate()
            heartbeatTimer = nil
            isConnected = false
            return
        }
        resubscribeTracks = true
        needsResync = false
        silentTicks = 0
        ticksSinceResync = 0
        osc.connect(host: host)
        refresh()
        heartbeatTimer?.invalidate()
        heartbeatTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.heartbeat()
            }
        }
    }

    private func heartbeat() {
        osc.send("/live/test")
        // Locators have no AbletonOSC listener, so poll them with the
        // heartbeat; the handler drops replies that didn't change.
        osc.send("/live/song/get/cue_points")
        // Neither do drum racks or device chains — poll the pads' active
        // track so an instrument swapped on the Mac shows up within a
        // heartbeat instead of on the next tab switch. Both reply handlers
        // drop no-change values, so the steady state costs nothing visible.
        let padTrack = liveSelectedTrack >= 0 ? liveSelectedTrack : selectedTrack
        if padTrack >= 0 {
            osc.send("/live/track/get/drum_pads", [.int(Int32(padTrack))])
            osc.send("/live/track/get/devices/name", [.int(Int32(padTrack))])
        }
        // The warp editor's listeners die if AbletonOSC restarts while the
        // sheet is open (they're not re-subscribed by refreshTracks); this
        // poll keeps it honest, and warpReply's echo gate keeps the poll
        // from fighting an in-progress drag.
        if warpTrack >= 0 {
            for prop in Self.warpProps {
                osc.send("/live/clip/get/\(prop)", [.int(Int32(warpTrack)), .int(Int32(warpScene))])
            }
        }
        // The whole per-track re-subscribe hangs off one unacked num_tracks
        // datagram — keep asking until the reply lands and clears the flag.
        if resubscribeTracks {
            osc.send("/live/song/get/num_tracks")
        }
        if Date().timeIntervalSince(lastReplyDate) > 8 {
            isConnected = false
            needsResync = true
            silentTicks += 1
            if silentTicks.isMultiple(of: 3) {
                osc.connect(host: host)
            }
        } else {
            silentTicks = 0
            // An AbletonOSC restart faster than the reply timeout (control
            // surface re-select, /live/api/reload) is invisible to silence
            // detection, and its /live/startup only goes to localhost — so
            // bound listener staleness with a periodic resync. Re-listening
            // is idempotent and refreshTracks preserves unchanged state, so
            // this is invisible in the UI.
            ticksSinceResync += 1
            if ticksSinceResync >= 10 {
                resync()
            }
        }
    }

    /// Re-subscribes every listener and re-fetches all state. Required after
    /// any AbletonOSC restart (Live relaunch, control-surface re-select,
    /// /live/api/reload) — the script forgets all listeners, and replies
    /// alone can't reveal that.
    private func resync() {
        ticksSinceResync = 0
        resubscribeTracks = true
        // The script may have been updated since the capability was probed.
        fixedLengthUnsupported = false
        browserSearchUnsupported = false
        refresh()
    }

    /// Call when the app returns to the foreground. Timers were suspended
    /// and listener pushes were dropped while backgrounded, so judge
    /// staleness immediately and re-pull state instead of waiting for the
    /// next heartbeat.
    func appBecameActive() {
        if Date().timeIntervalSince(lastReplyDate) > 8 {
            isConnected = false
            connect()
        } else {
            resync()
        }
    }

    func refresh() {
        osc.send("/live/test")
        osc.send("/live/song/get/is_playing")
        osc.send("/live/song/get/tempo")
        osc.send("/live/song/get/metronome")
        osc.send("/live/song/get/record_mode")
        osc.send("/live/song/get/loop")
        osc.send("/live/song/get/count_in_duration")
        osc.send("/live/song/get/midi_recording_quantization")
        osc.send("/live/song/get/num_tracks")
        osc.send("/live/song/get/num_scenes")
        osc.send("/live/song/get/return_track_names")
        osc.send("/live/song/start_listen/is_playing")
        osc.send("/live/song/start_listen/tempo")
        osc.send("/live/song/start_listen/record_mode")
        osc.send("/live/song/start_listen/loop")
        osc.send("/live/song/get/session_record")
        osc.send("/live/song/start_listen/session_record")
        osc.send("/live/song/get/is_ableton_link_enabled")
        osc.send("/live/song/start_listen/is_ableton_link_enabled")
        osc.send("/live/song/get/punch_in")
        osc.send("/live/song/start_listen/punch_in")
        osc.send("/live/song/get/punch_out")
        osc.send("/live/song/start_listen/punch_out")
        osc.send("/live/song/get/arrangement_overdub")
        osc.send("/live/song/start_listen/arrangement_overdub")
        osc.send("/live/song/get/signature_numerator")
        osc.send("/live/song/start_listen/signature_numerator")
        osc.send("/live/song/get/signature_denominator")
        osc.send("/live/song/start_listen/signature_denominator")
        osc.send("/live/song/get/current_song_time")
        osc.send("/live/song/start_listen/beat")
        osc.send("/live/song/get/loop_start")
        osc.send("/live/song/start_listen/loop_start")
        osc.send("/live/song/get/loop_length")
        osc.send("/live/song/start_listen/loop_length")
        osc.send("/live/song/get/song_length")
        osc.send("/live/song/start_listen/song_length")
        osc.send("/live/song/get/cue_points")
        osc.send("/live/song/get/can_capture_midi")
        osc.send("/live/song/start_listen/can_capture_midi")
        // Follow Live's own track selection so the pads switch drum racks
        // when a different track is picked on the Mac
        osc.send("/live/view/get/selected_track")
        osc.send("/live/view/start_listen/selected_track")
        // Follow the highlighted scene so "print to clip" lands on it
        osc.send("/live/view/get/selected_scene")
        osc.send("/live/view/start_listen/selected_scene")
    }

    /// Live's view selection, kept in sync via the selected_track listener.
    /// This is the source of truth for which drum rack the pads show — the
    /// app's own selectTrack() also routes through Live's selection.
    var liveSelectedTrack = -1

    /// Live's highlighted scene, kept in sync via the selected_scene
    /// listener. Print-to-clip targets this row.
    var liveSelectedScene = -1

    /// The note→name map the pads and sequencer display: the selected
    /// track's drum rack. A selected track WITHOUT a rack returns empty —
    /// showing another track's drum names on a bass would be a lie; the
    /// pads carry the instrument name instead. The first-rack fallback only
    /// applies when nothing is selected (e.g. the Master track).
    var activeDrumPads: [Int: String] {
        if liveSelectedTrack >= 0 || selectedTrack >= 0 {
            if let pads = drumPadNames[liveSelectedTrack], !pads.isEmpty { return pads }
            if liveSelectedTrack < 0, let pads = drumPadNames[selectedTrack], !pads.isEmpty {
                return pads
            }
            return [:]
        }
        return drumPadNames.sorted { $0.key < $1.key }
            .first(where: { !$0.value.isEmpty })?.value ?? [:]
    }

    /// First device name per track (the instrument, usually) — what the
    /// pads show when the selected track has no drum rack.
    private var instrumentNames: [Int: String] = [:]

    /// Label for pads on a non-drum track: the selected track's instrument,
    /// falling back to its name. nil when nothing is selected.
    var activeInstrumentName: String? {
        let track = liveSelectedTrack >= 0 ? liveSelectedTrack : selectedTrack
        guard tracks.indices.contains(track) else { return nil }
        if let device = instrumentNames[track], !device.isEmpty { return device }
        let name = tracks[track].name
        return name.isEmpty ? "Track \(track + 1)" : name
    }

    func refreshDrumPads() {
        for t in tracks.indices {
            osc.send("/live/track/get/drum_pads", [.int(Int32(t))])
        }
    }

    private func refreshTracks(count: Int) {
        // Keep existing state when the shape is unchanged: every value is
        // re-queried below anyway, and rebuilding would blank names and
        // levels for the moment until replies repopulate them — visible as
        // a flicker on each resync.
        if tracks.count != count {
            tracks = (0..<count).map { TrackState(id: $0) }
        }
        let sceneCount = min(numScenes, Self.maxScenes)
        if clips.count != count || (clips.first?.count ?? -1) != sceneCount {
            clips = Array(repeating: Array(repeating: ClipState(), count: max(sceneCount, 0)), count: count)
        }
        if scenes.count != sceneCount {
            scenes = (0..<max(sceneCount, 0)).map { SceneState(id: $0) }
        }
        for s in 0..<sceneCount {
            let sc = Int32(s)
            osc.send("/live/scene/get/name", [.int(sc)])
            osc.send("/live/scene/get/color", [.int(sc)])
            osc.send("/live/scene/start_listen/name", [.int(sc)])
            osc.send("/live/scene/start_listen/color", [.int(sc)])
        }
        for i in 0..<count {
            let t = Int32(i)
            // Device chains aren't listenable — fetched here, then polled
            // for the active track by the heartbeat.
            osc.send("/live/track/get/devices/name", [.int(t)])
            // name/color ARE listenable, and must be: Live auto-renames a
            // track when its instrument is replaced, and without the
            // listener Session kept showing the old instrument's name
            // until the next full resync.
            for prop in ["name", "color", "volume", "panning", "mute",
                         "solo", "arm", "playing_slot_index"] {
                osc.send("/live/track/get/\(prop)", [.int(t)])
                osc.send("/live/track/start_listen/\(prop)", [.int(t)])
            }
            // Routing summary for the mixer's IN/OUT buttons + send levels
            refreshInputRouting(track: i)
            refreshSends(track: i)
            for s in 0..<sceneCount {
                osc.send("/live/clip_slot/get/has_clip", [.int(t), .int(Int32(s))])
                // Queued-launch flash, Launchpad-style: fires on the press
                // and clears at the quantization boundary.
                osc.send("/live/clip_slot/start_listen/is_triggered", [.int(t), .int(Int32(s))])
            }
        }
        refreshDrumPads()
    }

    // MARK: - Transport

    func play() { osc.send("/live/song/start_playing") }
    func continuePlaying() { osc.send("/live/song/continue_playing") }
    func stop() { osc.send("/live/song/stop_playing") }
    func stopAllClips() { osc.send("/live/song/stop_all_clips") }

    func toggleRecord() {
        osc.send("/live/song/set/record_mode", [.int(recordMode ? 0 : 1)])
        recordMode.toggle()
    }

    func toggleMetronome() {
        metronome.toggle()
        osc.send("/live/song/set/metronome", [.int(metronome ? 1 : 0)])
    }

    func setTempo(_ bpm: Float) {
        tempo = min(max(bpm, 20), 999)
        tempoSetTime = Date()
        osc.send("/live/song/set/tempo", [.float(tempo)])
    }

    func toggleLoop() {
        loop.toggle()
        osc.send("/live/song/set/loop", [.int(loop ? 1 : 0)])
    }

    /// Session record: captures armed tracks into session clip slots
    /// (count-in and record quantization apply).
    func toggleSessionRecord() {
        sessionRecord.toggle()
        osc.send("/live/song/set/session_record", [.int(sessionRecord ? 1 : 0)])
    }

    /// Hands playback control back to the arrangement after session clips
    /// have overridden it.
    func backToArrangement() {
        osc.send("/live/song/set/back_to_arranger", [.int(0)])
    }

    /// Saves the Live set on the Mac (vendored /live/song/save endpoint).
    func saveSet() { osc.send("/live/song/save") }

    /// Live 12's Capture MIDI — pulls the notes just played on armed/monitored
    /// tracks into a clip after the fact.
    func captureMidi() { osc.send("/live/song/capture_midi") }

    func togglePunchIn() {
        punchIn.toggle()
        osc.send("/live/song/set/punch_in", [.int(punchIn ? 1 : 0)])
    }

    func togglePunchOut() {
        punchOut.toggle()
        osc.send("/live/song/set/punch_out", [.int(punchOut ? 1 : 0)])
    }

    func toggleArrangementOverdub() {
        arrangementOverdub.toggle()
        osc.send("/live/song/set/arrangement_overdub", [.int(arrangementOverdub ? 1 : 0)])
    }

    // MARK: - Arrangement position & locators

    /// Quarter-note beats per bar for the current time signature.
    private var quartersPerBar: Float {
        4 * Float(sigNumerator) / Float(max(sigDenominator, 1))
    }

    /// Playhead as "bar.beat" in the current time signature.
    var positionDisplay: String {
        let qpb = max(quartersPerBar, 0.01)
        let beat = Float(max(currentBeat, 0))
        let bar = Int(beat / qpb) + 1
        let sigBeat = Int(beat.truncatingRemainder(dividingBy: qpb) * Float(sigDenominator) / 4) + 1
        return "\(bar).\(sigBeat)"
    }

    func barNumber(forBeats time: Float) -> Int {
        Int(time / max(quartersPerBar, 0.01)) + 1
    }

    func jumpToStart() {
        currentBeat = 0
        osc.send("/live/song/set/current_song_time", [.float(0)])
    }

    /// Seek the arrangement playhead. Optimistic local update so the UI
    /// responds instantly; the beat listener reconciles once Live reports
    /// from the new position. No UI calls this since the arrangement
    /// ribbon retired — kept for the next arrangement-seek surface.
    func setSongPosition(_ beats: Float) {
        let clamped = max(0, beats)
        currentBeat = Int(clamped)
        osc.send("/live/song/set/current_song_time", [.float(clamped)])
    }

    func prevCue() {
        osc.send("/live/song/jump_to_prev_cue")
        osc.send("/live/song/get/current_song_time")
    }

    func nextCue() {
        osc.send("/live/song/jump_to_next_cue")
        osc.send("/live/song/get/current_song_time")
    }

    func jumpToCue(_ index: Int) {
        osc.send("/live/song/cue_point/jump", [.int(Int32(index))])
        osc.send("/live/song/get/current_song_time")
    }

    /// Adds a locator at the playhead, or deletes the one already there.
    func toggleCueAtPlayhead() {
        osc.send("/live/song/set_or_delete_cue")
        osc.send("/live/song/get/cue_points")
    }

    func undo() { osc.send("/live/song/undo") }
    func redo() { osc.send("/live/song/redo") }

    /// Live's own tap-tempo (averages recent taps on the Mac side).
    func tapTempo() { osc.send("/live/song/tap_tempo") }

    func createScene() {
        osc.send("/live/song/create_scene", [.int(-1)])   // -1 = append at end
        osc.send("/live/song/get/num_scenes")
    }

    func duplicateSelectedScene() {
        guard liveSelectedScene >= 0 else { return }
        osc.send("/live/song/duplicate_scene", [.int(Int32(liveSelectedScene))])
        osc.send("/live/song/get/num_scenes")
    }

    func fireSelectedScene() { osc.send("/live/scene/fire_selected") }

    /// Clears the "automation overridden" state after a manual tweak.
    func reEnableAutomation() { osc.send("/live/song/re_enable_automation") }

    func toggleLink() {
        osc.send("/live/song/set/is_ableton_link_enabled", [.int(linkEnabled ? 0 : 1)])
    }

    /// Nudge the arrangement playhead by whole bars (signature-aware).
    func jumpBy(bars: Int) {
        osc.send("/live/song/jump_by", [.float(Float(bars * sigNumerator))])
    }

    /// Cycle count-in None → 1 → 2 → 4 bars.
    func cycleCountIn() { setCountIn((countInDuration + 1) % 4) }

    /// Live's reported selection when known, else the app-side one — the
    /// same resolution the Session track headers use.
    var resolvedSelectedTrack: Int {
        liveSelectedTrack >= 0 ? liveSelectedTrack : selectedTrack
    }

    func duplicateSelectedTrack() {
        guard resolvedSelectedTrack >= 0 else { return }
        osc.send("/live/song/duplicate_track", [.int(Int32(resolvedSelectedTrack))])
        osc.send("/live/song/get/num_tracks")
    }

    func createReturnTrack() { osc.send("/live/song/create_return_track") }

    /// Inserts a track at the end of the set (-1 = append) and re-queries
    /// the track list so the Mixer/Session tabs pick it up.
    func createMidiTrack() {
        osc.send("/live/song/create_midi_track", [.int(-1)])
        osc.send("/live/song/get/num_tracks")
    }

    func createAudioTrack() {
        osc.send("/live/song/create_audio_track", [.int(-1)])
        osc.send("/live/song/get/num_tracks")
    }

    func setCountIn(_ value: Int) {
        countInDuration = value
        osc.send("/live/song/set/count_in_duration", [.int(Int32(value))])
    }

    func setRecordQuantization(_ value: Int) {
        recordQuantization = value
        osc.send("/live/song/set/midi_recording_quantization", [.int(Int32(value))])
    }

    /// The last non-off record quantization, restored by the QNT toggle.
    /// 5 = 1/16, Live's default and the Launchpad's fixed grid.
    private var lastRecordQuantization =
        UserDefaults.standard.object(forKey: "lastRecordQuant") as? Int ?? 5 {
        didSet { UserDefaults.standard.set(lastRecordQuantization, forKey: "lastRecordQuant") }
    }

    /// Launchpad's shift+Quantise: flip Record Quantise on/off without
    /// losing the grid setting (off is just value 0 in Live).
    func toggleRecordQuantize() {
        if recordQuantization > 0 {
            lastRecordQuantization = recordQuantization
            setRecordQuantization(0)
        } else {
            setRecordQuantization(lastRecordQuantization)
        }
    }

    func selectTrack(_ track: Int) {
        if selectedTrack == track {
            selectedTrack = -1          // tap again to close the device panel
            deviceNames = []
            deviceParams = []
            return
        }
        selectedTrack = track
        deviceNames = []
        deviceParams = []
        selectedDevice = 0
        osc.send("/live/view/set/selected_track", [.int(Int32(track))])
        osc.send("/live/track/get/devices/name", [.int(Int32(track))])
    }

    func selectDevice(_ device: Int) {
        selectedDevice = device
        deviceParams = []
        let args: [OSCValue] = [.int(Int32(selectedTrack)), .int(Int32(device))]
        osc.send("/live/device/get/parameters/name", args)
        osc.send("/live/device/get/parameters/min", args)
        osc.send("/live/device/get/parameters/max", args)
        osc.send("/live/device/get/parameters/value", args)
    }

    func setDeviceParam(_ param: Int, _ value: Float) {
        guard let index = deviceParams.firstIndex(where: { $0.id == param }) else { return }
        deviceParams[index].value = value
        osc.send("/live/device/set/parameter/value",
                 [.int(Int32(selectedTrack)), .int(Int32(selectedDevice)),
                  .int(Int32(param)), .float(value)])
    }

    // MARK: - Input routing (Live's MIDI From / Audio From section)

    /// One track's input routing as Live reports it: the source port
    /// ("All Ins", "Network (RTP Session 1)", a controller), the channel
    /// within it ("All Channels", "Ch. 5", "1/2" on audio tracks), and the
    /// monitor state. The summary fields refresh with every track sweep;
    /// the available lists load when the mixer's routing popover opens.
    struct RoutingState {
        var inputType = ""
        var inputChannel = ""
        var availableTypes: [String] = []
        var availableChannels: [String] = []
        var monitor = 1                    // Live: 0 = In, 1 = Auto, 2 = Off
        var hasMidiInput = false
        /// True once the popover's full query has answered — gates the pickers.
        var detailLoaded = false
        // Output side — Live's Audio To / MIDI To. "Main" and sends-only
        // destinations report a single empty channel name; the UI hides
        // the channel picker then, exactly like Live's second chooser.
        var outputType = ""
        var outputChannel = ""
        var availableOutTypes: [String] = []
        var availableOutChannels: [String] = []
        var outDetailLoaded = false
    }
    var routing: [Int: RoutingState] = [:]

    /// Summary query, part of every track refresh: enough for the strip
    /// button label without the heavyweight available lists. Also keeps a
    /// listener on the monitor state — it's a plain listenable property.
    func refreshInputRouting(track: Int) {
        let t = Int32(track)
        osc.send("/live/track/get/has_midi_input", [.int(t)])
        osc.send("/live/track/get/input_routing_type", [.int(t)])
        osc.send("/live/track/get/input_routing_channel", [.int(t)])
        osc.send("/live/track/get/current_monitoring_state", [.int(t)])
        osc.send("/live/track/start_listen/current_monitoring_state", [.int(t)])
        osc.send("/live/track/get/output_routing_type", [.int(t)])
        osc.send("/live/track/get/output_routing_channel", [.int(t)])
    }

    /// Full query for the OUT popover: destination and channel lists.
    func queryOutputRouting(track: Int) {
        let t = Int32(track)
        osc.send("/live/track/get/output_routing_type", [.int(t)])
        osc.send("/live/track/get/output_routing_channel", [.int(t)])
        osc.send("/live/track/get/available_output_routing_types", [.int(t)])
        osc.send("/live/track/get/available_output_routing_channels", [.int(t)])
    }

    /// Sets the track's output destination (Live's "Audio To" / "MIDI To").
    /// The channel list depends on the destination, so both re-query.
    func setOutputRoutingType(track: Int, _ name: String) {
        routing[track, default: RoutingState()].outputType = name
        let t = Int32(track)
        osc.send("/live/track/set/output_routing_type", [.int(t), .string(name)])
        osc.send("/live/track/get/available_output_routing_channels", [.int(t)])
        osc.send("/live/track/get/output_routing_channel", [.int(t)])
    }

    func setOutputRoutingChannel(track: Int, _ name: String) {
        routing[track, default: RoutingState()].outputChannel = name
        osc.send("/live/track/set/output_routing_channel",
                 [.int(Int32(track)), .string(name)])
    }

    // MARK: - Sends

    /// Return-track names in send order — Send A feeds returnNames[0].
    /// Needs the vendored return_track_names endpoint; stays empty (sends
    /// row hidden) on older script builds.
    var returnNames: [String] = []
    /// Per-track send levels, indexed like returnNames.
    var sendValues: [Int: [Float]] = [:]

    func refreshSends(track: Int) {
        for s in 0..<returnNames.count {
            osc.send("/live/track/get/send", [.int(Int32(track)), .int(Int32(s))])
        }
    }

    func setSend(track: Int, send: Int, _ value: Float) {
        var sends = sendValues[track] ?? []
        while sends.count <= send { sends.append(0) }
        sends[send] = value
        sendValues[track] = sends
        osc.send("/live/track/set/send",
                 [.int(Int32(track)), .int(Int32(send)), .float(value)])
    }

    /// Full query for the routing popover: the port and channel lists too.
    func queryInputRouting(track: Int) {
        refreshInputRouting(track: track)
        let t = Int32(track)
        osc.send("/live/track/get/available_input_routing_types", [.int(t)])
        osc.send("/live/track/get/available_input_routing_channels", [.int(t)])
    }

    /// Sets the track's input port (Live's "MIDI From" / "Audio From").
    /// The channel list depends on the port, so both are re-queried for
    /// wherever Live lands.
    func setInputRoutingType(track: Int, _ name: String) {
        routing[track, default: RoutingState()].inputType = name
        let t = Int32(track)
        osc.send("/live/track/set/input_routing_type", [.int(t), .string(name)])
        osc.send("/live/track/get/available_input_routing_channels", [.int(t)])
        osc.send("/live/track/get/input_routing_channel", [.int(t)])
    }

    func setInputRoutingChannel(track: Int, _ name: String) {
        routing[track, default: RoutingState()].inputChannel = name
        osc.send("/live/track/set/input_routing_channel",
                 [.int(Int32(track)), .string(name)])
    }

    /// 0 = In, 1 = Auto, 2 = Off — Live's monitor radio group.
    func setMonitorState(track: Int, _ state: Int) {
        routing[track, default: RoutingState()].monitor = state
        osc.send("/live/track/set/current_monitoring_state",
                 [.int(Int32(track)), .int(Int32(state))])
    }

    // MARK: - Library browser

    func browseRoot() {
        browserPath = []
        browserNames = []
        requestChildren()
    }

    func browseInto(_ item: BrowserItem) {
        browserPath.append(item.id)
        browserNames.append(item.name)
        requestChildren()
    }

    func browseBack() {
        guard !browserPath.isEmpty else { return }
        browserPath.removeLast()
        browserNames.removeLast()
        requestChildren()
    }

    private func requestChildren() {
        browserItems = []
        browserTotal = 0
        browserLoading = true
        osc.send("/live/browser/stop_preview")
        osc.send("/live/browser/get/children", browserPath.map { .int(Int32($0)) })
    }

    func loadBrowserItem(_ item: BrowserItem) {
        let path = browserPath + [item.id]
        osc.send("/live/browser/load", path.map { .int(Int32($0)) })
    }

    func previewBrowserItem(_ item: BrowserItem) {
        let path = browserPath + [item.id]
        osc.send("/live/browser/preview", path.map { .int(Int32($0)) })
    }

    func stopPreview() {
        osc.send("/live/browser/stop_preview")
    }

    /// Kicks off a library-wide name search on the script. Results stream
    /// back as /live/browser/search_result chunks; replies for anything
    /// but the latest query are dropped, so rapid re-searches are safe.
    func searchLibrary(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        browserSearchQuery = trimmed
        browserSearchResults = []
        browserSearchTotal = 0
        browserSearchTruncated = false
        guard !trimmed.isEmpty else {
            browserSearching = false
            return
        }
        browserSearching = true
        osc.send("/live/browser/search", [.string(trimmed)])
    }

    func clearLibrarySearch() {
        browserSearchQuery = ""
        browserSearchResults = []
        browserSearchTotal = 0
        browserSearching = false
        browserSearchTruncated = false
    }

    func loadSearchResult(_ result: BrowserSearchResult) {
        osc.send("/live/browser/load", result.path.map { .int(Int32($0)) })
    }

    func previewSearchResult(_ result: BrowserSearchResult) {
        osc.send("/live/browser/preview", result.path.map { .int(Int32($0)) })
    }

    /// Makes a folder hit the browser's current location — the search
    /// reply carries the full name chain, so the breadcrumb stays honest.
    func browseToSearchResult(_ result: BrowserSearchResult) {
        browserPath = result.path
        browserNames = result.pathNames
        requestChildren()
    }

    // MARK: - Tracks

    func setVolume(track: Int, _ value: Float) {
        guard tracks.indices.contains(track) else { return }
        tracks[track].volume = value
        osc.send("/live/track/set/volume", [.int(Int32(track)), .float(value)])
    }

    func setPan(track: Int, _ value: Float) {
        guard tracks.indices.contains(track) else { return }
        tracks[track].pan = value
        osc.send("/live/track/set/panning", [.int(Int32(track)), .float(value)])
    }

    func toggleMute(track: Int) {
        guard tracks.indices.contains(track) else { return }
        tracks[track].mute.toggle()
        osc.send("/live/track/set/mute", [.int(Int32(track)), .int(tracks[track].mute ? 1 : 0)])
    }

    func toggleSolo(track: Int) {
        guard tracks.indices.contains(track) else { return }
        tracks[track].solo.toggle()
        osc.send("/live/track/set/solo", [.int(Int32(track)), .int(tracks[track].solo ? 1 : 0)])
    }

    func toggleArm(track: Int) {
        guard tracks.indices.contains(track) else { return }
        tracks[track].arm.toggle()
        osc.send("/live/track/set/arm", [.int(Int32(track)), .int(tracks[track].arm ? 1 : 0)])
    }

    // MARK: - Clips & scenes

    func fireClip(track: Int, scene: Int) {
        osc.send("/live/clip/fire", [.int(Int32(track)), .int(Int32(scene))])
    }

    /// Launchpad's Fixed Length: recordings into empty slots stop and loop
    /// after `fixedLengthBars`. Uses the vendored fire_length endpoint.
    var fixedLengthEnabled = UserDefaults.standard.bool(forKey: "fixedLength") {
        didSet { UserDefaults.standard.set(fixedLengthEnabled, forKey: "fixedLength") }
    }
    var fixedLengthBars = max(1, UserDefaults.standard.object(forKey: "fixedLengthBars") as? Int ?? 4) {
        didSet { UserDefaults.standard.set(fixedLengthBars, forKey: "fixedLengthBars") }
    }

    /// Set while a fire_length is in flight so an "unknown address" error
    /// from an old script can fall back to a plain fire without losing the
    /// take (the error round-trip is a few ms on LAN, well inside the
    /// launch-quantization window).
    private var pendingFixedLengthFire: (track: Int, scene: Int, at: Date)?
    /// The connected script predates the vendored fire_length endpoint;
    /// the chip shows a degraded state and taps fall back to plain fire.
    var fixedLengthUnsupported = false

    /// Fires the SLOT, which works when it's empty too: on an armed track
    /// Live starts recording into it (the clip-level fire needs a clip).
    /// With Fixed Length on, the recording auto-stops after the set bars.
    func fireSlot(track: Int, scene: Int) {
        if fixedLengthEnabled && !fixedLengthUnsupported {
            let beats = Float(fixedLengthBars) * quartersPerBar
            pendingFixedLengthFire = (track, scene, Date())
            osc.send("/live/clip_slot/fire_length",
                     [.int(Int32(track)), .int(Int32(scene)), .float(beats)])
        } else {
            osc.send("/live/clip_slot/fire", [.int(Int32(track)), .int(Int32(scene))])
        }
    }

    /// Launchpad's Quantise-a-clip: snap the clip's notes to the Record
    /// Quantise grid (or 1/16 when that's off), full strength. Undoable
    /// in Live.
    func quantizeClip(track: Int, scene: Int) {
        let grid = recordQuantization > 0 ? recordQuantization : 5
        osc.send("/live/clip/quantize",
                 [.int(Int32(track)), .int(Int32(scene)), .int(Int32(grid)), .float(1.0)])
    }

    func stopTrack(_ track: Int) {
        osc.send("/live/track/stop_all_clips", [.int(Int32(track))])
    }

    func fireScene(_ scene: Int) {
        osc.send("/live/scene/fire", [.int(Int32(scene))])
    }

    /// Launchpad's shift+pad: focus a slot in Live without launching it.
    /// Print-to-clip and the pads' drum rack follow this selection.
    func selectClipSlot(track: Int, scene: Int) {
        osc.send("/live/view/set/selected_track", [.int(Int32(track))])
        osc.send("/live/view/set/selected_scene", [.int(Int32(scene))])
    }

    /// Launchpad's Duplicate: copy a clip into the slot below (overwriting
    /// it, undoable in Live), growing the set by a scene at the bottom edge.
    func duplicateClip(track: Int, scene: Int) {
        guard clips.indices.contains(track), clips[track].indices.contains(scene) else { return }
        let below = scene + 1
        if below >= (clips.first?.count ?? 0) {
            osc.send("/live/song/create_scene", [.int(-1)])
        }
        osc.send("/live/clip_slot/duplicate_clip_to",
                 [.int(Int32(track)), .int(Int32(scene)),
                  .int(Int32(track)), .int(Int32(below))])
        osc.send("/live/song/get/num_scenes")
        osc.send("/live/clip_slot/get/has_clip", [.int(Int32(track)), .int(Int32(below))])
    }

    /// Launchpad's Double: repeat the clip's loop so 2 bars become 4.
    func doubleClipLoop(track: Int, scene: Int) {
        osc.send("/live/clip/duplicate_loop", [.int(Int32(track)), .int(Int32(scene))])
    }

    /// Launchpad's Clear: delete the clip from its slot (undoable in Live).
    func deleteClip(track: Int, scene: Int) {
        osc.send("/live/clip_slot/delete_clip", [.int(Int32(track)), .int(Int32(scene))])
        osc.send("/live/clip_slot/get/has_clip", [.int(Int32(track)), .int(Int32(scene))])
    }

    // MARK: Clip warp editor

    /// The audio-clip properties the warp editor mirrors. All are settable
    /// and listenable in the vendored AbletonOSC except gain_display_string
    /// (get/listen only — the dB text).
    private static let warpProps = ["warping", "warp_mode", "pitch_coarse",
                                    "pitch_fine", "gain", "gain_display_string"]

    func openWarpEditor(track: Int, scene: Int) {
        if warpTrack >= 0 { closeWarpEditor() }
        warpTrack = track
        warpScene = scene
        warpEdit = ClipWarpState()
        warpSetTimes = [:]
        for prop in Self.warpProps {
            osc.send("/live/clip/get/\(prop)", [.int(Int32(track)), .int(Int32(scene))])
            osc.send("/live/clip/start_listen/\(prop)", [.int(Int32(track)), .int(Int32(scene))])
        }
    }

    /// Stop the listeners explicitly — subscriptions are per (prop, clip)
    /// on the server, and a switched-away clip would keep broadcasting.
    func closeWarpEditor() {
        guard warpTrack >= 0 else { return }
        for prop in Self.warpProps {
            osc.send("/live/clip/stop_listen/\(prop)", [.int(Int32(warpTrack)), .int(Int32(warpScene))])
        }
        warpTrack = -1
        warpScene = -1
    }

    // Setters: optimistic local write, then send. Type discipline matters —
    // Live's Boost.Python bindings do NOT coerce, so warp_mode/pitch_coarse
    // must go as ints and pitch_fine/gain as floats.

    func setClipWarping(_ on: Bool) {
        guard warpTrack >= 0 else { return }
        warpEdit.warping = on
        warpSetTimes["warping"] = Date()
        osc.send("/live/clip/set/warping", [.int(Int32(warpTrack)), .int(Int32(warpScene)), .int(on ? 1 : 0)])
    }

    func setClipWarpMode(_ mode: Int) {
        guard warpTrack >= 0 else { return }
        warpEdit.warpMode = mode
        warpSetTimes["warp_mode"] = Date()
        osc.send("/live/clip/set/warp_mode", [.int(Int32(warpTrack)), .int(Int32(warpScene)), .int(Int32(mode))])
    }

    func setClipPitchCoarse(_ semis: Int) {
        guard warpTrack >= 0 else { return }
        let clamped = max(-48, min(48, semis))
        warpEdit.pitchCoarse = clamped
        warpSetTimes["pitch_coarse"] = Date()
        osc.send("/live/clip/set/pitch_coarse", [.int(Int32(warpTrack)), .int(Int32(warpScene)), .int(Int32(clamped))])
    }

    func setClipPitchFine(_ cents: Float) {
        guard warpTrack >= 0 else { return }
        let clamped = max(-50, min(50, cents))
        warpEdit.pitchFine = clamped
        warpSetTimes["pitch_fine"] = Date()
        osc.send("/live/clip/set/pitch_fine", [.int(Int32(warpTrack)), .int(Int32(warpScene)), .float(clamped)])
    }

    func setClipGain(_ value: Float) {
        guard warpTrack >= 0 else { return }
        let clamped = max(0, min(1, value))
        warpEdit.gain = clamped
        warpSetTimes["gain"] = Date()
        osc.send("/live/clip/set/gain", [.int(Int32(warpTrack)), .int(Int32(warpScene)), .float(clamped)])
        // The dB label is computed by Live — nudge it; the listener push
        // for gain_display_string follows the set.
        osc.send("/live/clip/get/gain_display_string", [.int(Int32(warpTrack)), .int(Int32(warpScene))])
    }

    /// Reply gate for warp-editor properties: right clip, and not an echo
    /// of an edit the user just made here.
    private func warpReply(_ args: [OSCValue], _ prop: String) -> OSCValue? {
        guard args.count >= 3,
              args[0].intValue == warpTrack,
              args[1].intValue == warpScene else { return nil }
        if let t = warpSetTimes[prop], Date().timeIntervalSince(t) < 0.3 { return nil }
        return args[2]
    }

    /// Prints a step pattern straight into a session clip (the Launchpad Pro
    /// "print to clip" workflow). Notes are written through the clip API, so
    /// nothing needs to be armed and the transport state doesn't matter.
    /// Targets the first empty slot on the track, appending a scene if full.
    func printClip(track: Int, lengthBeats: Float,
                   notes: [(pitch: Int, start: Float, duration: Float, velocity: Int)]) {
        guard clips.indices.contains(track), !notes.isEmpty else { return }
        let t = Int32(track)
        // Print onto Live's highlighted scene; fall back to the first empty
        // slot (or a fresh scene) when no scene is highlighted
        var scene = liveSelectedScene >= 0 && clips[track].indices.contains(liveSelectedScene)
            ? liveSelectedScene
            : (clips[track].firstIndex(where: { !$0.hasClip }) ?? -1)
        if scene == -1 {
            osc.send("/live/song/create_scene", [.int(-1)])
            scene = numScenes
        }
        let s = Int32(scene)
        if clips[track].indices.contains(scene), clips[track][scene].hasClip {
            // Replace whatever occupies the highlighted slot (undoable in Live)
            osc.send("/live/clip_slot/delete_clip", [.int(t), .int(s)])
        }
        osc.send("/live/clip_slot/create_clip", [.int(t), .int(s), .float(lengthBeats)])
        osc.send("/live/clip/set/name", [.int(t), .int(s), .string("iPad Seq")])
        // Chunk the notes so each datagram stays well under the UDP MTU
        for chunkStart in stride(from: 0, to: notes.count, by: 32) {
            var args: [OSCValue] = [.int(t), .int(s)]
            for note in notes[chunkStart..<min(chunkStart + 32, notes.count)] {
                args += [.int(Int32(note.pitch)), .float(note.start),
                         .float(note.duration), .int(Int32(note.velocity)), .int(0)]
            }
            osc.send("/live/clip/add/notes", args)
        }
        osc.send("/live/song/get/num_scenes")
        osc.send("/live/clip_slot/get/has_clip", [.int(t), .int(s)])
    }

    // MARK: - Incoming messages

    private func handle(_ message: OSCMessage) {
        let now = Date()
        lastReplyDate = now
        // Observable property — update at most once a second so chatty reply
        // bursts don't churn every view reading it.
        if lastHeard.map({ now.timeIntervalSince($0) > 1 }) ?? true {
            lastHeard = now
        }
        if !isConnected {
            isConnected = true
            if needsResync {
                needsResync = false
                resync()
            }
        }
        let args = message.args

        switch message.address {
        case "/live/test":
            break
        case "/live/startup":
            // AbletonOSC announces a fresh start (when the script knows our
            // address): everything we subscribed to is gone — resync now.
            resync()
        case "/live/error":
            let text = args.first?.stringValue ?? "unknown error"
            // A pre-can_capture_midi script build reports our probe as an
            // unknown address on every connect — not worth surfacing. Same
            // for return_track_names: the sends row just stays hidden.
            if !text.contains("can_capture_midi") && !text.contains("return_track_names") {
                lastError = text
            }
            // Old script without the vendored fire_length: don't lose the
            // take — refire plainly and stop trying fixed-length until a
            // resync (the script may get updated).
            if text.contains("fire_length") {
                fixedLengthUnsupported = true
                if let pending = pendingFixedLengthFire,
                   Date().timeIntervalSince(pending.at) < 2 {
                    osc.send("/live/clip_slot/fire",
                             [.int(Int32(pending.track)), .int(Int32(pending.scene))])
                }
                pendingFixedLengthFire = nil
            }
            // Old script without the vendored browser search: stop the
            // spinner and let the UI point at the script update.
            if text.contains("browser/search") {
                browserSearchUnsupported = true
                browserSearching = false
            }
        case "/live/song/get/is_playing":
            isPlaying = args.first?.boolValue ?? false
        case "/live/song/get/tempo":
            // Inside the window this is our own set bouncing back; applying it
            // would fight the finger. Same 0.3 s the warp editor uses.
            if Date().timeIntervalSince(tempoSetTime) > 0.3 {
                tempo = args.first?.floatValue ?? tempo
            }
        case "/live/song/get/metronome":
            metronome = args.first?.boolValue ?? false
        case "/live/song/get/record_mode":
            recordMode = args.first?.boolValue ?? false
        case "/live/song/get/loop":
            loop = args.first?.boolValue ?? false
        case "/live/song/get/session_record":
            sessionRecord = args.first?.boolValue ?? false
        case "/live/song/get/count_in_duration":
            countInDuration = args.first?.intValue ?? 0
        case "/live/song/get/punch_in":
            punchIn = args.first?.boolValue ?? false
        case "/live/song/get/punch_out":
            punchOut = args.first?.boolValue ?? false
        case "/live/song/get/arrangement_overdub":
            arrangementOverdub = args.first?.boolValue ?? false
        case "/live/song/get/is_ableton_link_enabled":
            linkEnabled = args.first?.boolValue ?? false
        case "/live/song/get/signature_numerator":
            sigNumerator = args.first?.intValue ?? 4
        case "/live/song/get/signature_denominator":
            sigDenominator = args.first?.intValue ?? 4
        case "/live/song/get/beat":
            // Sent by the beat listener once per beat while playing
            currentBeat = args.first?.intValue ?? currentBeat
        case "/live/song/get/can_capture_midi":
            canCaptureMidi = args.first?.boolValue ?? true
        case "/live/song/get/current_song_time":
            let time = args.first?.floatValue ?? Float(args.first?.intValue ?? 0)
            currentBeat = Int(time)
        case "/live/song/get/loop_start":
            loopStart = args.first?.floatValue ?? Float(args.first?.intValue ?? 0)
        case "/live/song/get/loop_length":
            loopLength = args.first?.floatValue ?? Float(args.first?.intValue ?? 0)
        case "/live/song/get/song_length":
            songLength = args.first?.floatValue ?? Float(args.first?.intValue ?? 0)
        case "/live/song/get/cue_points":
            // Flattened (name, time, name, time, ...) pairs; ids must stay
            // Live's original indices — they're the jump targets.
            var cues: [CuePoint] = []
            var pair = 0
            while pair + 1 < args.count {
                let time = args[pair + 1].floatValue ?? Float(args[pair + 1].intValue ?? 0)
                cues.append(CuePoint(id: cues.count, name: args[pair].stringValue, time: time))
                pair += 2
            }
            // Polled every heartbeat — don't touch state unless it changed.
            // Compare in Live's list order (ids), not display order: a
            // delete + re-add can permute Live's list while the time-sorted
            // projection stays identical, and stale ids would then jump to
            // the wrong locator forever.
            let previous = cuePoints.sorted { $0.id < $1.id }
            if cues.map(\.name) != previous.map(\.name) || cues.map(\.time) != previous.map(\.time) {
                cuePoints = cues.sorted { $0.time < $1.time }
            }
        case "/live/song/get/midi_recording_quantization":
            recordQuantization = args.first?.intValue ?? 0
        case "/live/browser/children":
            handleBrowserChildren(args)
        case "/live/browser/search_result":
            handleBrowserSearchResult(args)
        case "/live/browser/load":
            // A load lands on Live's selected track and replaces its
            // instrument: rack, device chain, and (auto-)name all change.
            // The name listener pushes on its own; re-query the rest now,
            // and once more after Live has had time to finish
            // instantiating a heavy preset.
            guard args.last?.stringValue == "ok" else { return }
            let track = liveSelectedTrack >= 0 ? liveSelectedTrack : selectedTrack
            guard track >= 0 else { return }
            let requery = { [osc] in
                osc.send("/live/track/get/drum_pads", [.int(Int32(track))])
                osc.send("/live/track/get/devices/name", [.int(Int32(track))])
            }
            requery()
            // Literal closure, not the stored one: asyncAfter's parameter is
            // @Sendable in newer SDKs, and only a literal adapts silently.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { requery() }
        case "/live/track/get/devices/name":
            guard let t = args.first?.intValue else { return }
            let names = args.dropFirst().map { $0.stringValue }
            // Every track's first device feeds the pads' instrument label.
            // Equality-guarded: the heartbeat re-polls this, and writing an
            // unchanged value would re-render every reader each 3 s.
            let first = names.first ?? ""
            if instrumentNames[t] != first {
                instrumentNames[t] = first
            }
            // The device panel only follows the app-selected track — and
            // only rebuilds when the chain actually changed, so the periodic
            // resync can't reset a manually chosen device back to slot 0.
            if t == selectedTrack, names != deviceNames {
                deviceNames = names
                if !deviceNames.isEmpty {
                    selectDevice(0)
                }
            }
        case "/live/device/get/parameters/name":
            updateDeviceParams(args) { param, value in param.name = value.stringValue }
        case "/live/device/get/parameters/min":
            updateDeviceParams(args) { param, value in param.min = value.floatValue ?? 0 }
        case "/live/device/get/parameters/max":
            updateDeviceParams(args) { param, value in param.max = value.floatValue ?? 1 }
        case "/live/device/get/parameters/value":
            updateDeviceParams(args) { param, value in param.value = value.floatValue ?? 0 }
        case "/live/song/get/num_scenes":
            numScenes = args.first?.intValue ?? 0
            // The num_tracks reply may have arrived first and built the clip
            // grid with zero rows — rebuild if the scene count changed.
            let sceneCount = min(numScenes, Self.maxScenes)
            if !tracks.isEmpty && (clips.first?.count ?? -1) != sceneCount {
                refreshTracks(count: tracks.count)
            }
        case "/live/song/get/num_tracks":
            let count = args.first?.intValue ?? 0
            if count != tracks.count || resubscribeTracks {
                resubscribeTracks = false
                refreshTracks(count: count)
            }
        case "/live/track/get/name":
            withTrack(args) { $0.name = args[1].stringValue }
        case "/live/track/get/color":
            withTrack(args) { $0.color = Color(liveColor: args[1].intValue ?? 0) }
        case "/live/track/get/volume":
            withTrack(args) { $0.volume = args[1].floatValue ?? 0.85 }
        case "/live/track/get/panning":
            withTrack(args) { $0.pan = args[1].floatValue ?? 0 }
        case "/live/track/get/mute":
            withTrack(args) { $0.mute = args[1].boolValue }
        case "/live/track/get/solo":
            withTrack(args) { $0.solo = args[1].boolValue }
        case "/live/track/get/arm":
            withTrack(args) { $0.arm = args[1].boolValue }
        case "/live/track/get/has_midi_input":
            guard let t = args.first?.intValue, args.count > 1 else { return }
            var r = routing[t] ?? RoutingState()
            r.hasMidiInput = args[1].boolValue
            routing[t] = r
        case "/live/track/get/input_routing_type":
            guard let t = args.first?.intValue, args.count > 1 else { return }
            var r = routing[t] ?? RoutingState()
            r.inputType = args[1].stringValue
            routing[t] = r
        case "/live/track/get/input_routing_channel":
            guard let t = args.first?.intValue, args.count > 1 else { return }
            var r = routing[t] ?? RoutingState()
            r.inputChannel = args[1].stringValue
            routing[t] = r
        case "/live/track/get/current_monitoring_state":
            guard let t = args.first?.intValue, args.count > 1 else { return }
            var r = routing[t] ?? RoutingState()
            r.monitor = args[1].intValue ?? 1
            routing[t] = r
        case "/live/track/get/available_input_routing_types":
            guard let t = args.first?.intValue else { return }
            var r = routing[t] ?? RoutingState()
            r.availableTypes = args.dropFirst().map { $0.stringValue }
            r.detailLoaded = true
            routing[t] = r
        case "/live/track/get/available_input_routing_channels":
            guard let t = args.first?.intValue else { return }
            var r = routing[t] ?? RoutingState()
            r.availableChannels = args.dropFirst().map { $0.stringValue }
            routing[t] = r
        case "/live/track/get/output_routing_type":
            guard let t = args.first?.intValue, args.count > 1 else { return }
            var r = routing[t] ?? RoutingState()
            r.outputType = args[1].stringValue
            routing[t] = r
        case "/live/track/get/output_routing_channel":
            guard let t = args.first?.intValue, args.count > 1 else { return }
            var r = routing[t] ?? RoutingState()
            r.outputChannel = args[1].stringValue
            routing[t] = r
        case "/live/track/get/available_output_routing_types":
            guard let t = args.first?.intValue else { return }
            var r = routing[t] ?? RoutingState()
            r.availableOutTypes = args.dropFirst().map { $0.stringValue }
            r.outDetailLoaded = true
            routing[t] = r
        case "/live/track/get/available_output_routing_channels":
            guard let t = args.first?.intValue else { return }
            var r = routing[t] ?? RoutingState()
            r.availableOutChannels = args.dropFirst().map { $0.stringValue }
            routing[t] = r
        case "/live/song/get/return_track_names":
            returnNames = args.map { $0.stringValue }
            for t in tracks.indices { refreshSends(track: t) }
        case "/live/track/get/send":
            guard args.count >= 3, let t = args[0].intValue,
                  let s = args[1].intValue else { return }
            var sends = sendValues[t] ?? []
            while sends.count <= s { sends.append(0) }
            sends[s] = args[2].floatValue ?? 0
            sendValues[t] = sends
        case "/live/track/get/playing_slot_index":
            withTrack(args) { $0.playingSlotIndex = args[1].intValue ?? -1 }
            // Recording only ever happens in the playing slot: clear stale
            // pulses elsewhere on the track and check the new slot when armed.
            if let t = args.first?.intValue, clips.indices.contains(t) {
                let slot = args.count >= 2 ? (args[1].intValue ?? -1) : -1
                for s in clips[t].indices where s != slot && clips[t][s].isRecording {
                    clips[t][s].isRecording = false
                }
                if slot >= 0, tracks.indices.contains(t), tracks[t].arm {
                    osc.send("/live/clip/get/is_recording", [.int(Int32(t)), .int(Int32(slot))])
                }
            }
        case "/live/clip_slot/get/is_triggered":
            guard args.count >= 3,
                  let t = args[0].intValue, let s = args[1].intValue,
                  clips.indices.contains(t), clips[t].indices.contains(s) else { return }
            clips[t][s].isTriggered = args[2].boolValue
            if !args[2].boolValue {
                // The trigger resolved — into playback, recording (which
                // creates a clip), or a stop. Re-check what's there now.
                osc.send("/live/clip_slot/get/has_clip", [.int(Int32(t)), .int(Int32(s))])
                if tracks.indices.contains(t), tracks[t].arm, clips[t][s].hasClip {
                    // Querying an empty slot makes AbletonOSC traceback; a
                    // brand-new recording's clip arrives via has_clip above.
                    osc.send("/live/clip/get/is_recording", [.int(Int32(t)), .int(Int32(s))])
                }
            }
        case "/live/clip/get/is_recording":
            guard args.count >= 3,
                  let t = args[0].intValue, let s = args[1].intValue,
                  clips.indices.contains(t), clips[t].indices.contains(s) else { return }
            clips[t][s].isRecording = args[2].boolValue
        case "/live/clip/get/is_midi_clip":
            guard args.count >= 3,
                  let t = args[0].intValue, let s = args[1].intValue,
                  clips.indices.contains(t), clips[t].indices.contains(s) else { return }
            clips[t][s].isMidi = args[2].boolValue
        // Warp-editor replies: listener pushes and polled gets arrive on
        // the same addresses; warpReply drops other clips' values and the
        // echo of an edit just made here.
        case "/live/clip/get/warping":
            if let v = warpReply(args, "warping") {
                warpEdit.warping = v.boolValue
                warpEdit.loaded = true
            }
        case "/live/clip/get/warp_mode":
            if let v = warpReply(args, "warp_mode"), let m = v.intValue {
                warpEdit.warpMode = m
            }
        case "/live/clip/get/pitch_coarse":
            if let v = warpReply(args, "pitch_coarse"), let p = v.intValue {
                warpEdit.pitchCoarse = p
            }
        case "/live/clip/get/pitch_fine":
            if let v = warpReply(args, "pitch_fine") {
                warpEdit.pitchFine = v.floatValue ?? Float(v.intValue ?? 0)
            }
        case "/live/clip/get/gain":
            if let v = warpReply(args, "gain") {
                warpEdit.gain = v.floatValue ?? Float(v.intValue ?? 0)
            }
        case "/live/clip/get/gain_display_string":
            if let v = warpReply(args, "gain_display_string") {
                warpEdit.gainLabel = v.stringValue
            }
        case "/live/view/get/selected_track":
            // Initial reply and every change from the listener; -1 means
            // the Master or a return track is selected
            guard let t = args.first?.intValue else { return }
            liveSelectedTrack = t
            if t >= 0 {
                // Re-query so a rack loaded/swapped since the last sweep shows
                // up — and the device chain, for the pads' instrument label
                osc.send("/live/track/get/drum_pads", [.int(Int32(t))])
                osc.send("/live/track/get/devices/name", [.int(Int32(t))])
            }
        case "/live/view/get/selected_scene":
            liveSelectedScene = args.first?.intValue ?? -1
        case "/live/scene/get/name":
            guard args.count >= 2, let s = args[0].intValue,
                  scenes.indices.contains(s) else { return }
            scenes[s].name = args[1].stringValue
        case "/live/scene/get/color":
            guard args.count >= 2, let s = args[0].intValue,
                  scenes.indices.contains(s) else { return }
            let c = args[1].intValue ?? 0
            scenes[s].color = c == 0 ? nil : Color(liveColor: c)
        case "/live/song/save":
            if args.first?.intValue == 0 {
                lastError = "This Live version doesn't support remote save"
            }
        case "/live/track/get/drum_pads":
            // (track, note, name, note, name, ...) — empty when no drum rack
            guard let t = args.first?.intValue else { return }
            var pads: [Int: String] = [:]
            var i = 1
            while i + 1 < args.count {
                if let note = args[i].intValue {
                    pads[note] = args[i + 1].stringValue
                }
                i += 2
            }
            // Equality-guarded for the same reason as devices/name above.
            if drumPadNames[t] != pads {
                drumPadNames[t] = pads
            }
        case "/live/clip_slot/get/has_clip":
            guard args.count >= 3,
                  let t = args[0].intValue, let s = args[1].intValue,
                  clips.indices.contains(t), clips[t].indices.contains(s) else { return }
            clips[t][s].hasClip = args[2].boolValue
            if args[2].boolValue {
                osc.send("/live/clip/get/name", [.int(Int32(t)), .int(Int32(s))])
                osc.send("/live/clip/get/color", [.int(Int32(t)), .int(Int32(s))])
                osc.send("/live/clip/get/is_midi_clip", [.int(Int32(t)), .int(Int32(s))])
                // A clip appearing in an armed track's playing slot is most
                // likely a fresh recording — check, so the cell pulses red.
                if tracks.indices.contains(t), tracks[t].arm, tracks[t].playingSlotIndex == s {
                    osc.send("/live/clip/get/is_recording", [.int(Int32(t)), .int(Int32(s))])
                }
            } else {
                clips[t][s].isTriggered = false
                clips[t][s].isRecording = false
                clips[t][s].isMidi = false
            }
        case "/live/clip/get/name":
            guard args.count >= 3,
                  let t = args[0].intValue, let s = args[1].intValue,
                  clips.indices.contains(t), clips[t].indices.contains(s) else { return }
            clips[t][s].name = args[2].stringValue
        case "/live/clip/get/color":
            guard args.count >= 3,
                  let t = args[0].intValue, let s = args[1].intValue,
                  clips.indices.contains(t), clips[t].indices.contains(s) else { return }
            clips[t][s].color = Color(liveColor: args[2].intValue ?? 0)
        default:
            break
        }
    }

    /// Chunked reply: (path_len, *path, total, offset, then per item:
    /// index, name, isFolder, isLoadable). Chunks for stale paths are dropped.
    private func handleBrowserChildren(_ args: [OSCValue]) {
        guard let pathLen = args.first?.intValue, pathLen >= 0,
              args.count >= pathLen + 3 else { return }
        // 1...pathLen is an invalid range when pathLen == 0 (root folder)
        let path: [Int] = pathLen > 0 ? args[1...pathLen].compactMap { $0.intValue } : []
        guard path == browserPath else { return }
        guard let total = args[pathLen + 1].intValue else { return }
        browserTotal = total

        var i = pathLen + 3
        while i + 3 < args.count {
            guard let index = args[i].intValue,
                  let folder = args[i + 2].intValue,
                  let loadable = args[i + 3].intValue else { break }
            let item = BrowserItem(id: index, name: args[i + 1].stringValue,
                                   isFolder: folder != 0, isLoadable: loadable != 0)
            if !browserItems.contains(where: { $0.id == index }) {
                browserItems.append(item)
            }
            i += 4
        }
        browserItems.sort { $0.id < $1.id }
        if browserItems.count >= total {
            browserLoading = false
        }
    }

    /// Replies are (query, total, offset, truncated, then per item:
    /// pathLen, p0…pn, displayPath, navigable, loadable) — variable-length
    /// entries, chunked like /live/browser/children. displayPath joins the
    /// name chain with the 0x1F unit separator (item names can contain "/").
    private func handleBrowserSearchResult(_ args: [OSCValue]) {
        guard args.count >= 4 else { return }
        // Chunks for an earlier keystroke can land after the query moved
        // on — matching on the echoed query keeps the lists from mixing.
        guard args[0].stringValue == browserSearchQuery else { return }
        guard let total = args[1].intValue,
              let offset = args[2].intValue else { return }
        browserSearchTotal = total
        browserSearchTruncated = (args[3].intValue ?? 0) != 0

        var i = 4
        var index = offset
        while i < args.count {
            guard let pathLen = args[i].intValue, pathLen > 0,
                  i + pathLen + 4 <= args.count else { break }
            let path = args[(i + 1)...(i + pathLen)].compactMap { $0.intValue }
            guard path.count == pathLen,
                  let navigable = args[i + pathLen + 2].intValue,
                  let loadable = args[i + pathLen + 3].intValue else { break }
            let names = args[i + pathLen + 1].stringValue
                .components(separatedBy: "\u{1F}")
            let result = BrowserSearchResult(id: index, path: path, pathNames: names,
                                             isFolder: navigable != 0,
                                             isLoadable: loadable != 0)
            if !browserSearchResults.contains(where: { $0.id == index }) {
                browserSearchResults.append(result)
            }
            index += 1
            i += pathLen + 4
        }
        browserSearchResults.sort { $0.id < $1.id }
        if browserSearchResults.count >= total {
            browserSearching = false
        }
    }

    /// Replies are (track, device, v0, v1, ...) — one value per parameter.
    private func updateDeviceParams(_ args: [OSCValue], _ apply: (inout DeviceParam, OSCValue) -> Void) {
        guard args.count >= 2,
              args[0].intValue == selectedTrack,
              args[1].intValue == selectedDevice else { return }
        let values = Array(args.dropFirst(2))
        while deviceParams.count < values.count {
            deviceParams.append(DeviceParam(id: deviceParams.count))
        }
        for (i, value) in values.enumerated() {
            apply(&deviceParams[i], value)
        }
    }

    private func withTrack(_ args: [OSCValue], _ update: (inout TrackState) -> Void) {
        guard let index = args.first?.intValue, tracks.indices.contains(index), args.count >= 2 else { return }
        update(&tracks[index])
    }
}

extension Color {
    /// Live track/clip colors arrive as 0x00RRGGBB integers.
    init(liveColor: Int) {
        self.init(
            red: Double((liveColor >> 16) & 0xFF) / 255,
            green: Double((liveColor >> 8) & 0xFF) / 255,
            blue: Double(liveColor & 0xFF) / 255
        )
    }
}
