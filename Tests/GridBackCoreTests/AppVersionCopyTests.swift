import XCTest
import GridBackCore

final class AppVersionCopyTests: XCTestCase {
    func testBothValuesUseTheShortVersionAndBuild() {
        XCTAssertEqual(
            AppVersionCopy.line(shortVersion: "0.6.0", build: "13"),
            "Version 0.6.0 (13)"
        )
        XCTAssertEqual(
            AppVersionCopy.line(shortVersion: " 0.6.0 ", build: "\n13\t"),
            "Version 0.6.0 (13)"
        )
    }

    func testMissingBuildOmitsTheParentheses() {
        XCTAssertEqual(AppVersionCopy.line(shortVersion: "0.6.0", build: nil), "Version 0.6.0")
        XCTAssertEqual(AppVersionCopy.line(shortVersion: "0.6.0", build: ""), "Version 0.6.0")
        XCTAssertEqual(AppVersionCopy.line(shortVersion: "0.6.0", build: "  "), "Version 0.6.0")
    }

    func testMissingShortVersionKeepsTheBuild() {
        XCTAssertEqual(AppVersionCopy.line(shortVersion: nil, build: "13"), "Version 13")
        XCTAssertEqual(AppVersionCopy.line(shortVersion: "", build: "13"), "Version 13")
        XCTAssertEqual(AppVersionCopy.line(shortVersion: "\n", build: " 13 "), "Version 13")
    }

    func testBothMissingYieldsNoLine() {
        XCTAssertNil(AppVersionCopy.line(shortVersion: nil, build: nil))
        XCTAssertNil(AppVersionCopy.line(shortVersion: "", build: " "))
        XCTAssertNil(AppVersionCopy.line(shortVersion: "\t", build: "\n"))
    }
}
