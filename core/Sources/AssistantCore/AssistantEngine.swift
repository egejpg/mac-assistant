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
}

public enum TimerCommand: String, Codable, Sendable {
    case start, pause, resume, stop
}

/// Motorun diske yazılan durumu: zamanlayıcılar, mod ve son tick anı. Ayarlar kaydedilmez, her açılışta config'ten gelir.
/// Mac'te her zamanlayıcı komutundan sonra, dakikada bir ve kapanışta yazılır (`AssistantStore`).
public struct EngineSnapshot: Codable, Sendable, Equatable {
    public var version: Int
    public var timerMode: TimerMode
    public var lastTick: Date
    /// Sınav geri sayımının en son söylendiği gün ("yyyy-aa-gg"); aynı gün yeniden açılışta tekrar etmesin.
    public var lastExamDay: String?
    public var stopwatch: Stopwatch
    public var pomodoro: PomodoroTimer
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
    private var stretch: Stretch
    private var lastChatter: Date
    /// Son tick anı: Mac uykusu / uygulama kapanması boşluğunu algılamak için.
    public private(set) var lastTick: Date
    /// Sınavlar: kişi ekler/siler, arayüz burayı günceller (Mac'te exams.json).
    public var exams: [Exam]
    /// Gün hesabı için takvim (varsayılan: sistem takvimi ve saat dilimi). Testler UTC verir.
    public let calendar: Calendar
    private var lastExamDay: String?

    /// - Parameters:
    ///   - focusLog: diskten yüklenen oturum kaydı.
    ///   - snapshot: diskten yüklenen motor durumu (uygulama yeniden açıldığında). Ayarlar yine `behavior`'dan gelir.
    public init(
        mapping: MappingConfig,
        behavior: BehaviorConfig,
        now: Date,
        focusLog: FocusLog = FocusLog(),
        snapshot: EngineSnapshot? = nil,
        exams: [Exam] = [],
        calendar: Calendar = .current,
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
        self.stretch = Stretch(state: initialState, since: now)
        self.lastChatter = now
        self.lastTick = snapshot?.lastTick ?? now
        self.exams = exams
        self.calendar = calendar
        self.lastExamDay = snapshot?.lastExamDay
    }

