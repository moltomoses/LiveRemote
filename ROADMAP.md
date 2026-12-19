<!-- Generated 2026-07-04 from a full-codebase audit (4 parallel reviewers + synthesis).
     Connection resilience (M1 item 1) shipped the same day.
     2026-07-07 session: arpeggiator/note repeat (ArpEngine, all play surfaces),
     32-theme lineup incl. 6 light finishes + light hardware materials + stripe
     token, iPad Command Bridge (arrangement ribbon + two-row transport +
     double-height master module), idle-timer while connected, personal-copy
     scrub in Settings step 2. Quick wins 1-3 below landed 2026-07-07 too.
     NEW #1 UNWRITTEN BLOCKER (not in the tables): AbletonOSC fork
     distribution — a buyer has no way to get the customized script, and
     upstream lacks vendored endpoints (drum_pads, fire_length, quantize,
     multi-client). Needs: hosted release + in-app install guide + version
     handshake. Also still open: zero unit tests before M2's Step-model
     migration; zero accessibility labels; "Live Remote" trademark check.
     2026-07-13 session (design handoff, transport 9b + turn-8 themes):
     ten retro-gear tribute themes -> 42-finish lineup. The 9b locator
     rail was built, then REVERTED same day on Matt's call (landscape row
     two too crowded); the arrangement ribbon strip stayed deleted, so the
     bridge is now just the two control rows. Locator access on the bridge
     = the prev/next keys (hold next for the name list).
     2026-08-02/03 session (PR #1 merged — per-track MIDI channel +
     library-wide browser search — then eight local commits): mixer
     routing controls — the CH chip became a full-width IN routing button
     (port/channel/monitor popover over the fork's input_routing
     endpoints, reads back the channel Live reports) plus an OUT twin and
     send sliders A/B per strip (new /live/song/get/return_track_names
     endpoint); PERFORM tab (7th tab between Mixer and Cmds: track/device
     chips, eight macro encoder dials, assignable X/Y pad — all on the
     existing device-param plumbing, no script changes); selected-track
     badge (LED chip, Live color + name, tap for select-only track menu)
     on Pads/Keys/Seq. Then the sequencer marathon: swing + euclidean
     fills + lane mutate; the [[Bool]] -> SeqStep migration (M2's p-lock
     item, now DONE below) with per-step velocity/chance/nudge/gate,
     hold-a-cell step editor, legacy-save migration; ratchets +
     Elektron-style trig conditions with a momentary FILL key (wide
     layouts); pattern slots A-D with chaining + hold-a-pad wand menus.
     NOTE: the Step-model migration shipped ahead of the unit tests
     flagged above — that debt is still open. Main remaining sequencer
     items: .mid export (M2) and scale lock (M3). -->

# LiveRemote Retail Roadmap

## 1. Codebase readiness summary

The core instrument mechanics are already retail-grade: a warmed, velocity-scaled haptics engine; a drift-free sequencer with absolute-deadline scheduling and 250 ms timestamped lookahead that absorbs Wi-Fi jitter; race-free playback snapshots; print-to-clip; and full mixer/session/browser coverage of Live. Pads rate 4/5 and Transport 4/5 on feel. What is NOT retail-ready falls into three buckets: (a) **first-run experience is nonexistent** — a buyer lands on silent pads with no explanation, setup instructions are static prose that assumes the developer's own Mac ("already installed", default OSC host is Matt's MBP hostname, a SELECT_TRACK debug hook in MixerView), and there is no first-run flag anywhere; (b) **failure/empty states are conflated** — Mixer and Session don't distinguish "not connected" from "empty set", and one hardcoded hint covers two unrelated MIDI failures; (c) **motion and confirmation polish is thin** — three animation sites in the entire app, everything else hard-snaps, and there is no success/error haptic vocabulary at all. The sequencer data model was the main architectural ceiling for feature parity with touchAble/competing step sequencers; the 2026-08-03 `[[Bool]]` -> `SeqStep` migration removed it. Connection resilience is in progress and is assumed to land with M1. Sound feedback is correctly absent — do not add it.

