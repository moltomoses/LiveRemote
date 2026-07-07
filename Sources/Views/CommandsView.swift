import SwiftUI

/// Every Live command the key-command grid can trigger. Raw values are the
/// persistence format — renaming one silently clears it from saved layouts,
/// so treat them as frozen.
enum KeyCommand: String, CaseIterable, Identifiable, Codable {
    // Transport
    case playStop, continuePlay, stopAllClips, jumpToStart, jumpBack1Bar,
         jumpFwd1Bar, prevCue, nextCue, addCue, tapTempo, tempoDown1,
         tempoUp1, metronome, loopToggle, linkToggle, seqPlayStop
    // Recording
    case record, sessionRecord, captureMidi, punchIn, punchOut,
         arrangementOverdub, recordQuantize, cycleCountIn, reEnableAutomation
    // Scenes & Tracks
    case createScene, duplicateScene, fireSelectedScene,
         createMidiTrack, createAudioTrack, createReturnTrack,
         duplicateSelectedTrack, armSelected, muteSelected, soloSelected,
         stopSelected
    // Edit & Set
    case undo, redo, saveSet, backToArrangement, panic

    var id: String { rawValue }

    enum Category: CaseIterable {
        case transport, recording, scenesTracks, editSet

        var title: String {
            switch self {
            case .transport: "Transport"
            case .recording: "Recording"
            case .scenesTracks: "Scenes & Tracks"
            case .editSet: "Edit & Set"
            }
        }

        var tint: Color {
            switch self {
            case .transport: .green
            case .recording: .red
            case .scenesTracks: .wvuGold
            case .editSet: .blue
            }
        }
    }

    var category: Category {
        switch self {
        case .playStop, .continuePlay, .stopAllClips, .jumpToStart,
             .jumpBack1Bar, .jumpFwd1Bar, .prevCue, .nextCue, .addCue,
             .tapTempo, .tempoDown1, .tempoUp1, .metronome, .loopToggle,
             .linkToggle, .seqPlayStop:
            .transport
        case .record, .sessionRecord, .captureMidi, .punchIn, .punchOut,
             .arrangementOverdub, .recordQuantize, .cycleCountIn,
             .reEnableAutomation:
            .recording
        case .createScene, .duplicateScene, .fireSelectedScene,
             .createMidiTrack, .createAudioTrack, .createReturnTrack,
             .duplicateSelectedTrack, .armSelected, .muteSelected,
             .soloSelected, .stopSelected:
            .scenesTracks
        case .undo, .redo, .saveSet, .backToArrangement, .panic:
            .editSet
        }
    }

    /// Short keycap engraving.
    var label: String {
        switch self {
        case .playStop: "PLAY"
        case .continuePlay: "CONTINUE"
        case .stopAllClips: "STOP ALL"
        case .jumpToStart: "TO START"
        case .jumpBack1Bar: "−1 BAR"
        case .jumpFwd1Bar: "+1 BAR"
        case .prevCue: "PREV CUE"
        case .nextCue: "NEXT CUE"
        case .addCue: "SET CUE"
        case .tapTempo: "TAP"
        case .tempoDown1: "BPM −"
        case .tempoUp1: "BPM +"
        case .metronome: "CLICK"
        case .loopToggle: "LOOP"
        case .linkToggle: "LINK"
        case .seqPlayStop: "SEQ RUN"
        case .record: "REC"
        case .sessionRecord: "SESS REC"
        case .captureMidi: "CAPTURE"
        case .punchIn: "PUNCH IN"
        case .punchOut: "PUNCH OUT"
        case .arrangementOverdub: "OVERDUB"
        case .recordQuantize: "REC QNT"
        case .cycleCountIn: "COUNT-IN"
        case .reEnableAutomation: "RE-EN AUTO"
        case .createScene: "+SCENE"
        case .duplicateScene: "DUP SCENE"
        case .fireSelectedScene: "FIRE SCENE"
        case .createMidiTrack: "+MIDI TRK"
        case .createAudioTrack: "+AUDIO TRK"
        case .createReturnTrack: "+RETURN"
        case .duplicateSelectedTrack: "DUP TRACK"
        case .armSelected: "ARM SEL"
        case .muteSelected: "MUTE SEL"
        case .soloSelected: "SOLO SEL"
        case .stopSelected: "STOP SEL"
        case .undo: "UNDO"
        case .redo: "REDO"
        case .saveSet: "SAVE"
        case .backToArrangement: "BACK ARR"
        case .panic: "PANIC"
        }
    }

