import XCTest
import GridBackCore

final class AppVersionCopyTests: XCTestCase {
    func testBothValuesUseTheShortVersionAndBuild() {
        XCTAssertEqual(
            AppVersionCopy.line(shortVersion: "0.5.0", build: "12"),
            "Version 0.5.0 (12)"
        )
        XCTAssertEqual(
            AppVersionCopy.line(shortVersion: " 0.5.0 ", build: "\n12\t"),
            "Version 0.5.0 (12)"
        )
    }

    func testMissingBuildOmitsTheParentheses() {
        XCTAssertEqual(AppVersionCopy.line(shortVersion: "0.5.0", build: nil), "Version 0.5.0")
        XCTAssertEqual(AppVersionCopy.line(shortVersion: "0.5.0", build: ""), "Version 0.5.0")
        XCTAssertEqual(AppVersionCopy.line(shortVersion: "0.5.0", build: "  "), "Version 0.5.0")
    }

    func testMissingShortVersionKeepsTheBuild() {
        XCTAssertEqual(AppVersionCopy.line(shortVersion: nil, build: "12"), "Version 12")
        XCTAssertEqual(AppVersionCopy.line(shortVersion: "", build: "12"), "Version 12")
        XCTAssertEqual(AppVersionCopy.line(shortVersion: "\n", build: " 12 "), "Version 12")
    }

    func testBothMissingYieldsNoLine() {
        XCTAssertNil(AppVersionCopy.line(shortVersion: nil, build: nil))
        XCTAssertNil(AppVersionCopy.line(shortVersion: "", build: " "))
        XCTAssertNil(AppVersionCopy.line(shortVersion: "\t", build: "\n"))
    }
}
