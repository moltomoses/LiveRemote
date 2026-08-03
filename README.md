# Live Remote

A personal iPhone/iPad remote for Ableton Live — drum pads, piano keys, session
(clip) launching, mixer, and transport. Like Logic Pro Remote, but for Live.

## How it works

- **Pads & Keys** send MIDI over Apple Network MIDI (built into iOS/macOS).
  Ableton sees the device as a normal MIDI keyboard ("Network Session 1").
  Each mixer strip's CH chip designates a MIDI channel for its track: while
  that track is selected, pads/keys/sequencer/arp — and any forwarded
  hardware controller — send on that channel (set the track's MIDI From to
  the matching channel in Live). No designation = app controls send on
  channel 1 and hardware input passes through on the controller's own
  channel.
- **Transport / Mixer / Session** talk to the [AbletonOSC](https://github.com/ideoforms/AbletonOSC)
  Remote Script over Wi-Fi (UDP ports 11000/11001), with two-way state sync
  (track names, colors, volumes, play state, tempo, clips).

## One-time Mac setup

AbletonOSC is installed in THREE places — the copy Live actually loads is
**inside the app bundle**:

1. `/Applications/Ableton Live 12 Beta.app/Contents/App-Resources/MIDI Remote Scripts/AbletonOSC` ← loaded by Live
2. `/Volumes/Samsung990 New/Ableton/Remote Scripts/AbletonOSC` (User Library copy, NOT loaded)
3. `ThirdParty/AbletonOSC` in this repo (reference copy)
4. `../LiveRemote-AbletonOSC/AbletonOSC` — the PUBLIC distribution repo
   (github.com/moltomoses/LiveRemote-AbletonOSC), what customers download.
   After changing the script, copy the updated files there too, commit, push,
   and bump the tag (v1.0.0, v1.0.1, …).

Keep all four in sync when editing. The vendored copy diverges from upstream:
`browser.py` adds `/live/browser/search` (case-insensitive name search across
the whole library — a breadth-first walk bounded by results/nodes/depth and a
1.5 s wall-clock budget, replying in `/live/browser/search_result` chunks),
`track.py` adds `/live/track/get/drum_pads` (drum rack sample names),
`handler.py` fixes a reload bug (a listener-clear KeyError used to abort
`/live/api/reload` halfway, leaving the OSC server with no handlers until the
control surface was re-selected in Settings → Link/Tempo/MIDI), `clip.py`
adds `/live/clip/quantize [t, s, grid, amount]` (explicit int/float casts,
skips unwarped audio clips), and `clip_slot.py` adds
`/live/clip_slot/fire_length [t, s, beats]` (Live 11+ fixed-length
recording) and fixes a logger call that spammed formatting tracebacks into
Live's Log.txt on every clip_slot request. `osc_server.py` adds
multi-client support: listener pushes broadcast to every IP that has sent
a packet within 12s (upstream pushed only to the most recent sender, so
an iPad and iPhone running together fought over updates). After editing
the bundle copy, delete its `__pycache__` dirs and send `/live/api/reload`
— EXCEPT for `osc_server.py`/`manager.py` changes, which need the control
surface re-selected (or Live restarted): reload refreshes modules but
never reconstructs the running OSCServer instance.

1. **Network MIDI:** open **Audio MIDI Setup** → Window → Show MIDI Studio →
   Network (globe icon). Under Sessions click **+**, check **Enable**, and set
   *Who may connect to me* to **Anyone**. (The app auto-connects after this.)
2. **Ableton Live** (restart it if it was open): Settings → Link/Tempo/MIDI →
   set a **Control Surface** slot to **AbletonOSC**. In MIDI Ports, enable
   **Track** for the *Network Session 1* input.
3. Open the app, go to **Setup** — both the Live connection dot and the MIDI
   session should light up. The host field starts empty — enter the Mac's
   hostname (System Settings → General → Sharing, e.g. `MyMac.local`) or IP.

## Building

```sh
export DEVELOPER_DIR=/Applications/Xcode-beta.app/Contents/Developer  # always Xcode beta
xcodegen generate    # after adding/removing files
xcodebuild -project LiveRemote.xcodeproj -scheme LiveRemote \
  -destination 'generic/platform=iOS' -allowProvisioningUpdates build
xcrun devicectl device install app --device <udid> <path-to-LiveRemote.app>
```

`DEVELOPER_DIR` is required: `xcode-select` points at CommandLineTools, which
has no `devicectl` or iOS SDK. Signing: team 3ZHHJ4SZGT (paid), automatic —
development profiles last a year.

## Connection resilience

The app assumes the link to Live can die at any moment and heals itself:
a 3s heartbeat marks the connection lost after 8s of silence (pulsing
orange gear badge + a "Reconnecting" pill over synced content), rebuilds
the UDP sockets every 3rd silent tick (re-resolving the hostname), and on
the first reply after an outage re-subscribes every `start_listen` and
re-fetches all state — AbletonOSC restarts forget all listeners, and
per-track listeners need re-subscribing even when the track count didn't
change. Because a script restart faster than the 8s timeout is invisible
(its `/live/startup` only goes to localhost), a full resync also runs
every ~30s of healthy connection and on every return to foreground; it's
idempotent and `refreshTracks` preserves unchanged state, so it never
flickers. Setup and the empty states diagnose failures by combining
socket state with MIDI-session state — "Mac unreachable" vs "Mac fine
but AbletonOSC not answering" (the post-Live-update control-surface
reset) get different fix-it hints.

## Testing without Ableton

`Tools/mock_abletonosc.py` (also at `/tmp/mock_abletonosc.py`) mimics
AbletonOSC's replies (transport state, beat clock, cue points, fake
tracks) using the vendored `pythonosc`. If real Live is running with AbletonOSC loaded,
the mock can't bind port 11000 — but a simulator pointed at `127.0.0.1`
(`xcrun simctl spawn <sim> defaults write com.moses.LiveRemote liveHost
127.0.0.1`) then talks to the real Live, which is usually better. Only ONE
app instance can receive replies at a time: simulators share the Mac's network
stack, so whichever binds listen port 11001 first gets the data — terminate
the app on other simulators. Launch into a specific tab with
`SIMCTL_CHILD_START_TAB=<0-4> xcrun simctl launch ...`; other env toggles:
`SHOW_BROWSER=1` (library sheet), `SHOW_HELP=1` (transport help mode on).

## Transport bar width tiers

The bar measures its own width (size classes can't tell iPhone-landscape from
iPad) and shows: **<640pt** play/stop-all/record/metronome/loop + tempo +
tap/browser/gear (Capture MIDI + overdub live in the record hold-menu; the
connection dot is a badge on the gear). **≥640pt** adds Capture MIDI, the
bars.beats position readout (tap = return to start), QNT/C-IN, undo/redo,
insert track, save. **≥980pt** adds punch in/out and locator prev/next (hold
next for the named-locator menu + add/delete at playhead). The tempo cluster
is screen-centered via overlay whenever both side clusters fit their halves,
and falls back inline (never colliding) when they don't.