    /// Full name for the assignment menus.
    var menuName: String {
        switch self {
        case .playStop: "Play / Stop"
        case .continuePlay: "Continue from Stop Point"
        case .stopAllClips: "Stop All Clips"
        case .jumpToStart: "Jump to Start"
        case .jumpBack1Bar: "Back One Bar"
        case .jumpFwd1Bar: "Forward One Bar"
        case .prevCue: "Previous Locator"
        case .nextCue: "Next Locator"
        case .addCue: "Set / Delete Locator"
        case .tapTempo: "Tap Tempo"
        case .tempoDown1: "Tempo −1 BPM"
        case .tempoUp1: "Tempo +1 BPM"
        case .metronome: "Metronome"
        case .loopToggle: "Arrangement Loop"
        case .linkToggle: "Ableton Link"
        case .seqPlayStop: "Step Sequencer Run"
        case .record: "Arrangement Record"
        case .sessionRecord: "Session Record"
        case .captureMidi: "Capture MIDI"
        case .punchIn: "Punch In"
        case .punchOut: "Punch Out"
        case .arrangementOverdub: "Arrangement Overdub"
        case .recordQuantize: "Record Quantize"
        case .cycleCountIn: "Cycle Count-In (0/1/2/4)"
        case .reEnableAutomation: "Re-Enable Automation"
        case .createScene: "New Scene"
        case .duplicateScene: "Duplicate Selected Scene"
        case .fireSelectedScene: "Fire Selected Scene"
        case .createMidiTrack: "New MIDI Track"
        case .createAudioTrack: "New Audio Track"
        case .createReturnTrack: "New Return Track"
        case .duplicateSelectedTrack: "Duplicate Selected Track"
        case .armSelected: "Arm Selected Track"
        case .muteSelected: "Mute Selected Track"
        case .soloSelected: "Solo Selected Track"
        case .stopSelected: "Stop Selected Track"
        case .undo: "Undo"
        case .redo: "Redo"
        case .saveSet: "Save Set"
        case .backToArrangement: "Back to Arrangement"
        case .panic: "MIDI Panic"
        }
    }

    var icon: String {
        switch self {
        case .playStop: "playpause.fill"
        case .continuePlay: "play.fill"
        case .stopAllClips: "stop.fill"
        case .jumpToStart: "backward.end.fill"
        case .jumpBack1Bar: "gobackward.minus"
        case .jumpFwd1Bar: "goforward.plus"
        case .prevCue: "backward.frame.fill"
        case .nextCue: "forward.frame.fill"
        case .addCue: "flag"
        case .tapTempo: "hand.tap"
        case .tempoDown1: "minus.circle"
        case .tempoUp1: "plus.circle"
        case .metronome: "metronome"
        case .loopToggle: "repeat"
        case .linkToggle: "link"
        case .seqPlayStop: "square.grid.4x3.fill"
        case .record: "record.circle"
        case .sessionRecord: "smallcircle.filled.circle"
        case .captureMidi: "tray.and.arrow.down.fill"
        case .punchIn: "arrow.right.to.line"
        case .punchOut: "arrow.left.to.line"
        case .arrangementOverdub: "recordingtape"
        case .recordQuantize: "square.grid.3x3"
        case .cycleCountIn: "timer"
        case .reEnableAutomation: "arrow.triangle.2.circlepath"
        case .createScene: "plus.rectangle"
        case .duplicateScene: "plus.square.on.square"
        case .fireSelectedScene: "play.square"
        case .createMidiTrack: "pianokeys"
        case .createAudioTrack: "waveform"
        case .createReturnTrack: "arrow.uturn.right.square"
        case .duplicateSelectedTrack: "square.on.square"
        case .armSelected: "record.circle.fill"
        case .muteSelected: "speaker.slash.fill"
        case .soloSelected: "headphones"
        case .stopSelected: "square.fill"
        case .undo: "arrow.uturn.backward"
        case .redo: "arrow.uturn.forward"
        case .saveSet: "square.and.arrow.down"
        case .backToArrangement: "arrow.left.square"
        case .panic: "exclamationmark.octagon"
        }
    }

