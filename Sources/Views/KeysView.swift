import SwiftUI
import UIKit

/// A chord stored on one of the custom chord pads. Builder-made chords
/// keep their recipe (root/quality/bass/voicing) so editing re-opens the
/// builder where it was left; captured chords only have notes.
struct StoredChord: Codable, Equatable {
    var name: String
    var notes: [Int]
    var rootClass: Int?
    var octave: Int?
    var quality: Int?
    var bassClass: Int?
    var voicing: Int?
}

enum ChordBank {
    static let slots = 16
    private static let key = "chordBank"

    static func load() -> [StoredChord?] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let arr = try? JSONDecoder().decode([StoredChord?].self, from: data) else {
            return Array(repeating: nil, count: slots)
        }
        // Migrate older 8-slot banks by padding with empty pads
        if arr.count < slots {
            return arr + Array(repeating: nil, count: slots - arr.count)
        }
        return Array(arr.prefix(slots))
    }

    static func save(_ chords: [StoredChord?]) {
        if let data = try? JSONEncoder().encode(chords) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    /// Builder qualities: display label, name suffix, semitone intervals.
    static let qualities: [(label: String, suffix: String, intervals: [Int])] = [
        ("Major", "", [0, 4, 7]),
        ("Minor", "m", [0, 3, 7]),
        ("Diminished", "dim", [0, 3, 6]),
        ("Augmented", "aug", [0, 4, 8]),
        ("Sus2", "sus2", [0, 2, 7]),
        ("Sus4", "sus4", [0, 5, 7]),
        ("6", "6", [0, 4, 7, 9]),
        ("Minor 6", "m6", [0, 3, 7, 9]),
        ("Dominant 7", "7", [0, 4, 7, 10]),
        ("Major 7", "maj7", [0, 4, 7, 11]),
        ("Minor 7", "m7", [0, 3, 7, 10]),
        ("9", "9", [0, 4, 7, 10, 14]),
        ("Add 9", "add9", [0, 4, 7, 14]),
        ("Minor 9", "m9", [0, 3, 7, 10, 14]),
    ]

    /// Best-effort chord name: lowest note as root, intervals matched
    /// against the quality table; falls back to "C•4" style.
    static func name(for notes: [Int]) -> String {
        guard let root = notes.min() else { return "—" }
        let rootName = NoteNames.names[root % 12]
        let intervals = Set(notes.map { ($0 - root) % 12 })
        for q in qualities where Set(q.intervals.map { $0 % 12 }) == intervals {
            return rootName + q.suffix
        }
        return "\(rootName)•\(notes.count)"
    }
}

struct KeysView: View {
    @Environment(MIDIEngine.self) private var midi
    @Environment(\.horizontalSizeClass) private var hSizeClass
    @AppStorage("keysOctave") private var octave = 3   // C3 at left edge
    @AppStorage("keysVelocity") private var velocity = 100.0

    @State private var chords: [StoredChord?] = ChordBank.load()
    @State private var editMode = false                 // play = hold-to-sustain, edit = modify pads
    @State private var captureIndex: Int?              // pad currently recording from the keys
    @State private var captureNotes: Set<Int> = []
    @State private var builderTarget: BuilderTarget?
    @State private var placement: (source: Int, isCopy: Bool)?   // move/copy awaiting a destination tap

    struct BuilderTarget: Identifiable { let id: Int }

    // Two octaves of white keys plus the closing C.
    private var baseNote: Int { (octave + 2) * 12 }

    /// True on iPhone widths, which keep the pre-hardware header — the
    /// machined top row needs more width than a compact screen has.
    private var narrow: Bool { hSizeClass == .compact }

    /// Capture / placement / edit hint — same strings and states as ever,
    /// shared by both header layouts.
    @ViewBuilder private var editHint: some View {
        if captureIndex != nil {
            Text("Tap notes, then tap the pad to store")
                .font(.caption)
                .foregroundStyle(Color.wvuGold)
            Spacer()
        } else if let placement {
            Text(placement.isCopy ? "Tap a pad to copy onto" : "Tap a pad to swap with")
                .font(.caption)
                .foregroundStyle(Color.wvuGold)
            Spacer()
        } else if editMode {
            Text("Tap a pad to edit it")
                .font(.caption)
                .foregroundStyle(Color.wvuGold)
            Spacer()
        }
    }

