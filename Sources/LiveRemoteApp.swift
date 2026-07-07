import SwiftUI

@main
struct LiveRemoteApp: App {
    @State private var live = LiveController()
    @State private var midi = MIDIEngine()
    @State private var seq = SequencerEngine()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(live)
                .environment(midi)
                .environment(seq)
                .onAppear {
                    seq.midi = midi
                    seq.tempo = { [weak live = live] in live?.tempo ?? 120 }
                }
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
                midi.panic()
            }
        }
    }
}