    /// Toggle state to light the keycap LED; nil = momentary command.
    @MainActor
    func isActive(live: LiveController, seq: SequencerEngine) -> Bool? {
        switch self {
        case .playStop: live.isPlaying
        case .metronome: live.metronome
        case .loopToggle: live.loop
        case .linkToggle: live.linkEnabled
        case .seqPlayStop: seq.isPlaying
        case .record: live.recordMode
        case .sessionRecord: live.sessionRecord
        case .punchIn: live.punchIn
        case .punchOut: live.punchOut
        case .arrangementOverdub: live.arrangementOverdub
        case .recordQuantize: live.recordQuantization != 0
        case .cycleCountIn: live.countInDuration != 0
        case .armSelected: selectedTrackState(live)?.arm
        case .muteSelected: selectedTrackState(live)?.mute
        case .soloSelected: selectedTrackState(live)?.solo
        default: nil
        }
    }

    @MainActor
    private func selectedTrackState(_ live: LiveController) -> TrackState? {
        let t = live.resolvedSelectedTrack
        return live.tracks.indices.contains(t) ? live.tracks[t] : nil
    }

    @MainActor
    func perform(live: LiveController, midi: MIDIEngine, seq: SequencerEngine) {
        switch self {
        case .playStop: live.isPlaying ? live.stop() : live.play()
        case .continuePlay: live.continuePlaying()
        case .stopAllClips:
            // Same trio as the transport's Stop All: session clips, the
            // local sequencer, and anything still ringing.
            live.stopAllClips()
            seq.stop()
            midi.panic()
        case .jumpToStart: live.jumpToStart()
        case .jumpBack1Bar: live.jumpBy(bars: -1)
        case .jumpFwd1Bar: live.jumpBy(bars: 1)
        case .prevCue: live.prevCue()
        case .nextCue: live.nextCue()
        case .addCue: live.toggleCueAtPlayhead()
        case .tapTempo: live.tapTempo()
        case .tempoDown1: live.setTempo(live.tempo - 1)
        case .tempoUp1: live.setTempo(live.tempo + 1)
        case .metronome: live.toggleMetronome()
        case .loopToggle: live.toggleLoop()
        case .linkToggle: live.toggleLink()
        case .seqPlayStop: seq.togglePlayback()
        case .record: live.toggleRecord()
        case .sessionRecord: live.toggleSessionRecord()
        case .captureMidi: live.captureMidi()
        case .punchIn: live.togglePunchIn()
        case .punchOut: live.togglePunchOut()
        case .arrangementOverdub: live.toggleArrangementOverdub()
        case .recordQuantize: live.toggleRecordQuantize()
        case .cycleCountIn: live.cycleCountIn()
        case .reEnableAutomation: live.reEnableAutomation()
        case .createScene: live.createScene()
        case .duplicateScene: live.duplicateSelectedScene()
        case .fireSelectedScene: live.fireSelectedScene()
        case .createMidiTrack: live.createMidiTrack()
        case .createAudioTrack: live.createAudioTrack()
        case .createReturnTrack: live.createReturnTrack()
        case .duplicateSelectedTrack: live.duplicateSelectedTrack()
        case .armSelected: performOnSelected(live) { live.toggleArm(track: $0) }
        case .muteSelected: performOnSelected(live) { live.toggleMute(track: $0) }
        case .soloSelected: performOnSelected(live) { live.toggleSolo(track: $0) }
        case .stopSelected: performOnSelected(live) { live.stopTrack($0) }
        case .undo: live.undo()
        case .redo: live.redo()
        case .saveSet: live.saveSet()
        case .backToArrangement: live.backToArrangement()
        case .panic: midi.panic()
        }
    }

    @MainActor
    private func performOnSelected(_ live: LiveController, _ action: (Int) -> Void) {
        let t = live.resolvedSelectedTrack
        guard live.tracks.indices.contains(t) else { return }
        action(t)
    }
}

/// Bank layout persistence: six named banks of 24 keys each, saved as raw
/// values ("" = empty) so unknown commands from older/newer builds degrade
/// to empty slots instead of crashing the decode. Migrates the v1
/// single-rack layout ("commandGridSlots") into the first bank.
enum CommandGridStore {
    static let bankCount = 6
    static let slotCount = 24
    private static let banksKey = "commandGridBanks"
    private static let namesKey = "commandGridBankNames"
    private static let legacyKey = "commandGridSlots"

    static let defaultNames = ["PERFORM", "EDIT", "ARRANGE",
                               "BANK 4", "BANK 5", "BANK 6"]

