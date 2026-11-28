import XCTest
@testable import AssistantCore

final class ConfigTests: XCTestCase {
    func testAllConfigFilesDecode() throws {
        _ = try Repo.decode(MappingConfig.self, "config/app-mapping.json")
        _ = try Repo.decode(BehaviorConfig.self, "config/behavior.json")
        _ = try Repo.decode(AnimationConfig.self, "config/animations.json")
        _ = try Repo.decode(MessagesConfig.self, "config/messages.json")
    }

    func testEveryStateHasAnimation() throws {
        let anim = try Repo.decode(AnimationConfig.self, "config/animations.json")
        for state in ActivityState.allCases {
            let spec = try XCTUnwrap(anim.spec(for: state), "animasyon yok: \(state.rawValue)")
            XCTAssertGreaterThan(spec.frames, 0, state.rawValue)
        }
    }

    /// Sekiz durumun da sprite şeridi olmalı: genişlik = kare sayısı × 128, yükseklik = 128, RGBA,
    /// ve kare başına süre listesi kare sayısıyla uyuşmalı.
    func testSpriteSheetsMatchConfig() throws {
        let frame = 128
        let anim = try Repo.decode(AnimationConfig.self, "config/animations.json")
        XCTAssertEqual(anim.frameWidth, frame)
        XCTAssertEqual(anim.frameHeight, frame)
        for state in ActivityState.allCases {
            let name = state.rawValue
            let spec = try XCTUnwrap(anim.spec(for: state), "\(name): animations.json'da yok")
            let url = Repo.url("assets/\(spec.sheet)")
            guard FileManager.default.fileExists(atPath: url.path) else {
                XCTFail("\(name): \(spec.sheet) bulunamadı"); continue
            }
            let png = [UInt8](try Data(contentsOf: url))
            XCTAssertEqual(Array(png[1..<4]), Array("PNG".utf8), "\(name): PNG değil")
            func be32(_ i: Int) -> Int { png[i..<i + 4].reduce(0) { $0 << 8 | Int($1) } }
            XCTAssertEqual(be32(16), spec.frames * frame, "\(name): genişlik")
            XCTAssertEqual(be32(20), frame, "\(name): yükseklik")
            XCTAssertEqual(png[25], 6, "\(name): RGBA olmalı")
            XCTAssertEqual(spec.durationsMs?.count, spec.frames, "\(name): durationsMs uzunluğu kare sayısıyla uyuşmalı")
        }
    }

    /// Geçiş bulutu: durumlardan ayrı "transition" anahtarı, genişlik = kare × 128, yükseklik = 128, RGBA.
    func testTransitionSheetMatchesConfig() throws {
        let frame = 128
        let anim = try Repo.decode(AnimationConfig.self, "config/animations.json")
        XCTAssertNil(anim.states["transition"], "transition bir durum değil")
        let tr = try XCTUnwrap(anim.transition, "animations.json'da transition yok")
        let sheet = try XCTUnwrap(tr.sheet)
        let url = Repo.url("assets/\(sheet)")
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), "\(sheet) bulunamadı")
        let png = [UInt8](try Data(contentsOf: url))
        func be32(_ i: Int) -> Int { png[i..<i + 4].reduce(0) { $0 << 8 | Int($1) } }
        XCTAssertEqual(be32(16), tr.frames * frame, "genişlik")
        XCTAssertEqual(be32(20), frame, "yükseklik")
        XCTAssertEqual(png[25], 6, "RGBA olmalı")
        XCTAssertEqual(tr.durationsMs, [70, 110, 100, 90])
        XCTAssertTrue((1..<tr.frames).contains(tr.swapAtFrame))
        // Her durum tam olarak bir duruş grubunda.
        let grouped = tr.postures.values.flatMap { $0 }
        XCTAssertEqual(grouped.count, ActivityState.allCases.count)
        XCTAssertEqual(Set(grouped), Set(ActivityState.allCases))
    }

    func testNeutralBlinkTiming() throws {
        let anim = try Repo.decode(AnimationConfig.self, "config/animations.json")
        let spec = try XCTUnwrap(anim.spec(for: .neutral))
        XCTAssertEqual([0, 2.19, 2.21, 2.3, 2.42, 2.47].map { spec.frameIndex(at: $0, defaultFps: anim.defaultFps) }, [0, 0, 1, 2, 3, 0])
    }

    func testEveryGreetingEventHasMessages() throws {
        let messages = try Repo.decode(MessagesConfig.self, "config/messages.json")
        let required = ["morning", "afternoon", "evening", "lateNight",
                        "stopwatchStart", "stopwatchStop", "breakSuggested", "autoStopped",
                        "focusStart", "focusEnd", "breakEnd", "wake", "longActivity", "personal"]
        for event in required {
            XCTAssertFalse(messages.events[event, default: []].isEmpty, "mesaj yok: \(event)")
        }
    }

    func testBehaviorBuildsStateMachineConfig() throws {
        let behavior = try Repo.decode(BehaviorConfig.self, "config/behavior.json")
        let sm = behavior.stateMachine
        XCTAssertNil(sm.sleepThreshold(for: .watching), "video izlerken uyumaz")
        XCTAssertEqual(sm.sleepThreshold(for: .neutral), behavior.idleSleepSeconds)
        XCTAssertGreaterThan(sm.sleepThreshold(for: .reading) ?? 0, behavior.idleSleepSeconds, "PDF okurken daha geç uyur")
        XCTAssertEqual(behavior.defaultTimerMode, .stopwatch)
    }
}

