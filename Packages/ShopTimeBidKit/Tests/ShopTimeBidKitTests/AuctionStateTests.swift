import XCTest
@testable import ShopTimeBidKit

final class AuctionStateTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func parse(_ json: String) throws -> AuctionState {
        try AuctionState.parse(data: Data(json.utf8), now: now)
    }

    func testFlatISOShape() throws {
        let s = try parse(#"{"endsAt":"2027-01-15T08:00:30Z","leadingAmount":"$12.50","leader":"ann","bidCount":4,"status":"live"}"#)
        XCTAssertEqual(s.endsAt, ISO8601.parse("2027-01-15T08:00:30Z"))
        XCTAssertEqual(s.leadingAmount, Decimal(string: "12.5"))
        XCTAssertEqual(s.leaderName, "ann")
        XCTAssertEqual(s.bidCount, 4)
        XCTAssertEqual(s.status(at: now), .live)
    }

    func testNestedClockAndObjects() throws {
        let s = try parse(#"{"auction":{"clock":{"remainingMs":90500},"leading":{"amount":20,"user":{"displayName":"Bo"}},"winner":{"displayName":"Bo"}}}"#)
        XCTAssertEqual(s.secondsRemaining, 90.5)
        XCTAssertEqual(s.leadingAmount, 20)
        XCTAssertEqual(s.winnerName, "Bo")
        XCTAssertEqual(s.remaining(at: now), 90.5)
        XCTAssertEqual(s.status(at: now), .live)
        XCTAssertEqual(s.status(at: now.addingTimeInterval(91)), .ended)
    }

    func testEpochMillisAndSeconds() throws {
        let ms = try parse(#"{"endAt": 1800000060000}"#)
        XCTAssertEqual(ms.endsAt, now.addingTimeInterval(60))
        let secs = try parse(#"{"deadline": 1800000030}"#)
        XCTAssertEqual(secs.remaining(at: now), 30)
    }

    func testClockStringAndSnakeCase() throws {
        let s = try parse(#"{"time_left":"01:02:03","current_bid":"7.25","high_bidder":"zed"}"#)
        XCTAssertEqual(s.secondsRemaining, 3723)
        XCTAssertEqual(s.leadingAmount, Decimal(string: "7.25"))
        XCTAssertEqual(s.leaderName, "zed")
    }

    func testStatusVariants() throws {
        XCTAssertEqual(try parse(#"{"status":"closed","winner":"x"}"#).status(at: now), .ended)
        XCTAssertEqual(try parse(#"{"status":"pending"}"#).status(at: now), .notStarted)
        XCTAssertEqual(try parse(#"{}"#).status(at: now), .notStarted)
        XCTAssertEqual(try parse(#"{"open":false}"#).status(at: now), .ended)
        XCTAssertEqual(try parse(#"{"ended":false,"secondsLeft":5}"#).status(at: now), .live)
        XCTAssertEqual(try parse(#"{"leadingAmount":3}"#).status(at: now), .unknown)
        XCTAssertEqual(try parse(#"{"status":"live","secondsLeft":0}"#).status(at: now), .ended)
    }

    func testBooleansAreNotNumbers() throws {
        let s = try parse(#"{"leadingAmount":true,"bidCount":false,"youAreLeading":true}"#)
        XCTAssertNil(s.leadingAmount)
        XCTAssertNil(s.bidCount)
        XCTAssertEqual(s.isLeaderCurrentUser, true)
    }

    func testBidsArrayCountsAndNulls() throws {
        let s = try parse(#"{"bids":[{"amount":1},{"amount":2}],"winner":null,"leader":"","endsAt":null}"#)
        XCTAssertEqual(s.bidCount, 2)
        XCTAssertNil(s.winnerName)
        XCTAssertNil(s.leaderName)
        XCTAssertNil(s.endsAt)
    }

    func testIsEmptyAndNonObject() throws {
        XCTAssertTrue(try parse(#"{"unrelated":1}"#).isEmpty)
        XCTAssertFalse(try parse(#"{"leadingAmount":1}"#).isEmpty)
        XCTAssertThrowsError(try parse("[1,2]"))
        XCTAssertThrowsError(try parse("not json"))
    }

    func testNegativeAndGarbageClockIgnored() throws {
        let s = try parse(#"{"secondsRemaining":-4,"endsAt":"tomorrow"}"#)
        XCTAssertNil(s.secondsRemaining)
        XCTAssertNil(s.endsAt)
        XCTAssertNil(s.remaining(at: now))
    }

    func testISOVariants() {
        XCTAssertNotNil(ISO8601.parse("2026-12-11T18:35:21.123Z"))
        XCTAssertNotNil(ISO8601.parse("2026-12-11T18:35:21+05:30"))
        XCTAssertNotNil(ISO8601.parse("2026-12-11 18:35:21"))
        XCTAssertNil(ISO8601.parse("12/11/2026"))
    }
}
