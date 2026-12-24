import Foundation
import XCTest

final class SampleMathTests: XCTestCase {
    override class func setUp() {
        super.setUp()
        fputs("[SETUP_SPY] SampleSwiftTests.SampleMathTests\n", stderr)
    }

    func testAdd() {
        XCTAssertEqual(1 + 1, 2)
    }

    func testSlowMultiply() {
        XCTAssertEqual(3 * 4, 12)
    }

    func testThrowsExample() throws {
        let compute: () throws -> Int = { 42 }
        XCTAssertEqual(try compute(), 42)
    }

    func testAsyncThrowsExample() async throws {
        let value = await Task { 99 }.value
        XCTAssertEqual(value, 99)
    }

    func testDISABLED_Divide() {
        XCTAssertEqual(10 / 2, 5)
    }
}

final class SampleStringTests: XCTestCase {
    override class func setUp() {
        super.setUp()
        fputs("[SETUP_SPY] SampleSwiftTests.SampleStringTests\n", stderr)
    }

    func testTrim() {
        XCTAssertEqual(" hi ".trimmingCharacters(in: .whitespaces), "hi")
    }

    func testSplit() {
        XCTAssertEqual("a,b".split(separator: ",").count, 2)
    }
}

final class DISABLED_SampleQuarantinedTests: XCTestCase {
    override class func setUp() {
        super.setUp()
        fputs("[SETUP_SPY] SampleSwiftTests.DISABLED_SampleQuarantinedTests\n", stderr)
    }

    func testQuarantinedOne() {
        XCTAssertTrue(true)
    }
}
