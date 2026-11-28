import XCTest
@testable import AssistantCore

// spec/engine-cases.json ve spec/display-cases.json için ortak senaryo çalıştırıcısı.
// JS karşılığı: preview/tests/scenario-runner.js

/// Beklenen değer: metin, mantıksal ya da null.
enum JSONValue: Decodable, Equatable {
    case string(String), bool(Bool), null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else { self = .string(try c.decode(String.self)) }
    }
}

struct ScenarioSpec: Decodable {
    struct Expect: Decodable {
        var events: [String]?
        var state: ActivityState?
        var mode: TimerMode?
        var accepted: Bool?
        var sessions: Int?
        var elapsed: Double?
        var view: [String: JSONValue]?
    }
    struct Step: Decodable {
        var t: Double
        var greet: Int?
        var exams: [Exam]?
        var timer: TimerCommand?
        var mode: TimerMode?
        var app: String?
        var title: String?
        var idle: Double?
        var restart: Bool?
        var poke: Bool?
        var view: Bool?
        var expect: Expect?
    }
    struct Scenario: Decodable {
        var name: String
        /// Bölüm → alan → değer (ör. "stopwatch": {"pauseOnGapSeconds": 120}).
        var behavior: [String: [String: Double]]?
        var steps: [Step]
    }
    var mapping: MappingConfig
    var behavior: BehaviorConfig
    var ui: UIStrings?
    var scenarios: [Scenario]
}

func runScenario(_ spec: ScenarioSpec, _ s: ScenarioSpec.Scenario, file: StaticString = #filePath, line: UInt = #line) throws {
    var behavior = spec.behavior
    for (section, values) in s.behavior ?? [:] {
        for (key, v) in values {
            switch (section, key) {
            case ("reminders", "chatterMinutes"): behavior.reminders.chatterMinutes = v
            case ("reminders", "longActivityMinutes"): behavior.reminders.longActivityMinutes = v
            case ("stopwatch", "pauseOnGapSeconds"): behavior.stopwatch.pauseOnGapSeconds = v
            case ("stopwatch", "breakReminderMinutes"): behavior.stopwatch.breakReminderMinutes = v
            case ("stopwatch", "autoStopPausedMinutes"): behavior.stopwatch.autoStopPausedMinutes = v
            case ("stopwatch", "quietUnderSeconds"): behavior.stopwatch.quietUnderSeconds = v
            case ("quietHours", "start"): behavior.quietHours = QuietHoursConfig(start: Int(v), end: behavior.quietHours?.end ?? 7)
            case ("quietHours", "end"): behavior.quietHours = QuietHoursConfig(start: behavior.quietHours?.start ?? 0, end: Int(v))
            case ("weeklySummary", "weekday"): behavior.weeklySummary = WeeklySummaryConfig(weekday: Int(v), hour: behavior.weeklySummary?.hour ?? 18)
            case ("weeklySummary", "hour"): behavior.weeklySummary = WeeklySummaryConfig(weekday: behavior.weeklySummary?.weekday ?? 7, hour: Int(v))
            case ("streak", "minMinutes"): behavior.streak = StreakConfig(minMinutes: v)
            case ("poke", "cooldownSeconds"): behavior.poke = PokeConfig(cooldownSeconds: v)
            default: XCTFail("\(s.name): desteklenmeyen ayar \(section).\(key)", file: file, line: line)
            }
        }
    }
    // Günler UTC'ye göre (t=0 → 1970-01-01): sonuç makinenin saat diliminden bağımsız.
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(identifier: "UTC")!
    var engine = AssistantEngine(mapping: spec.mapping, behavior: behavior, now: at(0), calendar: utc)
    var input = ActivityInput()
    for step in s.steps {
        let now = at(step.t)
        var events: [EngineEvent] = []
        var accepted: Bool?
        var view: TimerView?
        if step.restart == true {
            // Uygulama kapanıp açıldı: kaydedilen durum gerçekten JSON'a yazılıp geri okunur.
            let data = try JSONCoding.encoder.encode(engine.snapshot)
            let snapshot = try JSONCoding.decoder.decode(EngineSnapshot.self, from: data)
            engine = AssistantEngine(mapping: spec.mapping, behavior: behavior, now: now, focusLog: engine.focusLog,
                                     snapshot: snapshot, exams: engine.exams, calendar: utc)
        } else if step.view == true {
            let ui = try XCTUnwrap(spec.ui, "\(s.name): ui yok", file: file, line: line)
            view = engine.timerView(ui: ui, now: now)
        } else if let exams = step.exams {
            engine.exams = exams
        } else if let hour = step.greet {
            events = engine.greet(hour: hour, now: now)
        } else if step.poke == true {
            events = engine.poke(now: now)
        } else if let command = step.timer {
            events = engine.timer(command, now: now)
        } else if let mode = step.mode {
            accepted = engine.setTimerMode(mode)
        } else {
            if let app = step.app { input.bundleId = app }
            if let title = step.title { input.windowTitle = title }
            events = engine.tick(input: input, idleSeconds: step.idle ?? 0, now: now)
        }

        guard let e = step.expect else { continue }
        let label = "\(s.name) @ t=\(step.t)"
        if let expected = e.events { XCTAssertEqual(events.map(\.specDescription), expected, "\(label) events", file: file, line: line) }
        if let state = e.state { XCTAssertEqual(engine.state, state, "\(label) state", file: file, line: line) }
        if let mode = e.mode { XCTAssertEqual(engine.timerMode, mode, "\(label) mode", file: file, line: line) }
        if let a = e.accepted { XCTAssertEqual(accepted, a, "\(label) accepted", file: file, line: line) }
        if let n = e.sessions { XCTAssertEqual(engine.focusLog.sessions.count, n, "\(label) sessions", file: file, line: line) }
        if let el = e.elapsed { XCTAssertEqual(engine.stopwatch.elapsed(at: now), el, accuracy: 1e-9, "\(label) elapsed", file: file, line: line) }
        if let expectedView = e.view {
            let v = try XCTUnwrap(view, "\(label): görünüm adımı değil", file: file, line: line)
            for (key, want) in expectedView {
                let got: JSONValue
                switch key {
                case "phase": got = .string(v.phase)
                case "time": got = .string(v.time)
                case "meta": got = .string(v.meta)
                case "menuBar": got = v.menuBar.map(JSONValue.string) ?? .null
                case "start": got = .string(v.start.specDescription)
                case "pause": got = .string(v.pause.specDescription)
                case "stop": got = .string(v.stop.specDescription)
                case "modeLocked": got = .bool(v.modeLocked)
                default: XCTFail("\(label): bilinmeyen görünüm alanı \(key)", file: file, line: line); continue
                }
                XCTAssertEqual(got, want, "\(label) view.\(key)", file: file, line: line)
            }
        }
    }
}
