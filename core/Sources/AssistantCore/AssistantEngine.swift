import Foundation

// JS karşılığı: preview/js/core/engine.js — davranış değişirse ikisini birlikte güncelle
// ve spec/engine-cases.json'a senaryo ekle.
//
// Uygulamanın beyni: eşleyici, durum makinesi, kronometre ve pomodoro'yu birlikte yürütür;
// ne zaman ne söyleneceğine, hangi bildirimin gösterileceğine ve hangi oturumun kaydedileceğine karar verir.
// Mac katmanı yalnızca girdi verir (öndeki uygulama, boşta süresi, menü komutları) ve dönen olayları uygular.
// Görsel geçiş (TransitionPlayer) ve rastgele cümle seçimi (MessagesConfig.pick) motorun dışındadır.
// Saat dışarıdan verilir (`now:`).

public enum EngineEvent: Sendable, Equatable {
    /// Mantıksal durum değişti.
    case stateChanged(from: ActivityState, to: ActivityState)
    /// Konuşma balonu: config/messages.json events[event]'ten bir cümle, yer tutucular values ile.
    case say(event: String, values: [String: String])
    /// Sistem bildirimi: config/messages.json notifications[kind].
    case notify(kind: String, values: [String: String])
    /// Oturum `focusLog`'a eklendi; diske yazılmalı.
    case sessionRecorded(FocusSession)

    /// spec/engine-cases.json'daki kısa hali: "say:wake", "notify:sessionSaved(minutes=60)", "session:600", "state:a->b".
    public var specDescription: String {
        func vals(_ v: [String: String]) -> String {
            v.isEmpty ? "" : "(" + v.keys.sorted().map { "\($0)=\(v[$0]!)" }.joined(separator: ",") + ")"
        }
        switch self {
        case let .stateChanged(from, to): return "state:\(from.rawValue)->\(to.rawValue)"
        case let .say(event, values): return "say:\(event)\(vals(values))"
        case let .notify(kind, values): return "notify:\(kind)\(vals(values))"
        case let .sessionRecorded(s):
            let sec = s.focusedSeconds
            return "session:\(sec == sec.rounded() ? String(Int(sec)) : String(sec))"
        }
    }

    static func speech(_ event: String, _ values: [String: String] = [:]) -> EngineEvent { .say(event: event, values: values) }
}

public enum TimerCommand: String, Codable, Sendable {
    case start, pause, resume, stop
}

/// Motorun diske yazılan durumu. Ayarlar kaydedilmez, her açılışta config'ten gelir.
/// Mac'te her zamanlayıcı komutundan sonra, dakikada bir ve kapanışta yazılır (`AssistantStore`).
public struct EngineSnapshot: Codable, Sendable, Equatable {
    public var version: Int
    public var timerMode: TimerMode
    public var lastTick: Date
    /// Günlük mesajların (sınav, seri) en son söylendiği gün ("yyyy-aa-gg").
    public var lastDailyDay: String?
    /// Haftalık özetin en son söylendiği haftanın pazartesisi.
    public var lastWeekly: String?
    /// "Saat geç oldu" mesajının en son söylendiği gece.
    public var lastBedtime: String?
    public var stopwatch: Stopwatch
    public var pomodoro: PomodoroTimer
}

/// Bir anın takvimdeki yeri: gün anahtarı, haftanın günü (1 = pazartesi … 7 = pazar) ve saat.
public struct LocalTime: Sendable, Equatable {
    public var day: String
    public var weekday: Int
    public var hour: Int

    public init(_ date: Date, calendar: Calendar) {
        day = FocusLog.dayKey(date, calendar: calendar)
        // Calendar.weekday: pazar = 1 … cumartesi = 7
        weekday = (calendar.component(.weekday, from: date) + 5) % 7 + 1
        hour = calendar.component(.hour, from: date)
    }
}

/// Süre metni kalıpları (config/messages.json → ui'nin bir kısmı).
public struct DurationTexts: Sendable, Equatable {
    public var minutes: String
    public var hours: String
    public var hoursMinutes: String