final class AnimationTests: XCTestCase {
    func testFixedFpsLoops() {
        let spec = AnimationSpec(sheet: "x", frames: 4, fps: 4, loop: true)
        XCTAssertEqual(spec.frameIndex(at: 0, defaultFps: 6), 0)
        XCTAssertEqual(spec.frameIndex(at: 0.26, defaultFps: 6), 1)
        XCTAssertEqual(spec.frameIndex(at: 0.99, defaultFps: 6), 3)
        XCTAssertEqual(spec.frameIndex(at: 1.0, defaultFps: 6), 0)
    }

    func testNonLoopingHoldsLastFrame() {
        XCTAssertEqual(AnimationSpec(sheet: "x", frames: 4, fps: 4, loop: false).frameIndex(at: 10, defaultFps: 6), 3)
    }

    func testPerFrameDurations() {
        let spec = AnimationSpec(sheet: "x", frames: 3, loop: true, durationsMs: [100, 500, 100])
        XCTAssertEqual(spec.frameIndex(at: 0.05, defaultFps: 6), 0)
        XCTAssertEqual(spec.frameIndex(at: 0.3, defaultFps: 6), 1)
        XCTAssertEqual(spec.frameIndex(at: 0.65, defaultFps: 6), 2)
    }

    func testFallsBackToDefaultFps() {
        XCTAssertEqual(AnimationSpec(sheet: "x", frames: 2).frameIndex(at: 0.6, defaultFps: 2), 1)
    }
}

final class FocusLogTests: XCTestCase {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Istanbul")!
        return c
    }

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    func testDailyMinutesAndHeatmap() {
        var log = FocusLog()
        let start = date(2026, 11, 28, 10)
        log.record(FocusSession(start: start, end: start.addingTimeInterval(1500), focusedSeconds: 1500, completed: true))
        log.record(FocusSession(start: start.addingTimeInterval(3600), end: start.addingTimeInterval(4200), focusedSeconds: 600, completed: false))
        log.record(FocusSession(start: start, end: start, focusedSeconds: 0, completed: false))
        XCTAssertEqual(log.sessions.count, 2, "sıfır süreli oturum kaydedilmez")

        XCTAssertEqual(log.dailyMinutes(calendar: calendar)["2026-11-28"], 35)

        let days = log.heatmapDays(endingAt: date(2026, 11, 28, 23), weeks: 2, calendar: calendar)
        XCTAssertEqual(days.count, 14)
        XCTAssertEqual(days.last?.key, "2026-11-28")
        XCTAssertEqual(days.last?.minutes, 35)
        XCTAssertEqual(days.last?.level, 2)
        XCTAssertEqual(days.first?.key, "2026-11-15")
    }

    func testLevels() {
        XCTAssertEqual([0, 1, 24, 25, 49, 50, 99, 100].map(FocusLog.level(forMinutes:)), [0, 1, 1, 2, 2, 3, 3, 4])
    }
}

