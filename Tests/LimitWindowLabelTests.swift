import XCTest
@testable import Codenotch

final class LimitWindowLabelTests: XCTestCase {
    func testPeriodFollowsThePlanEvenForReusedSlots() {
        func label(_ id: String, _ hours: Double) -> String {
            LimitWindow(id: id, label: "Usage", usedFraction: 0, duration: hours * 3600).displayLabel
        }
        XCTAssertEqual(label("session", 5), "5h limit")
        XCTAssertEqual(label("primary", 168), "Weekly limit")
        XCTAssertEqual(label("week", 720), "Monthly limit")
        XCTAssertEqual(label("secondary", 24), "Daily limit")
        XCTAssertEqual(label("core.fiveHour", 5), "5h limit")
        XCTAssertEqual(label("primary", 3), "Usage")
    }

    func testDistinguishesModelsAndPools() {
        let models = ["Sonnet", "Opus 4.5"].map {
            LimitWindow(id: "weekly_scoped", label: $0, usedFraction: 0.1, duration: 7 * 86400)
        }
        XCTAssertEqual(models.map(\.displayLabel), ["Weekly limit · Sonnet", "Weekly limit · Opus 4.5"])
        XCTAssertEqual(LimitWindow(id: "api", label: "API usage", usedFraction: 0.5,
                                   duration: 31 * 86400).displayLabel, "Monthly limit · API usage")
        XCTAssertEqual(LimitWindow(id: "mcp", label: "MCP (1 month)", usedFraction: 0).displayLabel,
                       "Monthly limit · MCP")
    }

    func testKeepsNonQuotaAndCustomRows() {
        let rows = [
            LimitWindow(id: "monthly", label: "Monthly usage", used: 50, duration: 30 * 86400),
            LimitWindow(id: "manual.primary", label: "Work", usedFraction: 0.1, duration: 7 * 86400),
            LimitWindow(id: "session", label: "Session usage", usedFraction: 0.2, duration: 7 * 86400),
            LimitWindow(id: DailyPace.windowID, label: "Daily pace", usedFraction: 0.3, duration: 86400),
        ]
        XCTAssertEqual(rows.map(\.displayLabel), rows.map(\.label))
    }
}