    private static let performDefaults: [KeyCommand?] = [
        .playStop, .record, .sessionRecord, .captureMidi,
        .tapTempo, .metronome, .loopToggle, .stopAllClips,
        .seqPlayStop, .fireSelectedScene, .armSelected, .panic,
    ]
    private static let editDefaults: [KeyCommand?] = [
        .undo, .redo, .saveSet, .recordQuantize,
        .cycleCountIn, .reEnableAutomation, .createScene, .duplicateScene,
        .createMidiTrack, .createAudioTrack, .duplicateSelectedTrack, .createReturnTrack,
    ]
    private static let arrangeDefaults: [KeyCommand?] = [
        .jumpToStart, .jumpBack1Bar, .jumpFwd1Bar, .prevCue,
        .nextCue, .addCue, .punchIn, .punchOut,
        .arrangementOverdub, .tempoDown1, .tempoUp1, .linkToggle,
    ]

    private static func padded(_ slots: [KeyCommand?]) -> [KeyCommand?] {
        var s = slots
        if s.count < slotCount { s += Array(repeating: nil, count: slotCount - s.count) }
        return Array(s.prefix(slotCount))
    }

    static var defaultBanks: [[KeyCommand?]] {
        [padded(performDefaults), padded(editDefaults), padded(arrangeDefaults),
         padded([]), padded([]), padded([])]
    }

    static func load() -> (banks: [[KeyCommand?]], names: [String]) {
        var banks: [[KeyCommand?]]
        if let raw = UserDefaults.standard.array(forKey: banksKey) as? [[String]] {
            banks = raw.map { padded($0.map { KeyCommand(rawValue: $0) }) }
        } else if let legacy = UserDefaults.standard.array(forKey: legacyKey) as? [String] {
            // v1 layout becomes the PERFORM bank; the new prefilled banks
            // ride along so the upgrade shows what banks are for.
            banks = defaultBanks
            banks[0] = padded(legacy.map { KeyCommand(rawValue: $0) })
        } else {
            banks = defaultBanks
        }
        if banks.count < bankCount {
            banks += Array(repeating: padded([]), count: bankCount - banks.count)
        }
        banks = Array(banks.prefix(bankCount))

        var names = (UserDefaults.standard.array(forKey: namesKey) as? [String])
            ?? defaultNames
        if names.count < bankCount {
            names += defaultNames.suffix(bankCount - names.count)
        }
        names = Array(names.prefix(bankCount))
        return (banks, names)
    }

    static func save(banks: [[KeyCommand?]], names: [String]) {
        UserDefaults.standard.set(banks.map { $0.map { $0?.rawValue ?? "" } },
                                  forKey: banksKey)
        UserDefaults.standard.set(names, forKey: namesKey)
    }
}

/// Logic Remote-style key commands: six named banks of assignable hardware
/// keys for the Live commands you reach for mid-take. Tap fires; hold a key
/// to reassign; hold a bank pill to rename or clear it.
struct CommandsView: View {
    @Environment(LiveController.self) private var live
    @Environment(MIDIEngine.self) private var midi
    @Environment(SequencerEngine.self) private var seq
    @State private var banks: [[KeyCommand?]]
    @State private var names: [String]
    @AppStorage("commandGridActiveBank") private var activeBank = 0
    @State private var renameIndex = 0
    @State private var renameDraft = ""
    @State private var renamePresented = false

    init() {
        let stored = CommandGridStore.load()
        _banks = State(initialValue: stored.banks)
        _names = State(initialValue: stored.names)
    }

