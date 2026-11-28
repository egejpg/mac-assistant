import XCTest
@testable import AssistantCore

/// spec/*.json senaryolarını Swift çekirdeğine karşı çalıştırır. JS tarafı (preview/tests/spec.test.js) aynı dosyaları kullanır.
final class SpecTests: XCTestCase {

    // MARK: Mapper

    private struct MapperCases: Decodable {
        struct Case: Decodable {
            var name: String
            var input: ActivityInput
            var expect: ActivityState
        }
        var cases: [Case]
    }

    func testMapperCases() throws {
        let mapper = ActivityMapper(config: try Repo.decode(MappingConfig.self, "config/app-mapping.json"))
        let spec = try Repo.decode(MapperCases.self, "spec/mapper-cases.json")
        XCTAssertFalse(spec.cases.isEmpty)
        for c in spec.cases {
            XCTAssertEqual(mapper.state(for: c.input), c.expect, c.name)
        }
    }

    // MARK: State machine

    private struct StateMachineCases: Decodable {
        struct Step: Decodable {
            var t: Double
            var activity: ActivityState
            var idle: Double?
            var timer: TimerSignal?
            var expect: ActivityState
        }
        struct Scenario: Decodable {
            var name: String
            var initial: ActivityState?
            var steps: [Step]
        }
        var config: StateMachineConfig
        var scenarios: [Scenario]
    }

    func testStateMachineScenarios() throws {
        let spec = try Repo.decode(StateMachineCases.self, "spec/state-machine-cases.json")
        XCTAssertFalse(spec.scenarios.isEmpty)
        for s in spec.scenarios {
            var machine = StateMachine(config: spec.config, initial: s.initial ?? .neutral)
            for step in s.steps {
                let input = StateInput(activity: step.activity, idleSeconds: step.idle ?? 0, timer: step.timer ?? .inactive)
                let got = machine.update(input, now: at(step.t))
                XCTAssertEqual(got, step.expect, "\(s.name) @ t=\(step.t)")
            }
        }
    }

    // MARK: Pomodoro

    private struct PomodoroCases: Decodable {
        struct Session: Decodable {
            var start: Double
            var end: Double
            var focusedSeconds: Double
            var completed: Bool
        }
        struct Expect: Decodable {
            var phase: PomodoroPhase?
            var remaining: Double?
            var running: Bool?
            var signal: TimerSignal?
            var events: [String]?
            var session: Session?
        }
        struct Step: Decodable {
            var t: Double
            var action: String
            var expect: Expect?
        }
        struct Scenario: Decodable {
            var name: String
            var steps: [Step]
        }
        var config: PomodoroConfig
        var scenarios: [Scenario]
    }

    private func assertSession(_ session: FocusSession?, _ expected: PomodoroCases.Session, _ label: String,
                               file: StaticString = #filePath, line: UInt = #line) {
        guard let session else { return XCTFail("\(label) oturum bekleniyordu", file: file, line: line) }
        XCTAssertEqual(session.start.timeIntervalSince1970, expected.start, accuracy: 1e-9, label, file: file, line: line)
        XCTAssertEqual(session.end.timeIntervalSince1970, expected.end, accuracy: 1e-9, label, file: file, line: line)
        XCTAssertEqual(session.focusedSeconds, expected.focusedSeconds, accuracy: 1e-9, label, file: file, line: line)
        XCTAssertEqual(session.completed, expected.completed, label, file: file, line: line)
    }

    func testPomodoroScenarios() throws {
        let spec = try Repo.decode(PomodoroCases.self, "spec/pomodoro-cases.json")
        XCTAssertFalse(spec.scenarios.isEmpty)
        for s in spec.scenarios {
            var timer = PomodoroTimer(config: spec.config)
            for step in s.steps {
                let now = at(step.t)
                let events: [PomodoroEvent]
                switch step.action {
                case "start": events = timer.start(now: now)
                case "pause": events = timer.pause(now: now)
                case "resume": events = timer.resume(now: now)
                case "stop": events = timer.stop(now: now)
                case "tick": events = timer.tick(now: now)
                default: return XCTFail("bilinmeyen action: \(step.action)")
                }
                guard let e = step.expect else { continue }
                let label = "\(s.name) @ t=\(step.t) \(step.action)"
                if let phase = e.phase { XCTAssertEqual(timer.phase, phase, "\(label) phase") }
                if let remaining = e.remaining { XCTAssertEqual(timer.remaining(at: now), remaining, accuracy: 1e-9, "\(label) remaining") }
                if let running = e.running { XCTAssertEqual(timer.isRunning, running, "\(label) running") }
                if let signal = e.signal { XCTAssertEqual(timer.signal, signal, "\(label) signal") }
                if let types = e.events { XCTAssertEqual(events.map(\.type), types, "\(label) events") }
                if let expected = e.session { assertSession(events.compactMap(\.session).first, expected, label) }
            }
        }
    }

