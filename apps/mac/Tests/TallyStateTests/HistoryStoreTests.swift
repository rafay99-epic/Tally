import Foundation
import Testing
import TallyWire
@testable import TallyState

@MainActor @Suite struct `History store` {
    @Test func `the span is local days ending today, oldest first`() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 1, minute: 30)))
        let days = HistoryStore.days(7, endingAt: now, calendar: calendar)
        #expect(days.map(\.key) == ["2026-11-24", "2026-11-25", "2026-11-26", "2026-11-27", "2026-11-28", "2026-11-29", "2026-11-30"])
        #expect(days.allSatisfy { calendar.component(.hour, from: $0.date) == 0 })
    }

    @Test func `rows group by account and day`() throws {
        let json = """
        [{"account":"a","day":"2026-11-29","cost":1.5,"requests":3,"peakFive":0.5,"peakWeek":0.2,"capHits":0},
         {"account":"a","day":"2026-11-30","cost":2,"requests":4,"peakFive":1,"peakWeek":0.3,"capHits":2},
         {"account":"b","day":"2026-11-30","cost":0.25,"requests":1,"peakFive":0.1,"peakWeek":0.05,"capHits":0}]
        """
        let grouped = HistoryStore.group(try JSONDecoder().decode([WireDay].self, from: Data(json.utf8)))
        #expect(grouped["a"]?.count == 2)
        #expect(grouped["a"]?["2026-11-30"] == DayUsage(cost: 2, peakFive: 1, peakWeek: 0.3, capHits: 2))
        #expect(grouped["b"]?["2026-11-29"] == nil)
    }

    @Test func `every account is listed and the scope narrows to one`() throws {
        let history = HistoryStore(engine: store(try fixtureSnapshot()))
        #expect(history.accounts.map(\.label) == ["Work", "Spare"])
        #expect(history.scoped.count == 2)
        history.scope = history.accounts.first?.id
        #expect(history.scoped.map(\.label) == ["Work"])
    }
}
