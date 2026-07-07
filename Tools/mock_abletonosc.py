#!/usr/bin/env python3
"""Mock AbletonOSC server so LiveRemote can be tested without Ableton.

Binds UDP 11000 and replies to the sender on 11001, mimicking the subset of
AbletonOSC the app talks to. While "playing" it emits a beat message per beat
like the real script's beat listener. See LiveRemote/README.md ("Testing
without Ableton").
"""
import socket
import sys
import threading
import time

sys.path.insert(0, "/Volumes/Samsung990 New/Claude Code Projects 990/LiveRemote/ThirdParty/AbletonOSC")
from pythonosc.osc_message import OscMessage
from pythonosc.osc_message_builder import OscMessageBuilder

state = {
    "tempo": 128.0,
    "is_playing": True,
    "metronome": True,
    "record_mode": False,
    "loop": True,
    "count_in_duration": 1,
    "midi_recording_quantization": 5,
    "session_record": False,
    "punch_in": True,
    "punch_out": False,
    "arrangement_overdub": False,
    "signature_numerator": 4,
    "signature_denominator": 4,
    "num_tracks": 4,
    "num_scenes": 8,
    "beat": 32,   # bar 9 in 4/4
}
TRACKS = [("Drums", 0xFF5500), ("Bass", 0x00AAFF), ("Keys", 0xFFD700), ("Vox", 0x22CC88)]
CUES = [("Intro", 0.0), ("Verse", 16.0), ("Chorus", 48.0), ("Drop", 96.0)]
# (name, color-or-None) — mixed on purpose: named+colored, named-only, blank.
SCENES = [("Intro", 0xFF5500), ("Verse", None), ("Chorus", 0xFFD700), ("Bridge", None),
          ("Drop", 0x00AAFF), ("", None), ("Outro", 0x22CC88), ("", None)]

sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
sock.bind(("0.0.0.0", 11000))
clients = set()


def reply(addr, path, args):
    b = OscMessageBuilder(path)
    for a in args:
        b.add_arg(a)
    sock.sendto(b.build().dgram, (addr[0], 11001))


def beat_clock():
    while True:
        time.sleep(60.0 / state["tempo"])
        if state["is_playing"]:
            state["beat"] += 1
            for c in list(clients):
                reply(c, "/live/song/get/beat", [int(state["beat"])])


threading.Thread(target=beat_clock, daemon=True).start()
print("mock AbletonOSC listening on :11000")

while True:
    dgram, addr = sock.recvfrom(65536)
    clients.add(addr)
    try:
        msg = OscMessage(dgram)
    except Exception:
        continue
    a, p = msg.address, list(msg.params)

    if a == "/live/test":
        reply(addr, "/live/test", ["ok"])
    elif a == "/live/song/get/current_song_time":
        reply(addr, a, [float(state["beat"])])
    elif a == "/live/song/get/cue_points":
        flat = [x for pair in CUES for x in pair]
        reply(addr, a, flat)
    elif a == "/live/song/get/num_tracks":
        reply(addr, a, [state["num_tracks"]])
    elif a == "/live/song/get/num_scenes":
        reply(addr, a, [state["num_scenes"]])
    elif a.startswith("/live/song/get/"):
        key = a.rsplit("/", 1)[1]
        if key in state:
            v = state[key]
            reply(addr, a, [float(v) if isinstance(v, float) else int(v)])
    elif a.startswith("/live/song/set/"):
        key = a.rsplit("/", 1)[1]
        if key in state and p:
            cur = state[key]
            state[key] = type(cur)(p[0]) if not isinstance(cur, bool) else bool(p[0])
    elif a == "/live/song/start_playing":
        state["is_playing"] = True
        reply(addr, "/live/song/get/is_playing", [1])
    elif a == "/live/song/stop_playing":
        state["is_playing"] = False
        reply(addr, "/live/song/get/is_playing", [0])
    elif a == "/live/track/get/name" and p:
        reply(addr, a, [p[0], TRACKS[p[0] % len(TRACKS)][0]])
    elif a == "/live/track/get/color" and p:
        reply(addr, a, [p[0], TRACKS[p[0] % len(TRACKS)][1]])
    elif a == "/live/track/get/volume" and p:
        reply(addr, a, [p[0], 0.85])
    elif a == "/live/track/get/panning" and p:
        reply(addr, a, [p[0], 0.0])
    elif a in ("/live/track/get/mute", "/live/track/get/solo",
               "/live/track/get/arm") and p:
        reply(addr, a, [p[0], 0])
    elif a == "/live/track/get/playing_slot_index" and p:
        reply(addr, a, [p[0], -1])
    elif a == "/live/track/get/drum_pads" and p:
        reply(addr, a, [p[0]])
    elif a == "/live/clip_slot/get/has_clip" and len(p) >= 2:
        reply(addr, a, [p[0], p[1], 0])
    elif a == "/live/scene/get/name" and p:
        reply(addr, a, [p[0], SCENES[p[0] % len(SCENES)][0]])
    elif a == "/live/scene/get/color" and p:
        c = SCENES[p[0] % len(SCENES)][1]
        reply(addr, a, [p[0], c if c is not None else 0])
    elif a == "/live/view/get/selected_track":
        reply(addr, a, [0])
    elif a == "/live/view/get/selected_scene":
        reply(addr, a, [0])
