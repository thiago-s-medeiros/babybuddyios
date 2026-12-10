import XCTest
@testable import BabyBuddy

final class APIDateTests: XCTestCase {
    func testParsesDateTimeWithOffset() {
        XCTAssertNotNil(APIDate.parse("2024-01-15T10:30:00-05:00"))
    }

    func testParsesDateTimeWithFractionalSeconds() {
        XCTAssertNotNil(APIDate.parse("2024-01-15T10:30:00.123456-05:00"))
    }

    func testParsesDateOnly() {
        XCTAssertNotNil(APIDate.parse("2024-01-15"))
    }

    func testRejectsGarbage() {
        XCTAssertNil(APIDate.parse("not-a-date"))
    }

    // MARK: Calendar days (weight, height, head circumference, BMI, birth date)

    private let saoPaulo = TimeZone(identifier: "America/Sao_Paulo")!

    private func instant(_ iso: String) -> Date { APIDate.isoDateTime.date(from: iso)! }

    /// A weigh-in at 22:30 in UTC−3 is already the next day in UTC. It used to go up as that UTC
    /// day, which Baby Buddy refuses as a date in the future.
    func testDayStringIsTheLocalDay() {
        let lateEvening = instant("2026-12-10T22:30:00-03:00")
        XCTAssertEqual(APIDate.dayString(from: lateEvening, in: saoPaulo), "2026-12-10")
        XCTAssertEqual(APIDate.dayString(from: lateEvening, in: TimeZone(identifier: "UTC")!), "2026-12-11")

        let afternoon = instant("2026-12-10T14:00:00-03:00")
        XCTAssertEqual(APIDate.dayString(from: afternoon, in: saoPaulo), "2026-12-10")
    }

    /// A server day reads as its local midnight, not as UTC midnight (21:00 the day before in
    /// UTC−3, where every measurement used to show).
    func testParseDayIsLocalMidnight() {
        XCTAssertEqual(APIDate.parseDay("2026-12-10", in: saoPaulo), instant("2026-12-10T00:00:00-03:00"))
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        XCTAssertEqual(APIDate.parseDay("2026-12-10", in: tokyo), instant("2026-12-10T00:00:00+09:00"))
    }

    func testDayRoundTrips() {
        for zone in ["America/Sao_Paulo", "America/Los_Angeles", "UTC", "Asia/Tokyo", "Pacific/Kiritimati"] {
            let tz = TimeZone(identifier: zone)!
            let day = APIDate.parseDay("2026-03-08", in: tz)!
            XCTAssertEqual(APIDate.dayString(from: day, in: tz), "2026-03-08", zone)
        }
    }

    /// Brazil's daylight saving time began at midnight, so 2018-11-04 had no 00:00 in São Paulo.
    func testParseDayWithoutAMidnight() {
        let day = APIDate.parseDay("2018-11-04", in: saoPaulo)
        XCTAssertEqual(day, instant("2018-11-04T01:00:00-02:00"))
        XCTAssertEqual(day.map { APIDate.dayString(from: $0, in: saoPaulo) }, "2018-11-04")
    }

    func testParseDayRejectsWhatIsNotADay() {
        for raw in ["2024-02-30", "2024-13-01", "2024-1-05", "2024-01-5", "+024-01-05", "2024-01-05T10:00", ""] {
            XCTAssertNil(APIDate.parseDay(raw), raw)
        }
    }

    /// The generic parser, used for every payload's timestamp, reads a day in the device's zone.
    func testParseReadsADayInTheDeviceZone() {
        XCTAssertEqual(APIDate.parse("2024-01-15"), APIDate.parseDay("2024-01-15", in: .current))
    }

    /// The editor saves a measurement as the day it shows, and reopens it on that day.
    func testMeasurementDayRoundTripsThroughTheTimestamp() {
        let now = Date()
        let payload: [String: Any] = ["date": APIDate.dayString(from: now)]
        let stamp = EntityKind.weight.timestamp(from: payload)
        XCTAssertEqual(stamp, Calendar.current.startOfDay(for: now))
        XCTAssertTrue(EntityKind.weight.isDateOnly)
        XCTAssertFalse(EntityKind.temperature.isDateOnly)
    }

    func testFeedingDecodesFromServerJSON() throws {
        let json = """
        {"id": 5, "child": 1, "start": "2024-01-15T10:00:00-05:00",
         "end": "2024-01-15T10:20:00-05:00", "duration": "00:20:00",
         "type": "breast milk", "method": "left breast", "amount": null,
         "notes": "", "tags": []}
        """.data(using: .utf8)!
        let feeding = try APICoders.decoder.decode(FeedingDTO.self, from: json)
        XCTAssertEqual(feeding.id, 5)
        XCTAssertEqual(feeding.type, .breastMilk)
        XCTAssertEqual(feeding.method, .leftBreast)
    }
}