    public static let `default` = DurationTexts(minutes: "{m} dk", hours: "{h} sa", hoursMinutes: "{h} sa {m} dk")

    public init(minutes: String, hours: String, hoursMinutes: String) {
        self.minutes = minutes
        self.hours = hours
        self.hoursMinutes = hoursMinutes
    }

    public init(_ ui: UIStrings) {
        self.init(minutes: ui.minutes, hours: ui.hours, hoursMinutes: ui.hoursMinutes)
    }

    public func format(minutes total: Int) -> String {
        let t = max(0, total)
        let h = t / 60, m = t % 60
        if h == 0 { return MessagesConfig.fill(minutes, values: ["m": String(m)]) }
        return m == 0
            ? MessagesConfig.fill(hours, values: ["h": String(h)])
            : MessagesConfig.fill(hoursMinutes, values: ["h": String(h), "m": String(m)])
    }
}

public struct AssistantEngine: Sendable {
    private struct Stretch: Sendable {
        var state: ActivityState
        var since: Date
        var reminded = false
    }

    public let behavior: BehaviorConfig
    private let mapper: ActivityMapper
    public private(set) var machine: StateMachine
    public private(set) var stopwatch: Stopwatch
    public private(set) var pomodoro: PomodoroTimer
    public private(set) var timerMode: TimerMode
    /// Kayıtlı çalışma oturumları (ısı haritası). Diskten yüklenip buraya verilir; değişince olay gelir.
    public var focusLog: FocusLog
    /// Son tick'te öndeki uygulamadan çıkarılan aktivite.
    public private(set) var activity: ActivityState
    /// Sınavlar: kişi ekler/siler, arayüz burayı günceller (Mac'te exams.json).
    public var exams: [Exam]
    /// Gün, haftanın günü ve saat için takvim (varsayılan: sistem takvimi ve saat dilimi). Testler UTC verir.
    public let calendar: Calendar
    public let durationTexts: DurationTexts

    private var stretch: Stretch
    private var lastChatter: Date
    private var lastPoke: Date?
    /// Son tick anı: Mac uykusu / uygulama kapanması boşluğunu algılamak için.
    public private(set) var lastTick: Date
    private var lastDailyDay: String?
    private var lastWeekly: String?
    private var lastBedtime: String?
    /// Bu komut/tick'te bugünün seri eşiği aşıldıysa söylenecek kutlama (zamanlayıcı mesajlarından sonra).
    private var pendingStreak: EngineEvent?

    /// - Parameters:
    ///   - focusLog: diskten yüklenen oturum kaydı.
    ///   - snapshot: diskten yüklenen motor durumu (uygulama yeniden açıldığında). Ayarlar yine `behavior`'dan gelir.
    ///   - exams: diskten yüklenen sınavlar.
    ///   - durationTexts: süre metni kalıpları (`DurationTexts(messages.ui!)`); verilmezse varsayılan.
    public init(
        mapping: MappingConfig,
        behavior: BehaviorConfig,
        now: Date,
        focusLog: FocusLog = FocusLog(),
        snapshot: EngineSnapshot? = nil,
        exams: [Exam] = [],
        calendar: Calendar = .current,
        durationTexts: DurationTexts = .default,
        initialState: ActivityState = .neutral
    ) {
        self.behavior = behavior
        self.mapper = ActivityMapper(config: mapping)
        self.machine = StateMachine(config: behavior.stateMachine, initial: initialState)
        self.stopwatch = snapshot?.stopwatch.with(config: behavior.stopwatch) ?? Stopwatch(config: behavior.stopwatch)
        self.pomodoro = snapshot?.pomodoro.with(config: behavior.pomodoro) ?? PomodoroTimer(config: behavior.pomodoro)
        self.timerMode = snapshot?.timerMode ?? behavior.defaultTimerMode
        self.focusLog = focusLog
        self.activity = mapping.defaultState
        self.exams = exams
        self.calendar = calendar
        self.durationTexts = durationTexts
        self.stretch = Stretch(state: initialState, since: now)
        self.lastChatter = now
        self.lastTick = snapshot?.lastTick ?? now
        self.lastDailyDay = snapshot?.lastDailyDay
        self.lastWeekly = snapshot?.lastWeekly
        self.lastBedtime = snapshot?.lastBedtime
    }