## 2. Roadmap

### M1 — Retail-ready (can be sold without embarrassment)

| Item | Effort | Files |
|---|---|---|
| Connection resilience | in progress | — (already underway; M1 ships only after it lands) |
| First-run onboarding: reactive `SetupPhase` enum (noNetwork → permissionDenied → searchingForMac → dialingMIDI → midiOKOSCSilent → verify → done), `fullScreenCover` gated on `@AppStorage("hasCompletedOnboarding")`, NWPathMonitor, NWBrowser `.waiting`/PolicyDenied handler with Settings deep link, resolved-IP host suggestion ("Use 192.168.x.x"), human verify step ("play a pad, hear it?") | M | new onboarding view (~250 lines), `Sources/Core/MIDIEngine.swift` (:140-160 browser state, :185-231 IP reuse), `Sources/Core/LiveController.swift`, `Sources/LiveRemoteApp.swift` |
| Convert static SetupStep list to state-driven checklist rendering the same `SetupPhase` (spinner/check/warning icons, contextual hints); same enum drives the gear badge | S | `Sources/Views/SettingsView.swift` (:95-137, :86) |
| Graceful empty states: branch on `live.isConnected`, add Connect/Refresh action buttons, add zero-scenes state, surface `lastError` | S | `Sources/Views/MixerView.swift` (:8-13, :168-172), `Sources/Views/SessionView.swift` (:6, :10-15), `Sources/Core/LiveController.swift` (:33, :92) |
| Scrub personal-tool residue: default host = Matt's hostname (LiveController.swift:97), "already installed" copy, SELECT_TRACK debug hook | S | `Sources/Core/LiveController.swift`, `Sources/Views/SettingsView.swift`, `Sources/Views/MixerView.swift` (:56-62) |
| Haptic completeness pass: tempo scrub detents + silent −/+ buttons, `Haptics.success()` (UINotificationFeedbackGenerator) on save + chord store, four silent chevrons, fader unity-crossing tick, pan center detent, undo/redo/insert ticks, ChordPad edit-mode feedback | S | `Sources/Core/Haptics.swift`, `Sources/Views/TransportBar.swift` (:244, :255, :281-292, :577-598), `Sources/Views/PadsView.swift` (:52, :58), `Sources/Views/KeysView.swift` (:92, :99, :229-234, :583-588), `Sources/Views/MixerView.swift` (:84-91, :274-276) |
| Motion pass: animated pad/key release decay (easeOut 0.15), `.contentTransition(.numericText())` on tempo/position, `.symbolEffect(.replace)` on play/save icons, DevicePanel slide-up, selection-ring ease | S/M | `Sources/Views/PadsView.swift` (:254, :305), `Sources/Views/KeysView.swift` (:342-354, :592), `Sources/Views/TransportBar.swift` (:115, :294, :442, :581), `Sources/Views/MixerView.swift` (:45-47, :125-129) |

### M2 — Justifies the price (features touchAble buyers compare against)

| Item | Effort | Files |
|---|---|---|
| ✅ DONE 2026-08-03 — Sequencer per-step parameter locks: shipped as the `SeqStep` migration (velocity/chance/nudge/gate, legacy-save migration, hold-a-cell step editor, dimmed-fill/corner-dot cell encoding), and overshot the spec: ratchets, Elektron-style trig conditions + FILL key, swing/euclidean/mutate, pattern slots A–D with chaining, hold-a-pad wand menus | done | `Sources/Core/SequencerEngine.swift`, `Sources/Views/SequencerView.swift`, `Sources/Views/HelpSystem.swift` |
| MIDI .mid file export: type-0 SMF writer (~100 lines) over existing `exportNotes()`, ShareLink UI; p-locks landed 8-03 and `exportNotes()` already mirrors velocity/gate/nudge, so the writer inherits them for free | S | new SMF writer file, `Sources/Views/SequencerView.swift` (button beside print-to-clip) |
| Mixer snapshots + morph (vol/pan/mute): Codable snapshot of TrackState, interpolation ticker with OSC coalescing (10-15 Hz, skip unchanged, booleans at t=0.5), listener-echo suppression during glide, snapshot strip + morph slider UI | M | new model file, `Sources/Core/LiveController.swift` (:5-15, :422-432), `Sources/Views/MixerView.swift` (:23) |
| Performance mode (UI lock): long-press unlock, gate arm/select/record-header/stop-all while leaving clip/scene fire live | S | `ContentView.swift`, `Sources/Views/MixerView.swift` (:81, :116-118), `Sources/Views/SessionView.swift` (:48-82, :157-167), `Sources/Views/TransportBar.swift` (lock toggle) |
| Stacked-polyphony step visualization: precomputed per-step active-lane summary on engine, stacked dots/bars per cell colored by lane group | S | `Sources/Core/SequencerEngine.swift`, `Sources/Views/SequencerView.swift` (replace `othersActive`) |
| Reuse MPCPadSurface for Keys-tab ChordPad + drum↔chord grid transition + transport tier transitions | S | `Sources/Views/KeysView.swift` (:527-535), `Sources/Views/PadsView.swift` (:116-134), `Sources/Views/TransportBar.swift` (:170-229) |

