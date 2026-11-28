import XCTest
@testable import AssistantCore

/// spec/display-cases.json: süre biçimleri ve zamanlayıcı görünümü. JS tarafı (preview/tests/display.test.js) aynı dosyayı kullanır.
final class DisplayTests: XCTestCase {
    private struct Formats: Decodable {
        struct Pair: Decodable {
            var value: Double
            var text: String
            init(from decoder: Decoder) throws {
                var c = try decoder.unkeyedContainer()
                value = try c.decode(Double.self)
                text = try c.decode(String.self)
            }
        }
        var elapsed: [Pair]
        var countdown: [Pair]
        var minutes: [Pair]
    }
    private struct FormatSpec: Decodable {
        var ui: UIStrings
        var formats: Formats
    }

    func testFormats() throws {
        let spec = try Repo.decode(FormatSpec.self, "spec/display-cases.json")
        for p in spec.formats.elapsed { XCTAssertEqual(DisplayFormat.elapsed(p.value), p.text, "elapsed \(p.value)") }
        for p in spec.formats.countdown { XCTAssertEqual(DisplayFormat.countdown(p.value), p.text, "countdown \(p.value)") }
        for p in spec.formats.minutes { XCTAssertEqual(DisplayFormat.minutes(p.value, ui: spec.ui), p.text, "minutes \(p.value)") }
    }

    func testTimerViewScenarios() throws {
        let spec = try Repo.decode(ScenarioSpec.self, "spec/display-cases.json")
        XCTAssertFalse(spec.scenarios.isEmpty)
        for s in spec.scenarios { try runScenario(spec, s) }
    }

    func testFocusSummary() throws {
        let ui = try XCTUnwrap(try Repo.decode(ScenarioSpec.self, "spec/display-cases.json").ui)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Istanbul")!
        func date(_ d: Int, _ h: Int = 10) -> Date { cal.date(from: DateComponents(year: 2026, month: 11, day: d, hour: h))! }
        func session(_ start: Date, _ sec: Double) -> FocusSession {
            FocusSession(start: start, end: start.addingTimeInterval(sec), focusedSeconds: sec, completed: true)
        }
        // 2026-11-28 cumartesi; hafta 23 Kasım pazartesi başlar.
        let log = FocusLog(sessions: [
            session(date(28), 3000), session(date(28, 14), 1500), // bugün 75 dk
            session(date(23), 3600),                             // pazartesi 60 dk
            session(date(22), 6000),                             // önceki pazar: bu haftaya girmez
        ])
        let s = FocusSummary(log: log, today: date(28, 18), calendar: cal, ui: ui)
        XCTAssertEqual(s.todayMinutes, 75)
        XCTAssertEqual(s.weekMinutes, 135)
        XCTAssertEqual(s.sessions, 4)
        XCTAssertEqual(s.text, "Bugün 1 sa 15 dk · bu hafta 2 sa 15 dk · 4 oturum")
        XCTAssertEqual(FocusSummary(log: log, today: date(23, 18), calendar: cal, ui: ui).weekMinutes, 60, "pazartesi")

        // Seri: 26-27-28 Kasım her gün ≥ 10 dk → özete eklenir; bugün henüz çalışılmadıysa dünden sayılır.
        let withStreak = FocusLog(sessions: log.sessions + [session(date(26), 900), session(date(27), 600)])
        let ss = FocusSummary(log: withStreak, today: date(28, 18), calendar: cal, ui: ui)
        XCTAssertEqual(ss.streak, 3)
        XCTAssertTrue(ss.text.hasSuffix(" · 🔥 3 gün seri"), ss.text)
        XCTAssertEqual(FocusSummary(log: withStreak, today: date(29, 8), calendar: cal, ui: ui).streak, 3)
    }

    func testRealConfigHasUIStrings() throws {
        let messages = try Repo.decode(MessagesConfig.self, "config/messages.json")
        XCTAssertNotNil(messages.ui, "config/messages.json → ui eksik ya da hatalı")
    }
}