    /// Diske yazılacak durum.
    public var snapshot: EngineSnapshot {
        EngineSnapshot(version: 1, timerMode: timerMode, lastTick: lastTick,
                       lastDailyDay: lastDailyDay, lastWeekly: lastWeekly, lastBedtime: lastBedtime,
                       stopwatch: stopwatch, pomodoro: pomodoro)
    }

    /// Mantıksal durum (durum makinesi).
    public var state: ActivityState { machine.current }

    /// Öndeki uygulama tarayıcı mı (sekme başlığını okumaya değer mi).
    public func isBrowser(_ input: ActivityInput) -> Bool { mapper.isBrowser(input) }

    public var timerSignal: TimerSignal {
        timerMode == .stopwatch ? stopwatch.signal : pomodoro.signal
    }

    /// Bir zamanlayıcı çalışıyor ya da duraklatılmış mı (mod değiştirilemez).
    public var timerBusy: Bool {
        stopwatch.isActive || pomodoro.phase != .idle
    }

    /// Açılışta, ilk tick'ten ÖNCE çağrılır: saate göre selam; ardından (sessiz saatte değilse) günün mesajları
    /// (sınav geri sayımı, seri hatırlatması) ve haftalık özet. Sessiz saatteyse bunlar sabaha kalır.
    public mutating func greet(hour: Int, now: Date) -> [EngineEvent] {
        let out: [EngineEvent] = [.speech(MessagesConfig.greetingEvent(hour: hour))]
        let t = LocalTime(now, calendar: calendar)
        if isQuiet(t.hour) {
            lastBedtime = nightKey(t) // selam zaten verildi; o gece ayrıca "uyusan mı" deme
            return out
        }
        return out + daily(t) + weekly(t)
    }

    /// Karaktere dokunuldu (çift tıklama): duruma göre kısa bir tepki. Bekleme süresi içinde tekrar konuşmaz.
    public mutating func poke(now: Date) -> [EngineEvent] {
        let cooldown = behavior.poke?.cooldownSeconds ?? 20
        if let last = lastPoke, now.timeIntervalSince(last) < cooldown { return [] }
        lastPoke = now
        switch machine.current {
        case .sleeping: return [.speech("pokeSleeping")]
        case .focus: return [.speech("pokeFocus")]
        default: return [.speech("poke")]
        }
    }

    /// - Returns: mod artık istenen mod mu (zamanlayıcı meşgulse değişmez).
    @discardableResult
    public mutating func setTimerMode(_ mode: TimerMode) -> Bool {
        if mode != timerMode && !timerBusy { timerMode = mode }
        return timerMode == mode
    }

    /// Kullanıcının zamanlayıcı komutu. Kronometrede `.resume` = `.start` (devam ettirir).
    public mutating func timer(_ command: TimerCommand, now: Date) -> [EngineEvent] {
        var out: [EngineEvent]
        switch timerMode {
        case .stopwatch:
            let raw: [StopwatchEvent]
            switch command {
            case .start, .resume: raw = stopwatch.start(now: now)
            case .pause: raw = stopwatch.pause(now: now)
            case .stop: raw = stopwatch.stop(now: now)
            }
            out = handle(raw, now: now)
        case .pomodoro:
            let raw: [PomodoroEvent]
            switch command {
            case .start: raw = pomodoro.start(now: now)
            case .resume: raw = pomodoro.resume(now: now)
            case .pause: raw = pomodoro.pause(now: now)
            case .stop: raw = pomodoro.stop(now: now)
            }
            out = handle(raw)
        }
        return out + flushStreak()
    }