### M3 — Irresistible (differentiators)

| Item | Effort | Files |
|---|---|---|
| Scale lock + Push-style in-key pad layout: root/scale engine state, `snap(pitch:)`, remap the hardcoded `baseNote + lane` in its three sites, degree labels, dim out-of-key pads | M | `Sources/Core/SequencerEngine.swift`, `Sources/Views/SequencerView.swift` (SeqPadButton), exportNotes path |
| Device-param snapshot morphing: new multi-track fetch/apply plumbing (params currently only fetched for selected track/device) | L | `Sources/Core/LiveController.swift` (:76-85), snapshot model, `Sources/Views/MixerView.swift` |
| Closed-loop MIDI verification: vendored `/live/track/get/input_meter_level` endpoint, poll armed track's input meter during onboarding verify step — eliminates the one undetectable setup failure (Live's Track checkbox) | L | all three AbletonOSC copies (per README sync rule), `Sources/Core/LiveController.swift`, onboarding view |
| Scene names/colors in SessionView (scene rows are currently anonymous play buttons) | M | `Sources/Core/LiveController.swift` (new fetch), `Sources/Views/SessionView.swift` (:123-140) |
| Mini piano-roll pattern overview row (chord lanes expanded to constituent notes) | M | `Sources/Views/SequencerView.swift` |

Sequencing rationale: p-locks landed first (2026-08-03) and delivered the richer Step/lane model scale lock wants, so the main remaining sequencer items are .mid export (M2) and scale lock (M3), both of which now slot in cleanly; stacked-viz stays additive/zero-risk and can go anywhere; onboarding closed-loop verification waits for M3 because the human-confirm step covers it acceptably at launch.

## 3. Top 3 quick wins (one session each)

1. **Tempo cluster de-deadening** — selection tick per integer BPM in the drag gesture (TransportBar.swift:586-593), ticks on the −/+ buttons (:577, :598), `.contentTransition(.numericText())` on tempo (:581) and position (:442), `.symbolEffect(.replace)` on play/stop (:115) and save (:294). The tempo control is the app's most-touched dead zone; this single session moves Transport from 4/5 toward 5/5.
2. **Confirmation vocabulary + silent-control sweep** — add `Haptics.success()` to `Sources/Core/Haptics.swift`, fire on save-set (TransportBar.swift:288) and chord-store (KeysView.swift:232); tick the four silent chevrons (PadsView.swift:52, 58; KeysView.swift:92, 99) and the fader unity crossing (MixerView.swift:274-276, compare old/new against 0.85). Fixes the two worst "did that work?" moments plus the drawn-but-unfeelable unity marker.
3. **Animated release decay** — wrap `pressed = false` in `withAnimation(.easeOut(duration: 0.15))` at PadsView.swift:254 and :305, KeysView.swift:592, and piano-key release at KeysView.swift:342-354. Four line-sites; converts every strike on the app's core surfaces from a zero-duration snap into a decay, the single largest per-line feel upgrade available.
