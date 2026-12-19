import XCTest
@testable import WattsUpCore

final class ANEActivityTests: XCTestCase {
    func testDifferentLoadsOnTwoEngines() throws {
        // A two-second interval. Only SYS_IDLE determines the result.
        let sample = try XCTUnwrap(ANEActivity(ticks: 48_000_000, idle0: 0, idle1: 36_000_000,
                                              dpeOn0: 48_000_000, pllOff1: 37_000_000))
        XCTAssertEqual(sample.engine0, 1)
        XCTAssertEqual(sample.engine1, 0.25)
        XCTAssertEqual(sample.average, 0.625)
    }

    func testMeasuredIdleAllowsSmallTimestampSkew() throws {
        let idle = try XCTUnwrap(ANEActivity(ticks: 24_000_000, idle0: 24_000_108, idle1: 23_999_920,
                                            dpeOn0: 0, pllOff1: 24_000_032))
        XCTAssertEqual(idle.average, 0)
        XCTAssertFalse(UsageReading(aneActivity: idle).isEmpty)
        let encoded = try JSONEncoder().encode(UsageReading(aneActivity: idle))
        XCTAssertEqual(try JSONDecoder().decode(UsageReading.self, from: encoded).aneActivity, idle)
    }

    func testResetsFrozenAndImplausibleSamplesAreHidden() {
        XCTAssertNil(ANEActivity(ticks: 0, idle0: 0, idle1: 0, dpeOn0: 0, pllOff1: 0))
        XCTAssertNil(ANEActivity(ticks: 100, idle0: -1, idle1: 80, dpeOn0: 100, pllOff1: 80))
        XCTAssertNil(ANEActivity(ticks: 100, idle0: 0, idle1: 0, dpeOn0: 0, pllOff1: 0))
        XCTAssertNil(ANEActivity(ticks: 100, idle0: 50, idle1: 101, dpeOn0: 50, pllOff1: 100))
        XCTAssertNil(ANEActivity(ticks: 100, idle0: 60, idle1: 0, dpeOn0: 40, pllOff1: 100))
        XCTAssertEqual(ANEActivity(ticks: 100, idle0: 0, idle1: 0, dpeOn0: 100, pllOff1: 0)?.average, 1)
    }

    func testOlderUsageWithoutANEDecodesAsUnknown() throws {
        let old = try JSONDecoder().decode(UsageReading.self, from: Data(#"{"pending":[]}"#.utf8))
        XCTAssertNil(old.aneActivity)
        XCTAssertTrue(old.isEmpty)
    }
}