    /// Her saniye çağrılır.
    /// - Parameters:
    ///   - input: öndeki uygulama (ve tarayıcıysa sekme başlığı)
    ///   - idleSeconds: klavye/fare kullanılmayan süre
    public mutating func tick(input: ActivityInput, idleSeconds: Double, now: Date) -> [EngineEvent] {
        // Boşluk: Mac uyudu ya da uygulama kapalıydı. Çalışan kronometre son tick anında molaya alınır,
        // aradaki süre sayılmaz. Boşluk otomatik kapanma süresini de aştıysa aşağıdaki tick oturumu kaydedip kapatır.
        let gapLimit = behavior.stopwatch.pauseOnGapSeconds ?? 0
        var pausedForGap = false
        if gapLimit > 0, now.timeIntervalSince(lastTick) > gapLimit, stopwatch.isRunning {
            stopwatch.pause(now: lastTick)
            pausedForGap = true
        }
        lastTick = now

        var events = handle(pomodoro.tick(now: now))
        events += handle(stopwatch.tick(now: now), now: now)
        events += flushStreak()
        if pausedForGap && stopwatch.isActive { events.append(.speech("gapPaused")) }

        activity = mapper.state(for: input)
        let prev = machine.current
        let current = machine.update(StateInput(activity: activity, idleSeconds: idleSeconds, timer: timerSignal), now: now)
        if current != prev {
            events.append(.stateChanged(from: prev, to: current))
            if prev == .sleeping { events.append(.speech("wake")) }
            stretch = Stretch(state: current, since: now)
        }

        events += reminders(state: current, now: now)
        return events
    }

    // MARK: - İç işler

    private func dayOf(_ date: Date) -> String { FocusLog.dayKey(date, calendar: calendar) }

    private func streak(today: String) -> (days: Int, today: Bool) {
        focusLog.streak(today: today, calendar: calendar, minMinutes: behavior.streak?.minMinutes ?? 10)
    }

    private mutating func record(_ session: FocusSession) -> [EngineEvent] {
        guard session.focusedSeconds > 0 else { return [] }
        let today = dayOf(session.end)
        let before = streak(today: today)
        focusLog.record(session)
        let after = streak(today: today)
        // Bugün eşik bu oturumla aşıldıysa ve seri 2+ günse kutla (zamanlayıcı mesajlarından sonra söylenir).
        if !before.today && after.today && after.days >= 2 {
            pendingStreak = .speech("streakUp", ["days": String(after.days)])
        }
        return [.sessionRecorded(session)]
    }

    private mutating func flushStreak() -> [EngineEvent] {
        defer { pendingStreak = nil }
        return pendingStreak.map { [$0] } ?? []
    }

    private mutating func handle(_ raw: [StopwatchEvent], now: Date) -> [EngineEvent] {
        var out: [EngineEvent] = []
        for ev in raw {
            switch ev {
            case .started:
                out.append(.speech("stopwatchStart"))
            case .stopped(let s):
                let recorded = record(s)
                out += recorded
                // 0 saniyelik oturum kaydedilmez; kısa oturum (quietUnderSeconds altı) kaydedilir ama sessizce.
                let quiet = behavior.stopwatch.quietUnderSeconds ?? 60
                guard !recorded.isEmpty, s.focusedSeconds >= quiet else { continue }
                let minutes = ["minutes": String(Int((s.focusedSeconds / 60).rounded(.down)))]
                out.append(.notify(kind: "sessionSaved", values: minutes))
                out.append(.speech("stopwatchStop", minutes))
            case .autoStopped(let s):
                out += record(s)
                out.append(.speech("autoStopped"))
            case .breakSuggested:
                let minutes = ["minutes": String(Int((stopwatch.elapsed(at: now) / 60).rounded(.down)))]
                out.append(.notify(kind: "breakSuggested", values: minutes))
                out.append(.speech("breakSuggested", minutes))
            case .resumed, .paused:
                break
            }
        }
        return out
    }

    private mutating func handle(_ raw: [PomodoroEvent]) -> [EngineEvent] {
        var out: [EngineEvent] = []
        for ev in raw {
            switch ev {
            case .focusStarted:
                out.append(.speech("focusStart"))
            case .focusCompleted(let s):
                out += record(s)
                out.append(.notify(kind: "focusCompleted", values: [:]))
                out.append(.speech("focusEnd"))
            case .focusAbandoned(let s):
                out += record(s)
            case .breakCompleted:
                out.append(.notify(kind: "breakCompleted", values: [:]))
                out.append(.speech("breakEnd"))
            case .breakStarted:
                break
            }
        }
        return out
    }