    /// Diske yazılacak durum.
    public var snapshot: EngineSnapshot {
        EngineSnapshot(version: 1, timerMode: timerMode, lastTick: lastTick, lastExamDay: lastExamDay, stopwatch: stopwatch, pomodoro: pomodoro)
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

    /// Açılışta saate göre selam; ardından (bugün henüz söylenmediyse) sınav geri sayımı.
    public mutating func greet(hour: Int, now: Date) -> [EngineEvent] {
        [.say(event: MessagesConfig.greetingEvent(hour: hour), values: [:])] + examReminder(now: now)
    }

    /// - Returns: mod artık istenen mod mu (zamanlayıcı meşgulse değişmez).
    @discardableResult
    public mutating func setTimerMode(_ mode: TimerMode) -> Bool {
        if mode != timerMode && !timerBusy { timerMode = mode }
        return timerMode == mode
    }

    /// Kullanıcının zamanlayıcı komutu. Kronometrede `.resume` = `.start` (devam ettirir).
    public mutating func timer(_ command: TimerCommand, now: Date) -> [EngineEvent] {
        switch timerMode {
        case .stopwatch:
            let raw: [StopwatchEvent]
            switch command {
            case .start, .resume: raw = stopwatch.start(now: now)
            case .pause: raw = stopwatch.pause(now: now)
            case .stop: raw = stopwatch.stop(now: now)
            }
            return handle(raw, now: now)
        case .pomodoro:
            let raw: [PomodoroEvent]
            switch command {
            case .start: raw = pomodoro.start(now: now)
            case .resume: raw = pomodoro.resume(now: now)
            case .pause: raw = pomodoro.pause(now: now)
            case .stop: raw = pomodoro.stop(now: now)
            }
            return handle(raw)
        }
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
        if pausedForGap && stopwatch.isActive { events.append(.say(event: "gapPaused", values: [:])) }

        activity = mapper.state(for: input)
        let prev = machine.current
        let current = machine.update(StateInput(activity: activity, idleSeconds: idleSeconds, timer: timerSignal), now: now)
        if current != prev {
            events.append(.stateChanged(from: prev, to: current))
            if prev == .sleeping { events.append(.say(event: "wake", values: [:])) }
            stretch = Stretch(state: current, since: now)
        }

        events += reminders(state: current, now: now)
        return events
    }

    // MARK: - İç işler

    private mutating func record(_ session: FocusSession) -> [EngineEvent] {
        guard session.focusedSeconds > 0 else { return [] }
        focusLog.record(session)
        return [.sessionRecorded(session)]
    }

    private mutating func handle(_ raw: [StopwatchEvent], now: Date) -> [EngineEvent] {
        var out: [EngineEvent] = []
        for ev in raw {
            switch ev {
            case .started:
                out.append(.say(event: "stopwatchStart", values: [:]))
            case .stopped(let s):
                let recorded = record(s)
                out += recorded
                // 0 saniyelik oturum kaydedilmez; kısa oturum (quietUnderSeconds altı) kaydedilir ama sessizce.
                let quiet = behavior.stopwatch.quietUnderSeconds ?? 60
                guard !recorded.isEmpty, s.focusedSeconds >= quiet else { continue }
                let minutes = ["minutes": String(Int((s.focusedSeconds / 60).rounded(.down)))]
                out.append(.notify(kind: "sessionSaved", values: minutes))
                out.append(.say(event: "stopwatchStop", values: minutes))
            case .autoStopped(let s):
                out += record(s)
                out.append(.say(event: "autoStopped", values: [:]))
            case .breakSuggested:
                let minutes = ["minutes": String(Int((stopwatch.elapsed(at: now) / 60).rounded(.down)))]
                out.append(.notify(kind: "breakSuggested", values: minutes))
                out.append(.say(event: "breakSuggested", values: minutes))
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
                out.append(.say(event: "focusStart", values: [:]))
            case .focusCompleted(let s):
                out += record(s)
                out.append(.notify(kind: "focusCompleted", values: [:]))
                out.append(.say(event: "focusEnd", values: [:]))
            case .focusAbandoned(let s):
                out += record(s)
            case .breakCompleted:
                out.append(.notify(kind: "breakCompleted", values: [:]))
                out.append(.say(event: "breakEnd", values: [:]))
            case .breakStarted:
                break
            }
        }
        return out
    }

    /// Sınav geri sayımı: günde bir kez. Söylenecek bir şey olmasa da gün işaretlenir.
    private mutating func examReminder(now: Date) -> [EngineEvent] {
        let today = FocusLog.dayKey(now, calendar: calendar)
        guard today != lastExamDay else { return [] }
        lastExamDay = today
        let within = behavior.exams?.remindWithinDays ?? 30
        guard let msg = ExamCalendar.message(exams, today: today, withinDays: within) else { return [] }
        return [.say(event: msg.event, values: msg.values)]
    }

    private mutating func reminders(state: ActivityState, now: Date) -> [EngineEvent] {
        let r = behavior.reminders
        var out: [EngineEvent] = []
        if state != .sleeping { out += examReminder(now: now) }
        let longStates = r.longActivityStates ?? [.reading, .writing]
        if r.longActivityMinutes > 0, longStates.contains(state), !stretch.reminded,
           now.timeIntervalSince(stretch.since) >= r.longActivityMinutes * 60 {
            stretch.reminded = true
            out.append(.say(event: "longActivity", values: [:]))
        }
        if r.chatterMinutes > 0, state != .sleeping, now.timeIntervalSince(lastChatter) >= r.chatterMinutes * 60 {
            lastChatter = now
            out.append(.say(event: "personal", values: [:]))
        }
        return out
    }
}
