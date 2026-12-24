import Foundation
import XCTest

final class SimulatorMathTests: XCTestCase {
    override class func setUp() {
        super.setUp()
        fputs("[IOS_SETUP_SPY] SampleiOSAppTests.SimulatorMathTests\n", stderr)
    }

    func testAdd() {
        XCTAssertEqual(2 + 2, 4)
    }

    func testSlowMultiply() {
        XCTAssertEqual(6 * 7, 42)
    }

    func testThrowsExample() throws {
        let compute: () throws -> Int = { 123 }
        XCTAssertEqual(try compute(), 123)
    }

    func testAsyncThrowsExample() async throws {
        let value = await Task { 456 }.value
        XCTAssertEqual(value, 456)
    }

    func testDISABLED_Divide() {
        XCTAssertEqual(10 / 2, 5)
    }
}

final class DISABLED_SimulatorQuarantinedTests: XCTestCase {
    override class func setUp() {
        super.setUp()
        fputs("[IOS_SETUP_SPY] SampleiOSAppTests.DISABLED_SimulatorQuarantinedTests\n", stderr)
    }

    func testQuarantined() {
        XCTAssertTrue(true)
    }
}
