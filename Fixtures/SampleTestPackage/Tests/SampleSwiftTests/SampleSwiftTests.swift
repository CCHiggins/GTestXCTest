import Foundation
import XCTest

final class SampleMathTests: XCTestCase {
    override class func setUp() {
        super.setUp()
        fputs("[SETUP_SPY] SampleSwiftTests.SampleMathTests\n", stderr)
    }

    func testAdd() {
        if ProcessInfo.processInfo.environment["GX_TRIGGER_E2E_EXPECTED_FAILURE"] == "1" {
            XCTExpectFailure("Controlled E2E expected failure") {
                XCTAssertEqual(1 + 1, 3)
            }
            return
        }
        if ProcessInfo.processInfo.environment["GX_TRIGGER_E2E_FAILURE"] == "1" {
            XCTAssertEqual(1 + 1, 3, "Controlled E2E assertion failure")
            return
        }
        XCTAssertEqual(1 + 1, 2)
    }

    func testSlowMultiply() {
        XCTAssertEqual(3 * 4, 12)
    }

    func testThrowsExample() throws {
        if ProcessInfo.processInfo.environment["GX_TRIGGER_E2E_SKIP"] == "1" {
            throw XCTSkip("Controlled E2E skip")
        }
        if ProcessInfo.processInfo.environment["GX_TRIGGER_E2E_THROW"] == "1" {
            throw NSError(
                domain: "GXE2E",
                code: 42,
                userInfo: [NSLocalizedDescriptionKey: "Controlled Swift thrown error"]
            )
        }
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
