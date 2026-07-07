import UIKit

/// Thin wrapper around UIKit's feedback generators for the app's touch
/// surfaces — pads, keys, clip launches, transport, mixer. A touch MIDI
/// controller with no haptics feels lifeless; a short Taptic pulse on every
/// hit makes the glass read as a physical pad or key.
///
/// Generators are kept "prepared" so the Taptic Engine stays warm and a hit
/// fires with no perceptible lag. Every call is expected on the main thread
/// (UIKit touch handlers / SwiftUI actions), which is how
/// `UIFeedbackGenerator` must be used.
enum Haptics {
    /// User toggle, on by default. Flipped from Settings.
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "hapticsEnabled") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "hapticsEnabled") }
    }

    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let selection = UISelectionFeedbackGenerator()

    /// Warm the Taptic Engine ahead of a burst of hits — call when a
    /// playing surface (Pads/Keys/Seq) appears so the first strike is sharp.
    static func warmUp() {
        guard enabled else { return }
        rigid.prepare(); light.prepare(); medium.prepare(); selection.prepare()
    }

    /// A drum-pad / chord-pad strike — firm and percussive. Intensity tracks
    /// note velocity so a harder hit kicks back harder.
    static func pad(intensity: CGFloat = 0.85) {
        guard enabled else { return }
        rigid.impactOccurred(intensity: clamp(intensity))
        rigid.prepare()
    }

    /// A piano key, and each key crossed in a glissando — lighter than a pad.
    static func key(intensity: CGFloat = 0.7) {
        guard enabled else { return }
        light.impactOccurred(intensity: clamp(intensity))
        light.prepare()
    }

    /// Firing a clip or scene — a definite, satisfying launch.
    static func launch() {
        guard enabled else { return }
        medium.impactOccurred()
        medium.prepare()
    }

    /// A discrete control change: transport button, mixer toggle, step
    /// painted, track selected, tempo tapped.
    static func tick() {
        guard enabled else { return }
        selection.selectionChanged()
        selection.prepare()
    }

    private static func clamp(_ v: CGFloat) -> CGFloat { max(0.3, min(v, 1)) }
}
