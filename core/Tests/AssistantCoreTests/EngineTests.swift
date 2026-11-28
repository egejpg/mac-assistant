import XCTest
@testable import AssistantCore

/// spec/engine-cases.json senaryolarını Swift motoruna karşı çalıştırır. JS tarafı (preview/tests/engine.test.js) aynı dosyayı kullanır.
final class EngineTests: XCTestCase {

    private struct EngineCases: Decodable {
        struct Expect: Decodable {
            var events: [String]?
            var state: ActivityState?
            var mode: TimerMode?
            var accepted: Bool?
            var sessions: Int?
        }
        struct Step: Decodable {
            var t: Double
            var greet: Int?
            var timer: TimerCommand?
            var mode: TimerMode?
            var app: String?
            var title: String?
            var idle: Double?
            var expect: Expect?
        }
        struct Scenario: Decodable {
            var name: String
            var reminders: [String: Double]?
            var steps: [Step]
        }
        var mapping: MappingConfig
        var behavior: BehaviorConfig
        var scenarios: [Scenario]
    }

    func testEngineScenarios() throws {
        let spec = try Repo.decode(EngineCases.self, "spec/engine-cases.json")
        XCTAssertFalse(spec.scenarios.isEmpty)
        for s in spec.scenarios {
            var behavior = spec.behavior
            if let r = s.reminders {
                if let v = r["chatterMinutes"] { behavior.reminders.chatterMinutes = v }
                if let v = r["longActivityMinutes"] { behavior.reminders.longActivityMinutes = v }
            }
            var engine = AssistantEngine(mapping: spec.mapping, behavior: behavior, now: at(0))
            var input = ActivityInput()
            for step in s.steps {
                let now = at(step.t)
                var events: [EngineEvent] = []
                var accepted: Bool?
                if let hour = step.greet {
                    events = engine.greet(hour: hour)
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
                if let expected = e.events { XCTAssertEqual(events.map(\.specDescription), expected, "\(label) events") }
                if let state = e.state { XCTAssertEqual(engine.state, state, "\(label) state") }
                if let mode = e.mode { XCTAssertEqual(engine.timerMode, mode, "\(label) mode") }
                if let a = e.accepted { XCTAssertEqual(accepted, a, "\(label) accepted") }
                if let n = e.sessions { XCTAssertEqual(engine.focusLog.sessions.count, n, "\(label) sessions") }
            }
        }
    }

    /// Motorun gönderebileceği her bildirimin metni ve her mesaj olayının cümlesi config'de olmalı.
    func testEveryEngineMessageHasText() throws {
        let messages = try Repo.decode(MessagesConfig.self, "config/messages.json")
        for kind in ["sessionSaved", "breakSuggested", "focusCompleted", "breakCompleted"] {
            let n = try XCTUnwrap(messages.notification(kind: kind, values: ["minutes": "50"]), "bildirim metni yok: \(kind)")
            XCTAssertFalse(n.title.isEmpty, kind)
            XCTAssertFalse(n.body.contains("{"), "\(kind): doldurulmamış yer tutucu")
        }
    }

    /// Gerçek config dosyalarıyla motor kurulabiliyor ve bir tur dönüyor.
    func testEngineRunsWithRealConfig() throws {
        let mapping = try Repo.decode(MappingConfig.self, "config/app-mapping.json")
        let behavior = try Repo.decode(BehaviorConfig.self, "config/behavior.json")
        var engine = AssistantEngine(mapping: mapping, behavior: behavior, now: at(0))
        XCTAssertEqual(engine.timerMode, .stopwatch)
        _ = engine.tick(input: ActivityInput(bundleId: "com.apple.Preview"), idleSeconds: 0, now: at(0))
        let events = engine.tick(input: ActivityInput(bundleId: "com.apple.Preview"), idleSeconds: 0, now: at(behavior.switchDelaySeconds))
        XCTAssertEqual(engine.state, .reading)
        XCTAssertEqual(events.first, .stateChanged(from: .neutral, to: .reading))
        XCTAssertTrue(engine.isBrowser(ActivityInput(bundleId: "com.apple.Safari")))
    }
}