    // MARK: Transition

    private struct TransitionCases: Decodable {
        struct Expect: Decodable {
            var pose: ActivityState?
            var poseSince: Double?
            var overlay: Int??
            var fade: Bool?

            private enum CodingKeys: String, CodingKey { case pose, poseSince, overlay, fade }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                pose = try c.decodeIfPresent(ActivityState.self, forKey: .pose)
                poseSince = try c.decodeIfPresent(Double.self, forKey: .poseSince)
                fade = try c.decodeIfPresent(Bool.self, forKey: .fade)
                // "overlay": null (bulut yok) ile anahtarın hiç olmamasını ayır.
                overlay = c.contains(.overlay) ? .some(try c.decodeIfPresent(Int.self, forKey: .overlay)) : .none
            }
        }
        struct Step: Decodable {
            var t: Double
            var state: ActivityState
            var expect: Expect?
        }
        struct Scenario: Decodable {
            var name: String
            var initial: ActivityState
            var steps: [Step]
        }
        var config: TransitionConfig
        var scenarios: [Scenario]
    }

    func testTransitionScenarios() throws {
        let spec = try Repo.decode(TransitionCases.self, "spec/transition-cases.json")
        XCTAssertFalse(spec.scenarios.isEmpty)
        for s in spec.scenarios {
            var player = TransitionPlayer(config: spec.config, initial: s.initial, now: 0)
            for step in s.steps {
                let view = player.update(target: step.state, now: step.t / 1000)
                guard let e = step.expect else { continue }
                let label = "\(s.name) @ t=\(step.t)ms → \(step.state.rawValue)"
                if let pose = e.pose { XCTAssertEqual(view.pose, pose, "\(label) pose") }
                if let since = e.poseSince { XCTAssertEqual(view.poseSince * 1000, since, accuracy: 1e-6, "\(label) poseSince") }
                if case .some(let overlay) = e.overlay { XCTAssertEqual(view.overlayFrame, overlay, "\(label) overlay") }
                if let fade = e.fade { XCTAssertEqual(view.fade, fade, "\(label) fade") }
            }
        }
    }

    // MARK: Stopwatch

    private struct StopwatchCases: Decodable {
        struct Expect: Decodable {
            var elapsed: Double?
            var running: Bool?
            var active: Bool?
            var signal: TimerSignal?
            var events: [String]?
            var session: PomodoroCases.Session?
        }
        struct Step: Decodable {
            var t: Double
            var action: String
            var expect: Expect?
        }
        struct Scenario: Decodable {
            var name: String
            var steps: [Step]
        }
        var config: StopwatchConfig
        var scenarios: [Scenario]
    }

    func testStopwatchScenarios() throws {
        let spec = try Repo.decode(StopwatchCases.self, "spec/stopwatch-cases.json")
        XCTAssertFalse(spec.scenarios.isEmpty)
        for s in spec.scenarios {
            var sw = Stopwatch(config: spec.config)
            for step in s.steps {
                let now = at(step.t)
                let events: [StopwatchEvent]
                switch step.action {
                case "start": events = sw.start(now: now)
                case "pause": events = sw.pause(now: now)
                case "stop": events = sw.stop(now: now)
                case "tick": events = sw.tick(now: now)
                default: return XCTFail("bilinmeyen action: \(step.action)")
                }
                guard let e = step.expect else { continue }
                let label = "\(s.name) @ t=\(step.t) \(step.action)"
                if let elapsed = e.elapsed { XCTAssertEqual(sw.elapsed(at: now), elapsed, accuracy: 1e-9, "\(label) elapsed") }
                if let running = e.running { XCTAssertEqual(sw.isRunning, running, "\(label) running") }
                if let active = e.active { XCTAssertEqual(sw.isActive, active, "\(label) active") }
                if let signal = e.signal { XCTAssertEqual(sw.signal, signal, "\(label) signal") }
                if let types = e.events { XCTAssertEqual(events.map(\.type), types, "\(label) events") }
                if let expected = e.session { assertSession(events.compactMap(\.session).first, expected, label) }
            }
        }
    }
}
