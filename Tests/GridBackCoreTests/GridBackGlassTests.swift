import XCTest
import GridBackCore

final class GridBackGlassTests: XCTestCase {
    func testClosedFolderPodsUseTheSameGlassStyleAsTheOpenCard() {
        for ink in [Ink.light, Ink.dark] {
            let closed = GridBackGlass.style(
                ink: ink,
                reduceTransparency: false,
                increaseContrast: false,
                liquidGlassAvailable: true
            )
            let opened = GridBackGlass.style(
                ink: ink,
                reduceTransparency: false,
                increaseContrast: false,
                liquidGlassAvailable: true
            )
            XCTAssertEqual(closed, opened)
            XCTAssertEqual(closed.mode, .liquidGlass)
            XCTAssertEqual(closed.borderWidth, 0)
        }

        let reduced = GridBackGlass.style(
            ink: .light,
            reduceTransparency: true,
            increaseContrast: false,
            liquidGlassAvailable: true
        )
        XCTAssertEqual(reduced.mode, .solid)
        XCTAssertEqual(reduced.borderWidth, 1)
        XCTAssertEqual(reduced.fill.opacity, 1, accuracy: 0.000_001)

        let contrast = GridBackGlass.style(
            ink: .dark,
            reduceTransparency: false,
            increaseContrast: true,
            liquidGlassAvailable: true
        )
        XCTAssertEqual(contrast.borderWidth, 2)
        XCTAssertEqual(contrast.focusRingWidth, 2)
    }

    func testDefaultStyleUsesLiquidGlassWithoutAnExtraBorder() {
        for ink in [Ink.light, Ink.dark] {
            let style = GridBackGlass.style(
                ink: ink,
                reduceTransparency: false,
                increaseContrast: false,
                liquidGlassAvailable: true
            )
            XCTAssertEqual(style.mode, .liquidGlass)
            XCTAssertEqual(style.borderWidth, 0)
            XCTAssertEqual(style.focusRingWidth, 0)
            XCTAssertEqual(style.quiet, ink.muted)
            assertReadable(style, ink: ink)
        }
    }

    func testReduceTransparencyReplacesGlassWithASolidSurface() {
        for ink in [Ink.light, Ink.dark] {
            let style = GridBackGlass.style(
                ink: ink,
                reduceTransparency: true,
                increaseContrast: false,
                liquidGlassAvailable: true
            )
            XCTAssertEqual(style.mode, .solid)
            XCTAssertEqual(style.borderWidth, GridBackGlass.standardBorderWidth)
            XCTAssertEqual(style.borderWidth, 1)
            XCTAssertEqual(style.focusRingWidth, 0)
            XCTAssertEqual(style.quiet, ink.muted)
            assertReadable(style, ink: ink)
        }
    }

    func testIncreaseContrastThickensTheRimAndTheFocusRing() {
        for ink in [Ink.light, Ink.dark] {
            let style = GridBackGlass.style(
                ink: ink,
                reduceTransparency: false,
                increaseContrast: true,
                liquidGlassAvailable: true
            )
            XCTAssertEqual(style.mode, .liquidGlass)
            XCTAssertEqual(style.borderWidth, GridBackGlass.strongBorderWidth)
            XCTAssertEqual(style.borderWidth, 2)
            XCTAssertEqual(style.focusRingWidth, GridBackGlass.strongFocusRingWidth)
            XCTAssertEqual(style.focusRingWidth, 2)
            XCTAssertEqual(style.focusRing, style.border)
            XCTAssertEqual(style.quiet, ink.label)
            assertReadable(style, ink: ink)
        }
    }

    func testIncreaseContrastAndReduceTransparencyUseATwoPointSolidBorder() {
        for ink in [Ink.light, Ink.dark] {
            let style = GridBackGlass.style(
                ink: ink,
                reduceTransparency: true,
                increaseContrast: true,
                liquidGlassAvailable: true
            )
            XCTAssertEqual(style.mode, .solid)
            XCTAssertEqual(style.borderWidth, 2)
            XCTAssertEqual(style.focusRingWidth, 2)
            XCTAssertEqual(style.quiet, ink.label)
            assertReadable(style, ink: ink)
        }
    }

    func testInkFallbackWhenGlassIsUnavailable() {
        let light = GridBackGlass.style(
            ink: .light,
            reduceTransparency: false,
            increaseContrast: false,
            liquidGlassAvailable: false
        )
        let dark = GridBackGlass.style(
            ink: .dark,
            reduceTransparency: false,
            increaseContrast: false,
            liquidGlassAvailable: false
        )
        XCTAssertEqual(light.mode, .solid)
        XCTAssertEqual(dark.mode, .solid)
        XCTAssertEqual(light.borderWidth, 1)
        XCTAssertEqual(dark.borderWidth, 1)
        XCTAssertNotEqual(light.fill, dark.fill)
        XCTAssertLessThan(InkContrast.relativeLuminance(light.fill), InkContrast.lightInkLuminance)
        XCTAssertGreaterThan(InkContrast.relativeLuminance(dark.fill), 0.9)
        XCTAssertEqual(Ink.light.windowAppearance, .darkAqua)
        XCTAssertEqual(Ink.dark.windowAppearance, .aqua)
        assertReadable(light, ink: .light)
        assertReadable(dark, ink: .dark)

        let lightSolid = GridBackGlass.style(
            ink: .light,
            reduceTransparency: true,
            increaseContrast: true,
            liquidGlassAvailable: false
        )
        XCTAssertEqual(lightSolid.mode, .solid)
        XCTAssertEqual(lightSolid.borderWidth, 2)
        XCTAssertEqual(
            light.fill,
            .srgb(
                red: Double(0x1C) / 255,
                green: Double(0x1C) / 255,
                blue: Double(0x1E) / 255,
                opacity: 1
            )
        )
        XCTAssertEqual(dark.fill, .white(opacity: 1))
        XCTAssertEqual(light.border, Ink.light.label)
        XCTAssertEqual(dark.border, Ink.dark.label)
    }

    /// Label contrast is against the opaque fill. The rim is against that same fill.
    private func assertReadable(
        _ style: GridBackGlass.Style,
        ink: Ink,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(style.fill.opacity, 1, accuracy: 0.000_001, file: file, line: line)
        XCTAssertEqual(style.border.opacity, 1, accuracy: 0.000_001, file: file, line: line)
        let surface = WallpaperSolidColor(red: style.fill.red, green: style.fill.green, blue: style.fill.blue)
        let label = contrast(ink.label, on: surface)
        XCTAssertGreaterThanOrEqual(label, InkContrast.textMinimum, file: file, line: line)
        let quiet = InkContrast.composite(style.quiet, over: surface)
        let quietRatio = contrast(quiet, on: surface)
        XCTAssertGreaterThanOrEqual(quietRatio, InkContrast.textMinimum, file: file, line: line)
        let typed = contrast(ink.searchText, on: surface)
        XCTAssertGreaterThanOrEqual(typed, InkContrast.textMinimum, file: file, line: line)
        let rim = contrast(style.border, on: surface)
        XCTAssertGreaterThanOrEqual(rim, InkContrast.graphicMinimum, file: file, line: line)
        let ring = contrast(style.focusRing, on: surface)
        XCTAssertGreaterThanOrEqual(ring, InkContrast.graphicMinimum, file: file, line: line)
    }

    private func contrast(_ foreground: InkColor, on background: WallpaperSolidColor) -> Double {
        InkContrast.contrastRatio(
            InkContrast.relativeLuminance(foreground),
            against: InkContrast.relativeLuminance(background)
        )
    }
}