    private var bank: Int { min(max(activeBank, 0), CommandGridStore.bankCount - 1) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                MicroLabel("Key Commands")
                bankStrip
                Spacer()
                // Whole hint or no hint — a truncated "HOLD A KEY TO REA…"
                // reads worse than nothing on iPhone widths.
                ViewThatFits(in: .horizontal) {
                    Text("HOLD A KEY TO REASSIGN")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(1)
                        .foregroundStyle(.secondary.opacity(0.7))
                        .lineLimit(1)
                        .fixedSize()
                    Color.clear.frame(width: 0, height: 0)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 10)
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 240),
                                             spacing: 10)],
                          spacing: 10) {
                    ForEach(0..<CommandGridStore.slotCount, id: \.self) { i in
                        if let cmd = banks[bank][i] {
                            commandKey(cmd, at: i)
                        } else {
                            emptyKey(at: i)
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 16)
                .helpTap(.cmdsGrid)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .alert("Rename Bank", isPresented: $renamePresented) {
            TextField("Bank name", text: $renameDraft)
            Button("Save") {
                let trimmed = renameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    names[renameIndex] = trimmed
                    CommandGridStore.save(banks: banks, names: names)
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    /// Bank selector, same hardware grammar as Session's track-ctrl strip:
    /// pills in an LED well, the active one a raised keycap. Scrolls on
    /// narrow widths instead of squashing.
    private var bankStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(0..<CommandGridStore.bankCount, id: \.self) { b in
                    let isOn = bank == b
                    Button {
                        Haptics.tick()
                        activeBank = b
                    } label: {
                        Text(names[b].uppercased())
                            .font(.system(size: 10, weight: .bold))
                            .tracking(0.8)
                            .lineLimit(1)
                            // Fixed-light ink: the strip sits in an LED well,
                            // which stays near-black in light themes — .primary
                            // (black there) would vanish on it.
                            .foregroundStyle(isOn ? Color.wvuGold : Color.wvuDimInk.opacity(0.55))
                            .padding(.horizontal, 10)
                            .frame(height: 26)
                            .background {
                                if isOn { KeycapSurface(active: true, corner: 5) }
                            }
                    }
                    .contextMenu {
                        Button {
                            renameIndex = b
                            renameDraft = names[b]
                            renamePresented = true
                        } label: {
                            Label("Rename Bank…", systemImage: "pencil")
                        }
                        Button(role: .destructive) {
                            banks[b] = Array(repeating: nil,
                                             count: CommandGridStore.slotCount)
                            CommandGridStore.save(banks: banks, names: names)
                        } label: {
                            Label("Clear Bank", systemImage: "trash")
                        }
                    }
                }
            }
            .padding(2)
        }
        .background(LEDWell(corner: 7))
        .fixedSize(horizontal: false, vertical: true)
        .helpTap(.cmdsBanks)
    }

    private func commandKey(_ cmd: KeyCommand, at index: Int) -> some View {
        let active = cmd.isActive(live: live, seq: seq)
        let isOn = active == true
        let tint = cmd.category.tint
        return Button {
            Haptics.tick()
            cmd.perform(live: live, midi: midi, seq: seq)
        } label: {
            VStack(spacing: 7) {
                Image(systemName: cmd.icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(isOn ? tint : Color.primary.opacity(0.75))
                Text(cmd.label)
                    .font(.system(size: 11, weight: .bold))
                    .tracking(0.8)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .foregroundStyle(isOn ? tint : Color.primary.opacity(0.75))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 76)
            .background(KeycapSurface(active: isOn, corner: 9))
            .overlay {
                if isOn {
                    RoundedRectangle(cornerRadius: 9)
                        .fill(tint.opacity(0.14))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9)
                                .strokeBorder(tint.opacity(0.55), lineWidth: 1.5)
                        )
                }
            }
            .overlay(alignment: .topTrailing) {
                // Toggle commands carry a state LED; momentary ones don't.
                if let active {
                    Circle()
                        .fill(active ? tint : tint.opacity(0.25))
                        .frame(width: 6, height: 6)
                        .shadow(color: active ? tint.opacity(0.9) : .clear, radius: 3)
                        .padding(8)
                }
            }
        }
        .buttonStyle(PressFeedbackStyle())
        .contextMenu { assignmentMenu(for: index) }
    }

    /// Empty slot: tapping opens the catalog directly — no hidden long-press
    /// needed to build out the rack the first time.
    private func emptyKey(at index: Int) -> some View {
        Menu {
            assignmentMenu(for: index)
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.secondary.opacity(0.5))
                .frame(maxWidth: .infinity)
                .frame(height: 76)
                .background(
                    RoundedRectangle(cornerRadius: 9)
                        .strokeBorder(Color.primary.opacity(0.15),
                                      style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                )
        }
    }

    @ViewBuilder
    private func assignmentMenu(for index: Int) -> some View {
        ForEach(KeyCommand.Category.allCases, id: \.title) { category in
            Menu(category.title) {
                ForEach(KeyCommand.allCases.filter { $0.category == category }) { cmd in
                    Button {
                        banks[bank][index] = cmd
                        CommandGridStore.save(banks: banks, names: names)
                    } label: {
                        Label(cmd.menuName, systemImage: cmd.icon)
                    }
                }
            }
        }
        if banks[bank][index] != nil {
            Divider()
            Button(role: .destructive) {
                banks[bank][index] = nil
                CommandGridStore.save(banks: banks, names: names)
            } label: {
                Label("Clear Key", systemImage: "trash")
            }
        }
    }
}
