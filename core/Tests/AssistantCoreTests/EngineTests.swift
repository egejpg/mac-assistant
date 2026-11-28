import XCTest
@testable import AssistantCore

/// spec/engine-cases.json senaryolarını Swift motoruna karşı çalıştırır. JS tarafı (preview/tests/engine.test.js) aynı dosyayı kullanır.
final class EngineTests: XCTestCase {

    func testEngineScenarios() throws {
        let spec = try Repo.decode(ScenarioSpec.self, "spec/engine-cases.json")
        XCTAssertFalse(spec.scenarios.isEmpty)
        for s in spec.scenarios { try runScenario(spec, s) }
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

    func testStoreSavesExams() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("AssistantStoreTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = AssistantStore(directory: dir)
        let exams = [Exam(name: "Farmakoloji", date: "2026-12-15"), Exam(name: "Biyokimya", date: "2027-01-08")]
        try store.save(exams: exams)
        XCTAssertEqual(store.loadAll(now: at(0)).exams, exams)
    }
}