    /// Text-only hint for the compact header (no trailing Spacer — the
    /// two-row layout manages spacing itself).
    @ViewBuilder private var compactHint: some View {
        if captureIndex != nil {
            Text("Tap notes, then the pad").font(.caption).lineLimit(1)
                .minimumScaleFactor(0.8).foregroundStyle(Color.wvuGold)
        } else if let placement {
            Text(placement.isCopy ? "Tap a pad to copy onto" : "Tap a pad to swap")
                .font(.caption).lineLimit(1).minimumScaleFactor(0.8)
                .foregroundStyle(Color.wvuGold)
        } else if editMode {
            Text("Tap a pad to edit").font(.caption).lineLimit(1)
                .minimumScaleFactor(0.8).foregroundStyle(Color.wvuGold)
        }
    }

    /// Compact (iPhone) header in the hardware kit: two rows so the keycaps
    /// and fader don't cram into one line the way the old stock controls did.
    private var compactHeader: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                MicroLabel("Oct")
                Button { if octave > -2 { octave -= 1 } } label: {
                    Image(systemName: "chevron.left")
                        .font(.caption.bold())
                        .frame(width: 34, height: 32)
                        .foregroundStyle(.primary.opacity(0.7))
                        .background(KeycapSurface(corner: 6))
                }
                LEDText("C\(octave)", size: 13, weight: .bold)
                    .frame(width: 44, height: 32)
                    .background(LEDWell(corner: 6))
                // Max 4: the upper manual's closing C must stay ≤ 127
                Button { if octave < 4 { octave += 1 } } label: {
                    Image(systemName: "chevron.right")
                        .font(.caption.bold())
                        .frame(width: 34, height: 32)
                        .foregroundStyle(.primary.opacity(0.7))
                        .background(KeycapSurface(corner: 6))
                }
                MicroLabel("Mode").padding(.leading, 4)
                // play mode sustains while held; edit mode captures/builds
                HardwareToggle(selection: $editMode,
                               options: [(false, "Play"), (true, "Edit")])
                    .helpTap(.keysMode)
                Spacer()
            }
            HStack(spacing: 8) {
                ArpControlCluster(label: "Arp", style: .cycle)
                compactHint
                Spacer()
                MicroLabel("Vel")
                HardwareHFader(value: $velocity)
                    .helpTap(.velocity)
                    .frame(maxWidth: 200)
                LEDText("\(Int(velocity))", size: 13, weight: .bold)
                    .frame(width: 44, height: 32)
                    .background(LEDWell(corner: 6))
            }
        }
    }

    /// Hardware top row: OCTAVE ‹ LED › keycaps, PLAY/EDIT toggle, the
    /// capture/placement hint, and a velocity fader with an LED readout.
    private var hardwareHeader: some View {
        HStack(spacing: 8) {
            MicroLabel("Octave")
            Button { if octave > -2 { octave -= 1 } } label: {
                Image(systemName: "chevron.left")
                    .font(.caption.bold())
                    .frame(width: 34, height: 32)
                    .foregroundStyle(.primary.opacity(0.7))
                    .background(KeycapSurface(corner: 6))
            }
            LEDText("C\(octave)", size: 13, weight: .bold)
                .frame(width: 48, height: 32)
                .background(LEDWell(corner: 6))
            // Max 4: the upper manual's closing C must stay ≤ 127
            Button { if octave < 4 { octave += 1 } } label: {
                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .frame(width: 34, height: 32)
                    .foregroundStyle(.primary.opacity(0.7))
                    .background(KeycapSurface(corner: 6))
            }

            // Chord pads: play mode sustains while held; edit mode
            // captures/builds/clears without accidental playback.
            MicroLabel("Mode")
                .padding(.leading, 8)
            HardwareToggle(selection: $editMode,
                           options: [(false, "Play"), (true, "Edit")])
                    .helpTap(.keysMode)

            MicroLabel("Arp")
                .padding(.leading, 8)
            ArpToggle(style: .cycle)
            ArpRateChip(showsCycleControls: true)

            Spacer()
            editHint

            MicroLabel("Velocity")
            HardwareHFader(value: $velocity)
                    .helpTap(.velocity)
                .frame(maxWidth: 160)
            LEDText("\(Int(velocity))", size: 13, weight: .bold)
                .frame(width: 44, height: 32)
                .background(LEDWell(corner: 6))
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            Group {
                if narrow {
                    compactHeader
                } else {
                    hardwareHeader
                }
            }
            .padding(.horizontal)
            .onChange(of: editMode) { _, editing in
                if !editing {
                    captureIndex = nil
                    captureNotes = []
                    placement = nil
                }
            }

            // Custom chord pads: tap an empty pad, pick notes on the piano,
            // tap it again to store. Hold a stored pad to play; long-press
            // for the Logic-style root/quality builder.
            VStack(spacing: 8) {
                ForEach(0..<2, id: \.self) { row in
                    HStack(spacing: 8) {
                        ForEach(row * 8..<(row + 1) * 8, id: \.self) { i in
                            ChordPad(
                                chord: chords[i],
                                editMode: editMode,
                                capturing: captureIndex == i,
                                placing: placement != nil,
                                isPlacementSource: placement?.source == i,
                                captureCount: captureNotes.count,
                                velocity: UInt8(velocity),
                                onTap: { padTapped(i) },
                                onBuild: { builderTarget = BuilderTarget(id: i) },
                                onRecapture: { startCapture(i) },
                                onMove: { placement = (source: i, isCopy: false) },
                                onCopy: { placement = (source: i, isCopy: true) },
                                onClear: { setChord(nil, at: i) }
                            )
                        }
                    }
                    .frame(height: 52)
                }
            }
            .padding(.horizontal)

            // Two stacked manuals: bottom row starts at C(octave), top row
            // continues two octaves up — 4 octaves reachable at once for
            // wide chord captures. Both sit inside one machined bezel
            // (handoff: panel radius 14, 12pt inner padding); each manual
            // computes its own hit zones, so the bezel changes no touch math.
            VStack(spacing: 6) {
                PianoKeyboard(baseNote: baseNote + 24, velocity: UInt8(velocity),
                              markedNotes: captureNotes, onStrike: keyStruck)
                PianoKeyboard(baseNote: baseNote, velocity: UInt8(velocity),
                              markedNotes: captureNotes, onStrike: keyStruck)
            }
            .padding(12)
            .background(PanelSurface(corner: 14))
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
        }
        .padding(.top, 12)
        .background(Color.clear)
        .onAppear { if octave > 4 { octave = 4 } }   // older saves could sit at 5–6
        .sheet(item: $builderTarget) { target in
            ChordBuilderSheet(
                velocity: UInt8(velocity),
                existing: chords[target.id],
                onSave: { chord in setChord(chord, at: target.id) }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    private func setChord(_ chord: StoredChord?, at index: Int) {
        chords[index] = chord
        ChordBank.save(chords)
        if captureIndex == index {
            captureIndex = nil
            captureNotes = []
        }
    }

    private func startCapture(_ index: Int) {
        captureIndex = index
        captureNotes = []
    }

    private func padTapped(_ index: Int) {
        if let p = placement {
            // Destination tap for a pending move/copy; the source cancels
            if index != p.source {
                if p.isCopy {
                    chords[index] = chords[p.source]
                } else {
                    chords.swapAt(index, p.source)
                }
                ChordBank.save(chords)
            }
            placement = nil
            return
        }
        if captureIndex == index {
            // Second tap stores the capture (or cancels if no notes chosen)
            if !captureNotes.isEmpty {
                let notes = captureNotes.sorted()
                chords[index] = StoredChord(name: ChordBank.name(for: notes), notes: notes)
                ChordBank.save(chords)
            }
            captureIndex = nil
            captureNotes = []
        } else if chords[index] == nil {
            startCapture(index)
        }
    }

    /// While capturing, piano keys toggle membership in the chord.
    private func keyStruck(_ note: Int) {
        guard captureIndex != nil else { return }
        if captureNotes.contains(note) {
            captureNotes.remove(note)
        } else {
            captureNotes.insert(note)
        }
    }

    // Semitone offsets of 15 consecutive white keys starting at C.
    static let whiteOffsets: [Int] = {
        let octavePattern = [0, 2, 4, 5, 7, 9, 11]
        return (0..<15).map { (($0 / 7) * 12) + octavePattern[$0 % 7] }
    }()

    // For a white key at pitch-class N, the black key 1 semitone up (if any).
    static let blackAfterWhite: [Int: Int] = [0: 1, 2: 1, 5: 1, 7: 1, 9: 1]
}

/// Horizontal hardware fader (top-row velocity): inset LED track, accent
/// fill, keycap thumb with a grip line. Drag anywhere on it — the value
/// tracks the finger, stepping by 1 like the slider it replaces.
/// One key's hit zone for the multitouch overlay.
private struct KeyZone: Equatable {
    let note: Int
    let frame: CGRect
    let isBlack: Bool
}

/// One 2-octave keyboard row (15 white keys plus the closing C).
/// Touch handling is a single UIKit multitouch overlay rather than per-key
/// SwiftUI gestures — SwiftUI drops touches under fast or multi-finger
/// playing, UIKit never does. Sliding a finger across keys glisses.
private struct PianoKeyboard: View {
    @Environment(MIDIEngine.self) private var midi
    @Environment(ArpEngine.self) private var arp
    let baseNote: Int
    let velocity: UInt8
    let markedNotes: Set<Int>
    let onStrike: (Int) -> Void

    @State private var pressedNotes: Set<Int> = []
    @State private var noteOnTimes: [Int: Date] = [:]
    /// Notes whose press was routed to the arp — the release must take the
    /// same route, even if the toggle flipped mid-hold (re-reading it at
    /// lift orphaned a direct note-on into a stuck note).
    @State private var arpRouted: Set<Int> = []
    /// Pending minimum-gate noteOffs by note; a re-press (including a fast
    /// trill re-crossing a key edge) must cancel its note's pending off or
    /// the delayed off silences the new press ~80 ms in.
    @State private var pendingOffs: [Int: DispatchWorkItem] = [:]

    var body: some View {
        GeometryReader { geo in
            let whiteWidth = geo.size.width / 15
            let zones = keyZones(whiteWidth: whiteWidth,
                                 blackWidth: whiteWidth * 0.62,
                                 blackHeight: geo.size.height * 0.58,
                                 height: geo.size.height)

            ZStack(alignment: .topLeading) {
                ForEach(zones, id: \.note) { z in
                    KeyView(
                        note: z.note,
                        isBlack: z.isBlack,
                        isPressed: pressedNotes.contains(z.note),
                        isMarked: markedNotes.contains(z.note)
                    )
                    .frame(width: z.frame.width, height: z.frame.height)
                    .offset(x: z.frame.minX, y: z.frame.minY)
                    .zIndex(z.isBlack ? 1 : 0)
                }
                MultitouchOverlay(keys: zones, onDown: down, onUp: up)
                    .zIndex(2)
            }
        }
    }

    private func keyZones(whiteWidth: CGFloat, blackWidth: CGFloat,
                          blackHeight: CGFloat, height: CGFloat) -> [KeyZone] {
        var zones: [KeyZone] = []
        for i in 0..<15 {
            let note = baseNote + KeysView.whiteOffsets[i]
            guard note <= 127 else { continue }
            zones.append(KeyZone(note: note,
                                 frame: CGRect(x: CGFloat(i) * whiteWidth, y: 0,
                                               width: whiteWidth, height: height),
                                 isBlack: false))
        }
        for i in 0..<14 {
            if let blackOffset = KeysView.blackAfterWhite[KeysView.whiteOffsets[i] % 12] {
                let note = baseNote + KeysView.whiteOffsets[i] + blackOffset
                guard note <= 127 else { continue }
                zones.append(KeyZone(note: note,
                                     frame: CGRect(x: CGFloat(i + 1) * whiteWidth - blackWidth / 2,
                                                   y: 0, width: blackWidth, height: blackHeight),
                                     isBlack: true))
            }
        }
        return zones
    }

    private func down(_ note: Int) {
        pendingOffs.removeValue(forKey: note)?.cancel()
        pressedNotes.insert(note)
        noteOnTimes[note] = Date()
        onStrike(note)
        Haptics.key(intensity: CGFloat(velocity) / 127)
        if arp.keysArpOn {
            arpRouted.insert(note)
            arp.noteOn(UInt8(note), velocity: velocity, style: .cycle)
        } else {
            midi.noteOn(UInt8(note), velocity: velocity)
        }
    }

    /// Releases with a minimum 80 ms gate so feather-light taps still give
    /// gated/choked samples something to play. (Arp-routed notes skip the
    /// gate dance — the engine owns their note-offs.)
    private func up(_ note: Int) {
        pressedNotes.remove(note)
        let elapsed = noteOnTimes[note].map { Date().timeIntervalSince($0) } ?? 0
        noteOnTimes[note] = nil
        let n = UInt8(note)
        if arpRouted.remove(note) != nil {
            arp.noteOff(n)
        } else if elapsed < 0.08 {
            let off = DispatchWorkItem { [midi] in midi.noteOff(n) }
            pendingOffs[note] = off
            DispatchQueue.main.asyncAfter(deadline: .now() + (0.08 - elapsed), execute: off)
        } else {
            midi.noteOff(n)
        }
    }
}

/// Immediate touch-down/up reporting for a single pressable surface —
/// UIKit sees the touch the moment the finger lands. Shared by the chord
/// pads here and on the Pads tab.
struct PressOverlay: UIViewRepresentable {
    let onDown: () -> Void
    let onUp: () -> Void
    /// Optional: the first touch's position normalized to the surface
    /// (0,0 top-left … 1,1 bottom-right), delivered just BEFORE `onDown`
    /// so the receiver can use it in the down handler (strike velocity).
    var onDownAt: ((CGPoint) -> Void)? = nil

    func makeUIView(context: Context) -> PressTouchView {
        let view = PressTouchView()
        view.onDown = onDown
        view.onUp = onUp
        view.onDownAt = onDownAt
        return view
    }

    func updateUIView(_ view: PressTouchView, context: Context) {
        view.onDown = onDown
        view.onUp = onUp
        view.onDownAt = onDownAt
    }
}

final class PressTouchView: UIView {
    var onDown: (() -> Void)?
    var onUp: (() -> Void)?
    var onDownAt: ((CGPoint) -> Void)?
    private var activeTouches = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if activeTouches == 0 {
            if let onDownAt, let touch = touches.first,
               bounds.width > 0, bounds.height > 0 {
                let p = touch.location(in: self)
                onDownAt(CGPoint(x: min(max(p.x / bounds.width, 0), 1),
                                 y: min(max(p.y / bounds.height, 0), 1)))
            }
            onDown?()
        }
        activeTouches += touches.count
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        finish(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        finish(touches)
    }

    private func finish(_ touches: Set<UITouch>) {
        activeTouches = max(0, activeTouches - touches.count)
        if activeTouches == 0 { onUp?() }
    }

    // Covers removal from the window (sheet/fullscreen teardown, view
    // destruction) — NOT tab switches: the pager keeps every page mounted,
    // so a lift after switching tabs still delivers touchesEnded here and
    // releases normally.
    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil, activeTouches > 0 {
            activeTouches = 0
            onUp?()
        }
    }
}

private struct MultitouchOverlay: UIViewRepresentable {
    let keys: [KeyZone]
    let onDown: (Int) -> Void
    let onUp: (Int) -> Void

    func makeUIView(context: Context) -> KeyTouchView {
        let view = KeyTouchView()
        view.keys = keys
        view.onDown = onDown
        view.onUp = onUp
        return view
    }

    func updateUIView(_ view: KeyTouchView, context: Context) {
        view.keys = keys
        view.onDown = onDown
        view.onUp = onUp
    }
}

private final class KeyTouchView: UIView {
    var keys: [KeyZone] = []
    var onDown: ((Int) -> Void)?
    var onUp: ((Int) -> Void)?
    private var touchNotes: [UITouch: Int] = [:]

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func note(at point: CGPoint) -> Int? {
        // Black keys sit on top of white keys, so they win the hit test
        if let black = keys.first(where: { $0.isBlack && $0.frame.contains(point) }) {
            return black.note
        }
        return keys.first(where: { !$0.isBlack && $0.frame.contains(point) })?.note
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            if let n = note(at: touch.location(in: self)) {
                touchNotes[touch] = n
                onDown?(n)
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let new = note(at: touch.location(in: self))
            let old = touchNotes[touch]
            guard new != old else { continue }
            if let old { onUp?(old) }
            if let new { onDown?(new) }
            touchNotes[touch] = new
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        release(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        release(touches)
    }

    private func release(_ touches: Set<UITouch>) {
        for touch in touches {
            if let n = touchNotes.removeValue(forKey: touch) {
                onUp?(n)
            }
        }
    }

    // Covers removal from the window (sheet/fullscreen teardown, view
    // destruction) — NOT tab switches: the pager keeps every page mounted,
    // so a lift after switching tabs still delivers touchesEnded here and
    // releases every held key normally.
    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil, !touchNotes.isEmpty {
            for n in touchNotes.values { onUp?(n) }
            touchNotes.removeAll()
        }
    }
}

private struct ChordPad: View {
    @Environment(MIDIEngine.self) private var midi
    @Environment(ArpEngine.self) private var arp
    let chord: StoredChord?
    let editMode: Bool
    let capturing: Bool
    let placing: Bool
    let isPlacementSource: Bool
    let captureCount: Int
    let velocity: UInt8
    let onTap: () -> Void
    let onBuild: () -> Void
    let onRecapture: () -> Void
    let onMove: () -> Void
    let onCopy: () -> Void
    let onClear: () -> Void
    @State private var pressed = false
    @State private var noteOnTime: Date?
    @State private var showActions = false
    /// Whether this press was routed to the arp — the release must take the
    /// same route even if the toggle flipped mid-hold.
    @State private var routedToArp = false
    /// Pending minimum-gate offs; a re-press cancels them (see PianoKeyboard).
    @State private var pendingOff: DispatchWorkItem?

    /// Keycap material normally; the existing gold press fill while held.
    @ViewBuilder private var keycap: some View {
        if pressed {
            RoundedRectangle(cornerRadius: 7)
                .fill(Color.wvuGold)
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .strokeBorder(Color.black.opacity(0.6), lineWidth: 1)
                )
        } else {
            KeycapSurface(corner: 7)
        }
    }

    var body: some View {
        keycap
            .overlay(
                // Edit-flow cues ride on top of the keycap chrome: solid
                // amber while capturing, dashed while placing a move/copy,
                // a faint ring while pads are editable.
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(capturing || isPlacementSource
                                      ? Color.wvuGold
                                      : Color.wvuGold.opacity(editMode ? 0.45 : 0),
                                  style: StrokeStyle(lineWidth: capturing || isPlacementSource ? 2 : 1,
                                                     dash: isPlacementSource ? [4, 3] : []))
            )
            .overlay {
                VStack(spacing: 2) {
                    if capturing {
                        Text("\(captureCount)♪")
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundStyle(Color.wvuGold)
                        Text(captureCount == 0 ? "pick notes" : "tap to save")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    } else if let chord {
                        Text(chord.name)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .foregroundStyle(pressed ? .black : .primary.opacity(0.9))
                        Text("\(chord.notes.count) NOTES")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(pressed ? .black : Color.wvuGold.opacity(0.7))
                    } else {
                        Image(systemName: "plus")
                            .font(.body)
                            .foregroundStyle(.primary.opacity(editMode ? 0.45 : 0.18))
                    }
                }
                .padding(2)
            }
            .overlay(alignment: .topTrailing) {
                if editMode && !capturing {
                    Image(systemName: "pencil")
                        .font(.system(size: 8))
                        .foregroundStyle(Color.wvuGold.opacity(0.7))
                        .padding(3)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // UIKit touch layer: SwiftUI gestures deliver touch-down late,
            // which delayed held chords. No context menu either — a
            // long-press recognizer would swallow holds and kill sustain.
            .overlay(
                PressOverlay(
                    onDown: {
                        pressed = true
                        if !editMode && chord != nil { fire() }
                    },
                    onUp: {
                        if editMode {
                            if capturing || placing {
                                onTap()              // save capture / place move-copy
                            } else {
                                showActions = true
                            }
                        } else if chord != nil {
                            release()
                        }
                        pressed = false
                    }
                )
            )
            .confirmationDialog(chord?.name ?? "Empty pad",
                                isPresented: $showActions,
                                titleVisibility: .visible) {
                Button(chord == nil ? "Record from keys" : "Re-record from keys") { onRecapture() }
                Button(chord == nil ? "Build chord…" : "Edit chord…") { onBuild() }
                if chord != nil {
                    Button("Move / swap…") { onMove() }
                    Button("Copy to…") { onCopy() }
                    Button("Clear pad", role: .destructive) { onClear() }
                }
            }
    }

    private func fire() {
        guard let chord else { return }
        pendingOff?.cancel()
        pendingOff = nil
        Haptics.pad(intensity: CGFloat(velocity) / 127)
        routedToArp = arp.keysArpOn
        if routedToArp {
            // Held chord pads arpeggiate their chord tones
            for n in chord.notes {
                arp.noteOn(UInt8(min(n, 127)), velocity: velocity, style: .cycle)
            }
        } else {
            for n in chord.notes {
                midi.noteOn(UInt8(min(n, 127)), velocity: velocity)
            }
        }
        noteOnTime = Date()
    }

    private func release() {
        guard let chord else { return }
        let elapsed = noteOnTime.map { Date().timeIntervalSince($0) } ?? 0
        noteOnTime = nil
        let notes = chord.notes.map { UInt8(min($0, 127)) }
        if routedToArp {
            for n in notes { arp.noteOff(n) }
        } else if elapsed < 0.08 {
            let off = DispatchWorkItem { [midi] in
                for n in notes { midi.noteOff(n) }
            }
            pendingOff = off
            DispatchQueue.main.asyncAfter(deadline: .now() + (0.08 - elapsed), execute: off)
        } else {
            for n in notes { midi.noteOff(n) }
        }
    }
}

/// Logic-style chord entry: root, octave, quality, bass, voicing.
private struct ChordBuilderSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(MIDIEngine.self) private var midi
    let velocity: UInt8
    let onSave: (StoredChord) -> Void

    @State private var rootClass = 0
    @State private var octave = 3
    @State private var quality = 0
    @State private var bassClass = 0   // slash-chord bass; same as root = plain chord
    @State private var voicing = 0

    static let voicings = ["Close", "Drop 2", "Spread", "Octave"]

    init(velocity: UInt8, existing: StoredChord? = nil,
         onSave: @escaping (StoredChord) -> Void) {
        self.velocity = velocity
        self.onSave = onSave
        guard let existing else { return }
        if let r = existing.rootClass, let o = existing.octave, let q = existing.quality {
            // Builder-made chord: restore the exact recipe
            _rootClass = State(initialValue: r)
            _octave = State(initialValue: o)
            _quality = State(initialValue: max(0, min(q, ChordBank.qualities.count - 1)))
            _bassClass = State(initialValue: existing.bassClass ?? r)
            _voicing = State(initialValue: existing.voicing ?? 0)
        } else if let root = existing.notes.min() {
            // Captured chord: best-effort match from the notes
            _rootClass = State(initialValue: root % 12)
            _octave = State(initialValue: root / 12 - 2)
            _bassClass = State(initialValue: root % 12)
            let intervals = Set(existing.notes.map { ($0 - root) % 12 })
            if let q = ChordBank.qualities.firstIndex(where: {
                Set($0.intervals.map { $0 % 12 }) == intervals
            }) {
                _quality = State(initialValue: q)
            }
        }
    }

    /// Quality intervals re-arranged by the selected voicing.
    private var voicedIntervals: [Int] {
        let base = ChordBank.qualities[quality].intervals
        switch voicing {
        case 1:   // Drop 2: second-highest chord tone dropped an octave
            guard base.count >= 3 else { return base }
            var v = base
            v[v.count - 2] -= 12
            return v.sorted()
        case 2:   // Spread: bass root 8vb + close chord + root and 3rd on top
            let third = base.first(where: { $0 > 0 }) ?? 0
            return ([-12] + base + [12, third + 12]).sorted()
        case 3:   // Octave: the close chord doubled an octave up
            return Array(Set(base + base.map { $0 + 12 })).sorted()
        default:
            return base
        }
    }

    private var notes: [Int] {
        let root = (octave + 2) * 12 + rootClass
        var ns = voicedIntervals.map { root + $0 }
        if bassClass != rootClass, let lowest = ns.min() {
            // Nearest bass-note octave strictly below the lowest voiced note
            let diff = (((lowest % 12) + 12) % 12 - bassClass + 12) % 12
            ns.append(lowest - (diff == 0 ? 12 : diff))
        }
        return Array(Set(ns)).filter { $0 >= 0 && $0 <= 127 }.sorted()
    }

    private var name: String {
        let base = NoteNames.names[rootClass] + ChordBank.qualities[quality].suffix
        return bassClass == rootClass ? base : base + "/" + NoteNames.names[bassClass]
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Root", selection: $rootClass) {
                    ForEach(0..<12, id: \.self) { Text(NoteNames.names[$0]).tag($0) }
                }
                .pickerStyle(.segmented)
                Stepper("Octave: \(NoteNames.names[rootClass])\(octave)", value: $octave, in: -1...6)
                Picker("Chord", selection: $quality) {
                    ForEach(ChordBank.qualities.indices, id: \.self) {
                        Text(ChordBank.qualities[$0].label).tag($0)
                    }
                }
                .pickerStyle(.menu)
                Picker("Bass", selection: $bassClass) {
                    ForEach(0..<12, id: \.self) { Text(NoteNames.names[$0]).tag($0) }
                }
                .pickerStyle(.segmented)
                // The bass row tracks the root until the user picks their own
                .onChange(of: rootClass) { old, new in
                    if bassClass == old { bassClass = new }
                }
                Picker("Voicing", selection: $voicing) {
                    ForEach(Self.voicings.indices, id: \.self) {
                        Text(Self.voicings[$0]).tag($0)
                    }
                }
                .pickerStyle(.segmented)
                Text(notes.map { NoteNames.name($0) }.joined(separator: "  "))
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(.secondary)
                Button {
                    preview()
                } label: {
                    Label("Preview \(name)", systemImage: "play.circle")
                }
            }
            .navigationTitle(name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(StoredChord(name: name, notes: notes,
                                           rootClass: rootClass, octave: octave,
                                           quality: quality, bassClass: bassClass,
                                           voicing: voicing))
                        dismiss()
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func preview() {
        let ns = notes.map { UInt8($0) }
        for n in ns { midi.noteOn(n, velocity: velocity) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            for n in ns { midi.noteOff(n) }
        }
    }
}

/// Purely visual — all touch handling lives in the keyboard's
/// multitouch overlay. The ivory/ebony gradients are intentionally
/// hardcoded (design handoff): piano keys are piano-colored in every theme.
private struct KeyView: View {
    let note: Int
    let isBlack: Bool
    let isPressed: Bool
    var isMarked = false

    private static let ivory = LinearGradient(
        stops: [
            .init(color: Color(hex: 0xD6D8DC), location: 0),
            .init(color: Color(hex: 0xEDEEF0), location: 0.25),
            .init(color: Color(hex: 0xFAFAFB), location: 1),
        ],
        startPoint: .top, endPoint: .bottom)

    private static let ebony = LinearGradient(
        stops: [
            .init(color: Color(hex: 0x2A2C31), location: 0),
            .init(color: Color(hex: 0x101114), location: 0.55),
            .init(color: Color(hex: 0x0A0B0D), location: 1),
        ],
        startPoint: .top, endPoint: .bottom)

    var body: some View {
        if isBlack { blackKey } else { whiteKey }
    }

    private var whiteKey: some View {
        let shape = UnevenRoundedRectangle(bottomLeadingRadius: 4, bottomTrailingRadius: 4)
        return shape
            .fill(Self.ivory)
            .overlay { if let wash { shape.fill(wash) } }
            .overlay(alignment: .trailing) {
                // Machined key separation: a hard right edge, not an outline
                Color.black.opacity(0.4).frame(width: 1)
            }
            .overlay(alignment: .bottom) {
                if note % 12 == 0 {
                    Text(NoteNames.name(note))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.gray)
                        .padding(.bottom, 6)
                }
            }
    }

    private var blackKey: some View {
        let shape = UnevenRoundedRectangle(bottomLeadingRadius: 3, bottomTrailingRadius: 3)
        return shape
            .fill(Self.ebony)
            .overlay { if let wash { shape.fill(wash) } }
            .overlay(alignment: .bottom) {
                // Subtle front face catching the light
                RoundedRectangle(cornerRadius: 1)
                    .fill(Color.white.opacity(0.12))
                    .frame(height: 2)
                    .padding(.horizontal, 2)
                    .padding(.bottom, 2)
            }
            .overlay(shape.strokeBorder(Color.black.opacity(0.7), lineWidth: 1))
            .shadow(color: .black.opacity(0.5), radius: 3, y: 2)
    }

    /// Gold press/capture wash over the key material — the behavior signal
    /// the reskin keeps (pressed = solid, capture-marked = translucent).
    private var wash: Color? {
        if isPressed { return .wvuGold }
        if isMarked { return Color.wvuGold.opacity(isBlack ? 0.55 : 0.45) }
        return nil
    }
}

private extension Color {
    /// Literal hardware colors for the piano keys only — everything else
    /// flows through the wvu* theme tokens.
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}
