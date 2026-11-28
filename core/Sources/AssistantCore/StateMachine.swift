import Foundation

// JS karşılığı: preview/js/core/stateMachine.js — davranış değişirse ikisini birlikte güncelle
// ve spec/state-machine-cases.json'a senaryo ekle.

public struct StateMachineConfig: Codable, Sendable, Equatable {
    /// Aktivite→aktivite geçişinin uygulanması için hedefin kesintisiz sürmesi gereken süre.
    public var switchDelaySeconds: Double
    /// Bu kadar süre klavye/fare kullanılmazsa karakter uyur.
    public var idleSleepSeconds: Double
    /// Durum bazında farklı uyku eşiği (ör. PDF okurken fare uzun süre kıpırdamaz). Anahtar: durum adı.
    public var idleSleepSecondsByState: [String: Double]?
    /// Boşta kalınsa da uyumayan durumlar (video izlemek, müzik dinlemek).
    public var sleepExemptStates: Set<ActivityState>

    public init(
        switchDelaySeconds: Double,
        idleSleepSeconds: Double,
        idleSleepSecondsByState: [String: Double]? = nil,
        sleepExemptStates: Set<ActivityState>
    ) {
        self.switchDelaySeconds = switchDelaySeconds
        self.idleSleepSeconds = idleSleepSeconds
        self.idleSleepSecondsByState = idleSleepSecondsByState
        self.sleepExemptStates = sleepExemptStates
    }

    /// Bu aktivitede uyumak için gereken boşta süresi; hiç uyumuyorsa nil.
    public func sleepThreshold(for activity: ActivityState) -> Double? {
        if sleepExemptStates.contains(activity) { return nil }
        return idleSleepSecondsByState?[activity.rawValue] ?? idleSleepSeconds
    }
}

/// Zamanlayıcıdan (kronometre ya da pomodoro) durum makinesine giden sinyal.
public enum TimerSignal: String, Codable, Sendable {
    case inactive = "none"
    case focus
    case onBreak = "break"
}

public struct StateInput: Sendable, Equatable {
    public var activity: ActivityState
    public var idleSeconds: Double
    public var timer: TimerSignal

    public init(activity: ActivityState, idleSeconds: Double = 0, timer: TimerSignal = .inactive) {
        self.activity = activity
        self.idleSeconds = idleSeconds
        self.timer = timer
    }
}

public struct StateMachine: Sendable {
    public struct Pending: Sendable, Equatable {
        public var state: ActivityState
        public var since: Date
    }

    public let config: StateMachineConfig
    public private(set) var current: ActivityState
    public private(set) var pending: Pending?

    public init(config: StateMachineConfig, initial: ActivityState = .neutral) {
        self.config = config
        self.current = initial
    }

    /// Girdiye göre olması gereken durum (gecikme uygulanmadan).
    /// Öncelik: zamanlayıcı > uyku > aktivite.
    public func target(for input: StateInput) -> ActivityState {
        switch input.timer {
        case .focus: return .focus
        case .onBreak: return .onBreak
        case .inactive: break
        }
        if let threshold = config.sleepThreshold(for: input.activity), input.idleSeconds >= threshold {
            return .sleeping
        }
        return input.activity
    }

    @discardableResult
    public mutating func update(_ input: StateInput, now: Date) -> ActivityState {
        let target = target(for: input)

        if target == current {
            pending = nil
            return current
        }

        // Zamanlayıcı, uyku ve uyanma anında; yalnızca aktivite→aktivite geçişleri gecikmeli.
        if !current.isActivity || !target.isActivity {
            current = target
            pending = nil
            return current
        }

        if pending?.state != target {
            pending = Pending(state: target, since: now)
        }
        if let pending, now.timeIntervalSince(pending.since) >= config.switchDelaySeconds {
            current = target
            self.pending = nil
        }
        return current
    }
}