final class NotebookTests: XCTestCase {
    func testAddUpdateDeleteAndSort() {
        var book = Notebook()
        XCTAssertNil(book.add("   \n", now: at(0)), "boş not eklenmez")
        let a = book.add("  süt al  ", now: at(10))!
        let b = book.add("toplantı 15:00", now: at(20))!
        XCTAssertEqual(a.text, "süt al")
        XCTAssertEqual(book.sorted.map(\.id), [b.id, a.id])

        XCTAssertTrue(book.update(id: a.id, text: "süt ve ekmek al", now: at(30)))
        XCTAssertEqual(book.sorted.first?.text, "süt ve ekmek al")

        XCTAssertTrue(book.delete(id: b.id))
        XCTAssertFalse(book.delete(id: b.id))
        XCTAssertEqual(book.notes.count, 1)
    }
}

final class JSONFileStoreTests: XCTestCase {
    func testRoundTripAndMissingFile() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AssistantCoreTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = JSONFileStore<Notebook>(url: dir.appendingPathComponent("nested").appendingPathComponent("notes.json"))

        XCTAssertNil(try store.load())

        var book = Notebook()
        book.add("İlk not 🎉", now: at(1_700_000_000))
        try store.save(book)
        XCTAssertEqual(try store.load(), book)
    }

    func testStopwatchPersists() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AssistantCoreTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = JSONFileStore<Stopwatch>(url: dir.appendingPathComponent("stopwatch.json"))

        var sw = Stopwatch(config: StopwatchConfig())
        sw.start(now: at(1_700_000_000))
        sw.pause(now: at(1_700_000_600))
        try store.save(sw)
        var restored = try XCTUnwrap(try store.load())
        XCTAssertEqual(restored.elapsed(at: at(1_700_009_999)), 600, accuracy: 1e-9)
        restored.start(now: at(1_700_001_000))
        XCTAssertEqual(restored.elapsed(at: at(1_700_001_060)), 660, accuracy: 1e-9)
    }

    func testPomodoroTimerPersists() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AssistantCoreTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = JSONFileStore<PomodoroTimer>(url: dir.appendingPathComponent("pomodoro.json"))

        var timer = PomodoroTimer(config: PomodoroConfig())
        timer.start(now: at(1_700_000_000))
        try store.save(timer)
        let restored = try XCTUnwrap(try store.load())
        XCTAssertEqual(restored.remaining(at: at(1_700_000_600)), 900, accuracy: 1e-9)
    }
}

final class MessagesTests: XCTestCase {
    func testGreetingEvent() {
        XCTAssertEqual([4, 5, 11, 12, 17, 18, 22, 23].map(MessagesConfig.greetingEvent(hour:)),
                       ["lateNight", "morning", "morning", "afternoon", "afternoon", "evening", "evening", "lateNight"])
    }

    func testPick() {
        let config = MessagesConfig(version: 1, events: ["a": ["x", "y"], "empty": []])
        var rng = SplitMix64(seed: 42)
        let picked = config.pick(event: "a", using: &rng)
        XCTAssertTrue(["x", "y"].contains(picked ?? ""))
        XCTAssertNil(config.pick(event: "empty", using: &rng))
        XCTAssertNil(config.pick(event: "missing", using: &rng))
    }

    func testTemplateFill() {
        let config = MessagesConfig(version: 1, events: ["t": ["{minutes} dk, {missing}"]])
        XCTAssertEqual(config.pick(event: "t", values: ["minutes": "52"]), "52 dk, {missing}")
    }

    func testNotificationText() {
        let config = MessagesConfig(version: 1, events: [:], notifications: ["x": .init(title: "Başlık", body: "{minutes} dk")])
        XCTAssertEqual(config.notification(kind: "x", values: ["minutes": "5"]), .init(title: "Başlık", body: "5 dk"))
        XCTAssertNil(config.notification(kind: "yok"))
    }
}
