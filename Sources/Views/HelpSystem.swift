import SwiftUI
import Observation

/// App-wide help mode: the transport's ? key turns it on, and any control
/// carrying `.helpTap` describes itself in the transport banner instead of
/// acting. Shared (like ThemeStore) so tab content participates, not just
/// the transport row.
@Observable
@MainActor
final class HelpSystem {
    static let shared = HelpSystem()

    var active = ProcessInfo.processInfo.environment["SHOW_HELP"] == "1"
    var topic: HelpInfo?

    func toggle() {
        active.toggle()
        topic = nil
    }

    private init() {}
}

extension View {
    /// In help mode, a tap on this control shows `info` in the help banner
    /// instead of performing the control's action.
    @MainActor
    func helpTap(_ info: HelpInfo) -> some View {
        overlay {
            if HelpSystem.shared.active {
                Button {
                    Haptics.tick()
                    HelpSystem.shared.topic = info
                } label: {
                    Color.clear.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct HelpInfo: Equatable {
    let title: String
    let tap: String
    var hold: String?

    // MARK: Transport

    static let play = HelpInfo(title: "Play / Stop",
                               tap: "Starts or stops Live's transport.",
                               hold: "Hold: continue from where you stopped, or return to the start.")
    static let stopAll = HelpInfo(title: "Stop All / Panic",
                                  tap: "Stops all session clips and the app's sequencer, and silences any stuck notes.")
    static let record = HelpInfo(title: "Arrangement Record",
                                 tap: "Toggles recording into Live's arrangement.",
                                 hold: "Hold: record quantization, arrangement overdub, and Capture MIDI.")
    static let capture = HelpInfo(title: "Capture MIDI",
                                  tap: "Pulls the notes you just played into a clip — even though you weren't recording.")
    static let metronome = HelpInfo(title: "Metronome",
                                    tap: "Toggles Live's click.",
                                    hold: "Hold: count-in length.")
    static let loop = HelpInfo(title: "Arrangement Loop",
                               tap: "Toggles Live's arrangement loop.")
    static let punchIn = HelpInfo(title: "Punch In",
                                  tap: "Recording starts only once the playhead enters the loop region.")
    static let punchOut = HelpInfo(title: "Punch Out",
                                   tap: "Recording stops when the playhead leaves the loop region.")
    static let position = HelpInfo(title: "Song Position",
                                   tap: "The playhead as bar.beat. Tap to return to the start of the song.")
    static let cuePrev = HelpInfo(title: "Previous Locator",
                                  tap: "Jumps to the previous locator in the arrangement.")
    static let cueNext = HelpInfo(title: "Next Locator",
                                  tap: "Jumps to the next locator in the arrangement.",
                                  hold: "Hold: jump to a locator by name, or add/delete one at the playhead.")
    static let quantize = HelpInfo(title: "Record Quantise · Count-In",
                                   tap: "QNT: notes snap to the grid as you record — tap to toggle on (green) or off (red). C-IN: how many bars the metronome counts in before recording.",
                                   hold: "Hold: choose the quantise grid or the count-in length.")
    static let undo = HelpInfo(title: "Undo",
                               tap: "Undoes in Live — or the sequencer pattern while on the Seq tab (gold).")
    static let redo = HelpInfo(title: "Redo",
                               tap: "Redoes in Live — or the sequencer pattern while on the Seq tab (gold).")
    static let insert = HelpInfo(title: "Insert Track",
                                 tap: "Adds a MIDI track to the end of the set.",
                                 hold: "Hold: insert an audio track instead.")
    static let save = HelpInfo(title: "Save Set",
                               tap: "Saves the Live set on the Mac.")
    static let tempo = HelpInfo(title: "Tempo",
                                tap: "− / + nudge by 1 BPM. Drag the number to scrub, tap it to type a BPM.",
                                hold: "Hold − / + to run the tempo up or down, speeding up as you hold.")
    static let tapTempo = HelpInfo(title: "Tap Tempo",
                                   tap: "Tap along in time — the spacing of your taps sets Live's tempo.")
    static let browser = HelpInfo(title: "Library Browser",
                                  tap: "Browse Live's sounds and load them onto the selected track.")
    static let setup = HelpInfo(title: "Setup",
                                tap: "Connection settings. The dot shows the Live link: green = connected.")

    // MARK: Pads

    static let padsGrid = HelpInfo(title: "Pads",
                                   tap: "Velocity-sensitive pads playing the selected track. Names come from the track's drum rack when it has one.",
                                   hold: "In Chords mode, tap an empty pad to start capturing — play notes on the Keys tab, then tap the pad again to store the chord.")
    static let padsMode = HelpInfo(title: "Drums / Chords",
                                   tap: "Drums plays single notes. Chords plays your stored chord bank — one pad per chord.")
    static let padsBank = HelpInfo(title: "Pad Bank",
                                   tap: "Steps the pads up or down through the note range. The readout shows the current span.")
    static let padsCount = HelpInfo(title: "16 / 32 Pads",
                                    tap: "One bank of 16, or two stacked banks of 32.")
    static let velocity = HelpInfo(title: "Velocity",
                                   tap: "How hard notes play (1–127). In Drums mode it's remembered per pad — the last-hit pad is the one you're editing.")

    // MARK: Keys

    static let keysOctave = HelpInfo(title: "Octave",
                                     tap: "Shifts both keyboard manuals up or down an octave.")
    static let keysMode = HelpInfo(title: "Play / Edit",
                                   tap: "Play sounds notes as you touch keys. Edit is silent — use it to pick chord notes without triggering Live.")
    static let keysChordPads = HelpInfo(title: "Chord Pads",
                                        tap: "Tap to play a stored chord. Tap an empty slot to capture one from the keyboard.",
                                        hold: "Hold a pad to record, build, edit, move, copy, or clear it.")
    static let keysChordLearn = HelpInfo(title: "Chord MIDI Learn",
                                         tap: "Binds chord pads to keys on your controller. Tap a pad, then strike the key that should fire it — that key plays the whole chord and stops sending its own note. It moves on to the next filled pad automatically. Clear the bindings in Settings.")

    // MARK: Sequencer

    static let seqPlay = HelpInfo(title: "Run",
                                  tap: "Starts and stops the step sequencer. It plays the selected track directly — Live's transport doesn't need to be running.")
    static let seqSteps = HelpInfo(title: "Pattern Length",
                                   tap: "16, 32, or 64 steps — 1, 2, or 4 bars of sixteenths.")
    static let seqDuplicate = HelpInfo(title: "Duplicate Pattern",
                                       tap: "Doubles the pattern length and copies the existing steps into the new half.")
    static let seqPrint = HelpInfo(title: "Print to Clip",
                                   tap: "Writes the pattern into a session clip on the selected track, step locks included — ratchets print as their sub-hits. Chance and condition steps print at 100%, every step, one pass: the clip is deterministic; the dice and the FILL key live in playback.",
                                   hold: "Hold: pick the target track, or share the pattern as a .mid file — works even without Live connected, at the current tempo.")
    static let seqGate = HelpInfo(title: "Gate & Swing",
                                  tap: "How long each step's note holds on this lane — from a 50 ms stab to 4 beats. Swing below it is global: it delays every odd 16th, from subtle shuffle to full triplet, in playback and printed clips alike.")
    static let seqFills = HelpInfo(title: "Fills",
                                   tap: "Stamps a rhythm onto the selected lane — hats, claves, breaks, euclidean spreads, random fills. Custom fill dials any pulse: every N steps, shifted off the beat by any amount, applied live as you dial — the whole dialing session is one undo. Mutate flips a few steps at the chosen strength to evolve the groove; every preset fill or mutate is one undo.")
    static let seqClear = HelpInfo(title: "Clear",
                                   tap: "Clears the selected lane, or the whole pattern.")
    static let seqGrid = HelpInfo(title: "Step Grid",
                                  tap: "Tap a cell to toggle a step; drag to paint a run; hold a cell to open its step editor — per-step velocity, chance, nudge, gate, ratchet, and trig condition. A top-corner dot means other lanes also hit that step; a bottom-corner dot marks per-step locks, and a dimmed step fires by chance.")
    static let seqPatterns = HelpInfo(title: "Patterns",
                                      tap: "Four pattern slots — tap to switch what you're editing (and hearing, when no chain runs). Gold fill = sounding now; gold outline = editing; a dim letter means the slot is still empty. The link key builds a chain: patterns play in order, switch at boundaries, and loop.",
                                      hold: "Hold a slot to copy it over another — good for chaining, where B starts as a copy of A and you vary it from there. The destination's pattern is replaced and you land on it, ready to edit; undo brings it back.")
    static let seqFill = HelpInfo(title: "Fill",
                                  tap: "Hold it down: steps conditioned on FILL play, ¬FILL steps drop out. Wire a busy variation onto FILL steps and lean on this key for turnarounds.")
    static let seqPads = HelpInfo(title: "Lane Picker",
                                  tap: "Chooses which drum note (or chord) the step grid edits — same banks as the Pads tab.",
                                  hold: "Hold a pad: the wand menu for that instrument — fills, grooves, euclidean, mutate — without switching lanes first.")

    // MARK: Session

    static let sessionRec = HelpInfo(title: "Session Record",
                                     tap: "Records into session clip slots on every armed track — the Launchpad-style record.")
    static let sessionBackArr = HelpInfo(title: "Back to Arrangement",
                                         tap: "Hands playback back to the arrangement after session clips have taken over.")
    static let sessionFixed = HelpInfo(title: "Fixed Length",
                                       tap: "New recordings stop and loop themselves after the set bar count.",
                                       hold: "Hold: choose 1–8 bars.")
    static let sessionTrackCtrl = HelpInfo(title: "Track Controls",
                                           tap: "What the button row under the grid does: stop clip, arm, mute, or solo each track.")
    static let sessionGrid = HelpInfo(title: "Clip Grid",
                                      tap: "Tap a clip to launch it. Empty slot on an armed track (tinted red): records into it. Empty slot on an unarmed track: stops that track. The right column fires whole scenes.",
                                      hold: "Hold a clip for select / duplicate / double loop / quantise / delete.")

    // MARK: Mixer

    static let mixerPan = HelpInfo(title: "Pan",
                                   tap: "Drag the thumb to pan the track. Double-tap to snap back to center.")
    static let mixerFader = HelpInfo(title: "Volume",
                                     tap: "Drag to set track volume. Double-tap to snap to unity — the marked line.")
    static let mixerMidiChannel = HelpInfo(title: "Input Routing",
                                           tap: "Live's MIDI From for this track, set right from the iPad: tap to pick the input port, channel, and monitor state. Picking a channel also routes the app's keys, pads, sequencer and any hardware controller to it while the track is selected, so the app and Live always match. ALL means the track hears every channel. On audio tracks this is Audio From.")
    static let mixerOutRouting = HelpInfo(title: "Output Routing",
                                          tap: "Where this track's output goes — Live's Audio To / MIDI To. Tap to pick the destination and channel: Main, external out, or another track's input. Destinations like Main have no channel chooser, same as Live.")
    static let mixerSends = HelpInfo(title: "Sends",
                                     tap: "Send levels into the return tracks — A is the first return, B the second. Drag to set, double-tap to zero.")
    static let mixerMSA = HelpInfo(title: "Mute · Solo · Arm",
                                   tap: "Per-track toggles, mirrored live from Live.")
    static let mixerDevices = HelpInfo(title: "Devices",
                                       tap: "The selected track's device chain. Tap a device to edit its parameters.")

    static let trackBadge = HelpInfo(title: "Selected Track",
                                     tap: "The track everything on this tab plays into — Live's selection, mirrored. Tap to switch tracks without leaving the tab.")

    static let padsScale = HelpInfo(title: "Scale Lock",
                                    tap: "Pick a root and scale: out-of-scale pads dim and roots get a gold dot. In-Key Layout goes further, Push-style — every pad becomes a scale degree, so nothing you play is ever wrong. The Seq lanes and printed clips follow the same mapping; changing root or scale retunes melodic patterns live.")

    // MARK: Perform

    static let performTracks = HelpInfo(title: "Perform Target",
                                        tap: "Pick the track whose device the dials and X/Y pad drive. Slice a loop to a Drum Rack in Live and its track here becomes a slicer performance page.")
    static let performDials = HelpInfo(title: "Macro Dials",
                                       tap: "The selected device's first eight parameters — a rack's Macro knobs. Drag up or down like an encoder; the arc mirrors Live.")
    static let performXY = HelpInfo(title: "X/Y Pad",
                                    tap: "One finger, two macros: X drives one, Y the other — assign each in the menus above. A surface Live itself doesn't have.")

    // MARK: Commands

    static let cmdsBanks = HelpInfo(title: "Banks",
                                    tap: "Six layouts of command keys. Tap a pill to switch.",
                                    hold: "Hold a pill to rename or clear that bank.")
    static let cmdsGrid = HelpInfo(title: "Command Keys",
                                   tap: "Each key fires a Live command; toggles carry a state LED.",
                                   hold: "Hold a key to reassign it; tap an empty key to assign one.")
}
