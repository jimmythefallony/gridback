import XCTest
import GridBackCore

final class AppVersionCopyTests: XCTestCase {
    func testBothValuesUseTheShortVersionAndBuild() {
        XCTAssertEqual(
            AppVersionCopy.line(shortVersion: "0.7.0", build: "14"),
            "Version 0.7.0 (14)"
        )
        XCTAssertEqual(
            AppVersionCopy.line(shortVersion: " 0.7.0 ", build: "\n14\t"),
            "Version 0.7.0 (14)"
        )
    }

    func testMissingBuildOmitsTheParentheses() {
        XCTAssertEqual(AppVersionCopy.line(shortVersion: "0.7.0", build: nil), "Version 0.7.0")
        XCTAssertEqual(AppVersionCopy.line(shortVersion: "0.7.0", build: ""), "Version 0.7.0")
        XCTAssertEqual(AppVersionCopy.line(shortVersion: "0.7.0", build: "  "), "Version 0.7.0")
    }

    func testMissingShortVersionKeepsTheBuild() {
        XCTAssertEqual(AppVersionCopy.line(shortVersion: nil, build: "14"), "Version 14")
        XCTAssertEqual(AppVersionCopy.line(shortVersion: "", build: "14"), "Version 14")
        XCTAssertEqual(AppVersionCopy.line(shortVersion: "\n", build: " 14 "), "Version 14")
    }

    func testBothMissingYieldsNoLine() {
        XCTAssertNil(AppVersionCopy.line(shortVersion: nil, build: nil))
        XCTAssertNil(AppVersionCopy.line(shortVersion: "", build: " "))
        XCTAssertNil(AppVersionCopy.line(shortVersion: "\t", build: "\n"))
    }
}
