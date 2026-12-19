import XCTest
@testable import OtoCore

final class SmokeTests: XCTestCase {
    func testReferenceVersion() {
        XCTAssertEqual(OtoCore.referenceVersion, "setParam 4.0-b170506")
    }
}
