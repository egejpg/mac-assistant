import Foundation

// JS karşılığı: preview/js/core/pomodoro.js — davranış değişirse ikisini birlikte güncelle
// ve spec/pomodoro-cases.json'a senaryo ekle.
// Saat dışarıdan verilir (`now:`); zamanlayıcı kendi başına Date() çağırmaz.

public struct PomodoroConfig: Codable, Sendable, Equatable {
    public var focusMinutes: Double
    public var shortBreakMinutes: Double
    public var longBreakMinutes: Double
    /// Her kaç odakta bir uzun mola verileceği. 0 → hiç uzun mola yok.
    public var longBreakEvery: Int

    public init(focusMinutes: Double = 25, shortBreakMinutes: Double = 5, longBreakMinutes: Double = 15, longBreakEvery: Int = 4) {
        self.focusMinutes = focusMinutes
        self.shortBreakMinutes = shortBreakMinutes
        self.longBreakMinutes = longBreakMinutes
        self.longBreakEvery = longBreakEvery
    }
}

public enum PomodoroPhase: String, Codable, Sendable {
    case idle, focus, shortBreak, longBreak

    public var isBreak: Bool { self == .shortBreak || self == .longBreak }
}

public struct FocusSession: Codable, Sendable, Equatable {
    public var start: Date
    public var end: Date
    /// Isı haritasına yazılan süre: tamamlananlarda odak süresinin tamamı, yarıda kalanlarda geçen süre.
    public var focusedSeconds: Double
    public var completed: Bool

    public init(start: Date, end: Date, focusedSeconds: Double, completed: Bool) {
        self.start = start
        self.end = end
        self.focusedSeconds = focusedSeconds
        self.completed = completed
    }
}

public enum PomodoroEvent: Sendable, Equatable {
    case focusStarted
    case focusCompleted(FocusSession)
    case focusAbandoned(FocusSession)
    case breakStarted(PomodoroPhase)
    case breakCompleted

    /// spec/pomodoro-cases.json'daki olay adları.
    public var type: String {
        switch self {
        case .focusStarted: return "focusStarted"
        case .focusCompleted: return "focusCompleted"
        case .focusAbandoned: return "focusAbandoned"
        case .breakStarted: return "breakStarted"
        case .breakCompleted: return "breakCompleted"
        }
    }

    public var session: FocusSession? {
        switch self {
        case .focusCompleted(let s), .focusAbandoned(let s): return s
        default: return nil
        }
    }
}

/// Codable: uygulama kapanıp açılınca devam edebilsin diye diske yazılabilir.
public struct PomodoroTimer: Codable, Sendable, Equatable {
    public private(set) var config: PomodoroConfig
    public private(set) var phase: PomodoroPhase = .idle
    /// Çalışıyorsa bitiş anı.
    public private(set) var endsAt: Date?
    /// Duraklatılmışsa kalan süre.
    public private(set) var pausedRemaining: Double?
    public private(set) var focusStartedAt: Date?
    public private(set) var completedFocusCount = 0

    public init(config: PomodoroConfig) {
        self.config = config
    }

    public var isRunning: Bool { endsAt != nil }
    public var isPaused: Bool { pausedRemaining != nil }

    /// Kaydedilmiş durumu güncel ayarlarla kullanmak için (ayarlar kayıttan değil config'ten gelir).
    public func with(config: PomodoroConfig) -> PomodoroTimer {
        var copy = self
        copy.config = config
        return copy
    }

    public func duration(of phase: PomodoroPhase) -> Double {
        switch phase {
        case .focus: return config.focusMinutes * 60
        case .shortBreak: return config.shortBreakMinutes * 60
        case .longBreak: return config.longBreakMinutes * 60
        case .idle: return 0
        }
    }

    public func remaining(at now: Date) -> Double {
        if let endsAt { return max(0, endsAt.timeIntervalSince(now)) }
        if let pausedRemaining { return pausedRemaining }
        if phase == .idle { return duration(of: .focus) }
        return 0
    }

    public var signal: TimerSignal {
        if phase == .focus && isRunning { return .focus }
        if phase.isBreak { return .onBreak }
        return .inactive
    }

    /// Odak başlatır. Mola sırasında çağrılırsa molayı atlar.
    @discardableResult
    public mutating func start(now: Date) -> [PomodoroEvent] {
        guard phase != .focus else { return [] }
        phase = .focus
        endsAt = now.addingTimeInterval(duration(of: .focus))
        pausedRemaining = nil
        focusStartedAt = now
        return [.focusStarted]
    }

    @discardableResult
    public mutating func pause(now: Date) -> [PomodoroEvent] {
        guard let endsAt else { return [] }
        pausedRemaining = max(0, endsAt.timeIntervalSince(now))
        self.endsAt = nil
        return []
    }

    @discardableResult
    public mutating func resume(now: Date) -> [PomodoroEvent] {
        guard let pausedRemaining else { return [] }
        endsAt = now.addingTimeInterval(pausedRemaining)
        self.pausedRemaining = nil
        return []
    }

    /// Her şeyi durdurur. Odak yarıda kesildiyse geçen süre kadar bir oturum döner.
    @discardableResult
    public mutating func stop(now: Date) -> [PomodoroEvent] {
        var events: [PomodoroEvent] = []
        if phase == .focus {
            let focused = duration(of: .focus) - remaining(at: now)
            events.append(.focusAbandoned(FocusSession(
                start: focusStartedAt ?? now, end: now, focusedSeconds: focused, completed: false)))
        }
        phase = .idle
        endsAt = nil
        pausedRemaining = nil
        focusStartedAt = nil
        return events
    }

    /// Süresi dolan evreleri tamamlar. Mac uykudan uyanınca kaçırılan evreleri de sırayla işler.
    @discardableResult
    public mutating func tick(now: Date) -> [PomodoroEvent] {
        var events: [PomodoroEvent] = []
        while let endedAt = endsAt, now >= endedAt {
            if phase == .focus {
                completedFocusCount += 1
                let focus = duration(of: .focus)
                events.append(.focusCompleted(FocusSession(
                    start: focusStartedAt ?? endedAt.addingTimeInterval(-focus),
                    end: endedAt, focusedSeconds: focus, completed: true)))
                let every = config.longBreakEvery
                let next: PomodoroPhase = every > 0 && completedFocusCount % every == 0 ? .longBreak : .shortBreak
                phase = next
                endsAt = endedAt.addingTimeInterval(duration(of: next))
                focusStartedAt = nil
                events.append(.breakStarted(next))
            } else {
                phase = .idle
                endsAt = nil
                events.append(.breakCompleted)
            }
        }
        return events
    }
}
