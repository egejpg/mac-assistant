import Foundation

// JS karşılığı: preview/js/core/stopwatch.js — davranış değişirse ikisini birlikte güncelle
// ve spec/stopwatch-cases.json'a senaryo ekle.
// İleri sayan çalışma kronometresi. Çalışırken karakter "odakta", duraklatılınca "molada".
// Saat dışarıdan verilir (`now:`).

public struct StopwatchConfig: Codable, Sendable, Equatable {
    /// Çalışılan süre bu kadar dakikanın her katına ulaştığında mola önerilir. 0 → kapalı.
    public var breakReminderMinutes: Double
    /// Bu kadar dakika duraklatılmış kalırsa oturum kendiliğinden kapanır. 0 → kapalı.
    public var autoStopPausedMinutes: Double
    /// Motor: tick'ler arası bu kadar saniyeden uzun boşlukta (Mac uyudu / uygulama kapalıydı)
    /// çalışan kronometreyi son tick anında molaya alır. nil ya da 0 → kapalı.
    public var pauseOnGapSeconds: Double?
    /// Motor: bundan kısa oturumlar kaydedilir ama karakter bir şey demez, bildirim de çıkmaz. nil → 60.
    public var quietUnderSeconds: Double?

    public init(breakReminderMinutes: Double = 50, autoStopPausedMinutes: Double = 30, pauseOnGapSeconds: Double? = 120, quietUnderSeconds: Double? = 60) {
        self.breakReminderMinutes = breakReminderMinutes
        self.autoStopPausedMinutes = autoStopPausedMinutes
        self.pauseOnGapSeconds = pauseOnGapSeconds
        self.quietUnderSeconds = quietUnderSeconds
    }
}

public enum StopwatchEvent: Sendable, Equatable {
    case started
    case resumed
    case paused
    case stopped(FocusSession)
    case autoStopped(FocusSession)
    case breakSuggested

    /// spec/stopwatch-cases.json'daki olay adları.
    public var type: String {
        switch self {
        case .started: return "started"
        case .resumed: return "resumed"
        case .paused: return "paused"
        case .stopped: return "stopped"
        case .autoStopped: return "autoStopped"
        case .breakSuggested: return "breakSuggested"
        }
    }

    public var session: FocusSession? {
        switch self {
        case .stopped(let s), .autoStopped(let s): return s
        default: return nil
        }
    }
}

/// Codable: uygulama kapanıp açılınca devam edebilsin diye diske yazılabilir.
public struct Stopwatch: Codable, Sendable, Equatable {
    public private(set) var config: StopwatchConfig
    /// Oturumun ilk başlatıldığı an.
    public private(set) var startedAt: Date?
    /// Çalışıyorsa son devam ettirildiği an.
    public private(set) var runningSince: Date?
    /// Duraklatıldıysa o an.
    public private(set) var pausedAt: Date?
    /// runningSince öncesinde biriken çalışma süresi.
    public private(set) var accumulated: Double = 0
    public private(set) var remindersSent = 0

    public init(config: StopwatchConfig) {
        self.config = config
    }

    public var isRunning: Bool { runningSince != nil }
    public var isActive: Bool { startedAt != nil }

    /// Kaydedilmiş durumu güncel ayarlarla kullanmak için (ayarlar kayıttan değil config'ten gelir).
    public func with(config: StopwatchConfig) -> Stopwatch {
        var copy = self
        copy.config = config
        return copy
    }

    public func elapsed(at now: Date) -> Double {
        accumulated + (runningSince.map { max(0, now.timeIntervalSince($0)) } ?? 0)
    }

    public var signal: TimerSignal {
        if isRunning { return .focus }
        if isActive { return .onBreak }
        return .inactive
    }

    /// Başlatır; duraklatılmışsa devam ettirir.
    @discardableResult
    public mutating func start(now: Date) -> [StopwatchEvent] {
        if isRunning { return [] }
        if isActive {
            runningSince = now
            pausedAt = nil
            return [.resumed]
        }
        reset()
        startedAt = now
        runningSince = now
        return [.started]
    }

    @discardableResult
    public mutating func pause(now: Date) -> [StopwatchEvent] {
        guard isRunning else { return [] }
        accumulated = elapsed(at: now)
        runningSince = nil
        pausedAt = now
        return [.paused]
    }

    @discardableResult
    public mutating func stop(now: Date) -> [StopwatchEvent] {
        guard isActive else { return [] }
        let s = session(endingAt: now)
        reset()
        return [.stopped(s)]
    }

    @discardableResult
    public mutating func tick(now: Date) -> [StopwatchEvent] {
        var events: [StopwatchEvent] = []
        let remind = config.breakReminderMinutes * 60
        if isRunning && remind > 0 {
            let due = Int((elapsed(at: now) / remind).rounded(.down))
            if due > remindersSent {
                remindersSent = due
                events.append(.breakSuggested)
            }
        }
        let autoStop = config.autoStopPausedMinutes * 60
        if !isRunning, isActive, autoStop > 0, let pausedAt, now.timeIntervalSince(pausedAt) >= autoStop {
            // Oturum, kullanıcının gerçekten bıraktığı anda (duraklattığında) biter.
            let s = session(endingAt: pausedAt)
            reset()
            events.append(.autoStopped(s))
        }
        return events
    }

    private func session(endingAt end: Date) -> FocusSession {
        FocusSession(start: startedAt ?? end, end: end, focusedSeconds: elapsed(at: end), completed: true)
    }

    private mutating func reset() {
        startedAt = nil
        runningSince = nil
        pausedAt = nil
        accumulated = 0
        remindersSent = 0
    }
}
