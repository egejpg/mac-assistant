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
            var elapsed: Double?
        }
        struct Step: Decodable {
            var t: Double
            var greet: Int?
            var timer: TimerCommand?
            var mode: TimerMode?
            var app: String?
            var title: String?
            var idle: Double?
            var restart: Bool?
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
        var scenarios: [Scenario]
    }

    func testEngineScenarios() throws {
        let spec = try Repo.decode(EngineCases.self, "spec/engine-cases.json")
        XCTAssertFalse(spec.scenarios.isEmpty)
        for s in spec.scenarios {
            var behavior = spec.behavior
            for (section, values) in s.behavior ?? [:] {
                for (key, v) in values {
                    switch (section, key) {
                    case ("reminders", "chatterMinutes"): behavior.reminders.chatterMinutes = v
                    case ("reminders", "longActivityMinutes"): behavior.reminders.longActivityMinutes = v
                    case ("stopwatch", "pauseOnGapSeconds"): behavior.stopwatch.pauseOnGapSeconds = v
                    case ("stopwatch", "breakReminderMinutes"): behavior.stopwatch.breakReminderMinutes = v
                    case ("stopwatch", "autoStopPausedMinutes"): behavior.stopwatch.autoStopPausedMinutes = v
                    default: XCTFail("\(s.name): desteklenmeyen ayar \(section).\(key)")
                    }
                }
            }
            var engine = AssistantEngine(mapping: spec.mapping, behavior: behavior, now: at(0))
            var input = ActivityInput()
            for step in s.steps {
                let now = at(step.t)
                var events: [EngineEvent] = []
                var accepted: Bool?
                if step.restart == true {
                    // Uygulama kapanıp açıldı: kaydedilen durum gerçekten JSON'a yazılıp geri okunur.
                    let data = try JSONCoding.encoder.encode(engine.snapshot)
                    let snapshot = try JSONCoding.decoder.decode(EngineSnapshot.self, from: data)
                    engine = AssistantEngine(mapping: spec.mapping, behavior: behavior, now: now, focusLog: engine.focusLog, snapshot: snapshot)
                } else if let hour = step.greet {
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
                if let el = e.elapsed { XCTAssertEqual(engine.stopwatch.elapsed(at: now), el, accuracy: 1e-9, "\(label) elapsed") }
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

    // MARK: - AssistantStore

    private func tempDir() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("AssistantStoreTests-\(UUID().uuidString)")
    }

    func testStoreEmptyDirectoryGivesDefaults() throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let loaded = AssistantStore(directory: dir).loadAll(now: at(0))
        XCTAssertEqual(loaded.notebook, Notebook())
        XCTAssertEqual(loaded.focusLog, FocusLog())
        XCTAssertNil(loaded.engine)
        XCTAssertEqual(loaded.recovered, [])
    }

    func testStoreRoundTripAndRestartContinuesStopwatch() throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = AssistantStore(directory: dir)
        let mapping = try Repo.decode(MappingConfig.self, "config/app-mapping.json")
        let behavior = try Repo.decode(BehaviorConfig.self, "config/behavior.json")

        // Açık uygulama: kronometre çalışıyor, bir not var, bir oturum kayıtlı.
        var engine = AssistantEngine(mapping: mapping, behavior: behavior, now: at(1_000))
        _ = engine.timer(.start, now: at(1_000))
        _ = engine.tick(input: ActivityInput(), idleSeconds: 0, now: at(1_060))
        var book = Notebook()
        book.add("Farmakoloji 5. hafta tekrar", now: at(1_000))
        engine.focusLog.record(FocusSession(start: at(0), end: at(600), focusedSeconds: 600, completed: true))
        try store.save(book)
        try store.save(engine.focusLog)
        try store.save(engine.snapshot)

        // Uygulama 30 sn sonra yeniden açıldı (boşluk eşiğinin altında): kronometre devam eder.
        let loaded = store.loadAll(now: at(1_090))
        XCTAssertEqual(loaded.recovered, [])
        XCTAssertEqual(loaded.notebook, book)
        XCTAssertEqual(loaded.focusLog.sessions.count, 1)
        var reopened = AssistantEngine(mapping: mapping, behavior: behavior, now: at(1_090), focusLog: loaded.focusLog, snapshot: loaded.engine)
        let events = reopened.tick(input: ActivityInput(), idleSeconds: 0, now: at(1_090))
        XCTAssertEqual(reopened.state, .focus)
        XCTAssertTrue(reopened.stopwatch.isRunning)
        XCTAssertEqual(reopened.stopwatch.elapsed(at: at(1_090)), 90, accuracy: 1e-9)
        XCTAssertFalse(events.contains(.say(event: "gapPaused", values: [:])))
    }

    func testStoreMovesCorruptFileAsideAndKeepsOthers() throws {
        let dir = tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = AssistantStore(directory: dir)
        var book = Notebook()
        book.add("bozulmayan not", now: at(0))
        try store.save(book)
        try Data("{ bu json değil".utf8).write(to: store.url(.focusLog))

        let loaded = store.loadAll(now: at(1_700_000_000))
        XCTAssertEqual(loaded.notebook, book, "sağlam dosya etkilenmez")
        XCTAssertEqual(loaded.focusLog, FocusLog(), "bozuk dosya yerine boş kayıt")
        XCTAssertEqual(loaded.recovered, ["focus-log.bozuk-1700000000.json"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.url(.focusLog).path), "bozuk dosya kenara alındı")
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("focus-log.bozuk-1700000000.json").path), "veri silinmedi")
    }

    func testOldSnapshotUsesCurrentConfig() throws {
        // Kayıttaki ayar eski olsa da güncel config kullanılır.
        let mapping = try Repo.decode(MappingConfig.self, "config/app-mapping.json")
        var behavior = try Repo.decode(BehaviorConfig.self, "config/behavior.json")
        let old = AssistantEngine(mapping: mapping, behavior: behavior, now: at(0)).snapshot
        behavior.stopwatch.breakReminderMinutes = 10
        let engine = AssistantEngine(mapping: mapping, behavior: behavior, now: at(0), snapshot: old)
        XCTAssertEqual(engine.stopwatch.config.breakReminderMinutes, 10)
    }
}
