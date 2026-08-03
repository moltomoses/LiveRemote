import SwiftUI
import UIKit

@main
struct LiveRemoteApp: App {
    @State private var live = LiveController()
    @State private var midi = MIDIEngine()
    @State private var seq = SequencerEngine()
    @State private var arp = ArpEngine()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(live)
                .environment(midi)
                .environment(seq)
                .environment(arp)
                .onAppear {
                    seq.midi = midi
                    seq.tempo = { [weak live = live] in live?.tempo ?? 120 }
                    arp.midi = midi
                    arp.tempo = { [weak live = live] in live?.tempo ?? 120 }
                    // Scale/root/in-key changes retune the sequencer's
                    // lane→note mapping on the clock queue.
                    ScaleStore.shared.onChange = { seq.refreshScale() }
                }
        }
        .onChange(of: live.resolvedSelectedTrack, initial: true) { _, track in
            // The engine follows the selected track so mixer-designated
            // MIDI channels apply to everything the app sends.
            midi.activeTrack = track
        }
        .onChange(of: live.isConnected || !midi.connectedHosts.isEmpty, initial: true) { _, connected in
            // A remote on a stand is watched, not touched — the idle timer
            // would dim and lock mid-set, tearing down the MIDI/OSC link.
            // Keep the screen awake only while something is connected, so
            // an idle app away from the Mac still sleeps normally. (The
            // flag is foreground-only; iOS ignores it once backgrounded.)
            UIApplication.shared.isIdleTimerDisabled = connected
        }
        .onChange(of: scenePhase) { _, phase in
            // Heartbeats were suspended and listener pushes dropped while
            // backgrounded — judge staleness and re-pull state right away.
            if phase == .active {
                live.appBecameActive()
                midi.refreshConnections()
            } else if phase == .background {
                // iOS suspends the process shortly after this, killing any
                // queued note-offs while Live keeps the notes ringing —
                // stop the local sequencer and silence everything now.
                // (.background only: .inactive also fires for Control
                // Center pulls, which must not cut a performance. Live's
                // own transport is deliberately left running.)
                seq.stop()
                arp.releaseAll()
                midi.panic()
            }
        }
    }
}

