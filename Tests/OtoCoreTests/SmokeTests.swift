import XCTest
@testable import OtoCore

final class SmokeTests: XCTestCase {
    func testModuleLoads() {
        XCTAssertEqual(ParamKind.allCases.count, 5)
    }
}
