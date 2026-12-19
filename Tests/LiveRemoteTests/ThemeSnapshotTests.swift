import SnapshotTesting
import SwiftUI
import XCTest

@testable import LiveRemote

/// Renders one board of the shared hardware components per palette and
/// compares it to the reference image in `__Snapshots__/`.
///
/// A failure means a palette or a shared component now draws differently.
/// If the change was intended, re-record: delete the stale PNG (or the whole
/// `__Snapshots__/ThemeSnapshotTests` folder) and run the tests once — a
/// missing reference is written and reported as a failure that first run,
/// then passes from the second run on. Record and run on an iPhone
/// simulator: the comparison is skipped on iPad.
@MainActor
final class ThemeSnapshotTests: XCTestCase {
    private var savedTheme: ThemePalette!

    override func setUp() async throws {
        // ThemeStore persists every assignment; put the user's pick back
        // afterwards so a test run never changes the simulator's theme.
        savedTheme = ThemeStore.shared.current
    }

    override func tearDown() async throws {
        ThemeStore.shared.current = savedTheme
    }

    func testEveryPaletteRendersTheHardwareBoard() throws {
        // The references were recorded on a 3x iPhone simulator. The board
        // is drawn in the key window at the screen's own scale and only
        // then captured at 1x, so a 2x screen (every iPad) antialiases
        // edges and text differently: 96–99% of pixels match there, under
        // the 99% bar, on all 30 palettes. Skip rather than fail.
        try XCTSkipUnless(UIScreen.main.scale == 3,
                          "Theme references match 3x iPhone simulators only; "
                          + "this screen is \(UIScreen.main.scale)x.")
        for palette in ThemePalette.all {
            ThemeStore.shared.current = palette
            assertSnapshot(
                of: ThemeBoard()
                    .environment(\.colorScheme, palette.isLight ? .light : .dark),
                as: .image(
                    drawHierarchyInKeyWindow: true,
                    // Loose enough to absorb blur/antialiasing drift between
                    // simulators, tight enough to catch a changed token.
                    precision: 0.99,
                    perceptualPrecision: 0.98,
                    layout: .fixed(width: ThemeBoard.size.width,
                                   height: ThemeBoard.size.height),
                    traits: Self.traits),
                named: palette.id)
        }
    }

    /// Fixed 1x sRGB, so one reference serves every 3x iPhone simulator
    /// (2x screens render differently — see the skip above). Deliberately
    /// small: the brushed grain barely compresses, and
    /// the default capture (device scale, 16-bit Display P3) came to 37 MB
    /// for the set against ~2.5 MB this way. 1x still catches a changed
    /// colour, border, glow or layout; it will not catch sub-point detail.
    private static let traits = UITraitCollection { mutable in
        mutable.displayScale = 1
        mutable.displayGamut = .SRGB
    }

    func testPaletteIDsAreUnique() {
        // The id is the persistence key (`appTheme`) and the picker identity.
        let ids = ThemePalette.all.map(\.id)
        XCTAssertEqual(ids.count, Set(ids).count,
                       "Duplicate palette ids: \(ids.filter { id in ids.filter { $0 == id }.count > 1 })")
    }

    func testUnknownThemeFallsBackToTitaniumBrushed() {
        XCTAssertEqual(ThemePalette.named(nil), .titaniumBrushed)
        XCTAssertEqual(ThemePalette.named("no such theme"), .titaniumBrushed)
    }
}

/// The components every tab shares, on the app background, at fixed sizes.
private struct ThemeBoard: View {
    static let size = CGSize(width: 360, height: 232)

    var body: some View {
        ZStack {
            WVUBackground(tab: 0)
            VStack(alignment: .leading, spacing: 12) {
                MicroLabel("Pads")
                HStack(spacing: 10) {
                    MPCPadSurface()
                    MPCPadSurface(selected: true)
                    MPCPadSurface(pressed: true)
                }
                .frame(height: 64)

                HStack(spacing: 10) {
                    VStack(spacing: 2) {
                        LEDText("120.00", size: 18, glow: true)
                        LEDCaption("BPM")
                    }
                    .frame(width: 96, height: 44)
                    .background(LEDWell())

                    VStack(spacing: 2) {
                        LEDText("1.1.1", size: 18, dim: true)
                        LEDCaption("Pos")
                    }
                    .frame(width: 96, height: 44)
                    .background(LEDWell())

                    Text("TAP")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color.wvuGold)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(KeycapSurface(active: true))
                }

                HStack(spacing: 12) {
                    MicroLabel("Level")
                    ZStack(alignment: .leading) {
                        LEDTrack(level: 0.62)
                        KeycapThumb(width: 22, height: 26)
                            .offset(x: 130)
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 44)
                .background(PanelSurface(shadowed: false))
            }
            .padding(16)
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }
}