    private func isQuiet(_ hour: Int) -> Bool {
        guard let q = behavior.quietHours, q.start != q.end else { return false }
        return q.start < q.end ? (hour >= q.start && hour < q.end) : (hour >= q.start || hour < q.end)
    }

    /// Gecenin anahtarı: gece yarısını aşan sessiz saatlerde sabah saatleri bir önceki güne sayılır.
    private func nightKey(_ t: LocalTime) -> String {
        if let q = behavior.quietHours, q.start > q.end, t.hour < q.end {
            return ExamCalendar.addDays(t.day, -1) ?? t.day
        }
        return t.day
    }

    /// Günün mesajları (günde bir kez): sınav geri sayımı, seri hatırlatması.
    private mutating func daily(_ t: LocalTime) -> [EngineEvent] {
        guard t.day != lastDailyDay else { return [] }
        lastDailyDay = t.day
        var out: [EngineEvent] = []
        if let msg = ExamCalendar.message(exams, today: t.day, withinDays: behavior.exams?.remindWithinDays ?? 30) {
            out.append(.speech(msg.event, msg.values))
        }
        let s = streak(today: t.day)
        if !s.today && s.days >= 2 { out.append(.speech("streakKeep", ["days": String(s.days)])) }
        return out
    }

    /// Haftalık özet: ayarlanan gün ve saatten sonra haftada bir kez; o hafta hiç çalışılmadıysa susar.
    private mutating func weekly(_ t: LocalTime) -> [EngineEvent] {
        guard let cfg = behavior.weeklySummary, t.weekday == cfg.weekday, t.hour >= cfg.hour,
              let monday = ExamCalendar.addDays(t.day, -(t.weekday - 1)), monday != lastWeekly else { return [] }
        lastWeekly = monday
        let minutes = focusLog.dailyMinutes(calendar: calendar)
        func sum(from start: String) -> Int {
            (0..<7).reduce(0) { total, i in total + (ExamCalendar.addDays(start, i).flatMap { minutes[$0] } ?? 0) }
        }
        let week = sum(from: monday)
        guard week > 0 else { return [] }
        let prev = ExamCalendar.addDays(monday, -7).map { sum(from: $0) } ?? 0
        let fmt = durationTexts.format(minutes:)
        if prev > 0 && week > prev { return [.speech("weeklyUp", ["week": fmt(week), "diff": fmt(week - prev)])] }
        if prev > 0 && week < prev { return [.speech("weeklyDown", ["week": fmt(week)])] }
        return [.speech("weeklySummary", ["week": fmt(week)])]
    }

    private mutating func reminders(state: ActivityState, now: Date) -> [EngineEvent] {
        let t = LocalTime(now, calendar: calendar)
        // Sessiz saatler: yalnızca (uyanıksa) gecede bir "saat geç oldu"; diğer her şey susar, günlük mesajlar sabaha kalır.
        if isQuiet(t.hour) {
            guard state != .sleeping else { return [] }
            let night = nightKey(t)
            guard night != lastBedtime else { return [] }
            lastBedtime = night
            return [.speech("bedtime")]
        }
        guard state != .sleeping else { return [] }

        var out = daily(t) + weekly(t)
        let r = behavior.reminders
        let longStates = r.longActivityStates ?? [.reading, .writing]
        if r.longActivityMinutes > 0, longStates.contains(state), !stretch.reminded,
           now.timeIntervalSince(stretch.since) >= r.longActivityMinutes * 60 {
            stretch.reminded = true
            out.append(.speech("longActivity"))
        }
        if r.chatterMinutes > 0, now.timeIntervalSince(lastChatter) >= r.chatterMinutes * 60 {
            lastChatter = now
            out.append(.speech("personal"))
        }
        return out
    }
}
