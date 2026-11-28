import Foundation

public enum TimerMode: String, Codable, Sendable {
    case stopwatch
    case pomodoro
}

/// config/behavior.json
public struct BehaviorConfig: Codable, Sendable, Equatable {
    public struct Reminders: Codable, Sendable, Equatable {
        /// Aynı işte (okuma/yazma) bu kadar dakika kesintisiz kalınca "longActivity" mesajı.
        public var longActivityMinutes: Double
        /// Uzun aktivite hatırlatmasının geçerli olduğu durumlar (varsayılan: okuma, yazma).
        public var longActivityStates: [ActivityState]?
        /// Bu aralıkla "personal" mesajlarından biri söylenir. 0 → kapalı.
        public var chatterMinutes: Double
    }

    public var version: Int
    public var switchDelaySeconds: Double
    public var idleSleepSeconds: Double
    public var idleSleepSecondsByState: [String: Double]?
    public var sleepExemptStates: [ActivityState]
    /// Menüde ilk seçili zamanlayıcı.
    public var defaultTimerMode: TimerMode
    public var stopwatch: StopwatchConfig
    public var pomodoro: PomodoroConfig
    /// Sınav geri sayımı (yoksa varsayılan: 30 gün).
    public var exams: ExamsConfig?
    /// Çalışma serisi (yoksa varsayılan: günde 10 dk).
    public var streak: StreakConfig?
    /// Haftalık özet (yoksa kapalı).
    public var weeklySummary: WeeklySummaryConfig?
    /// Sessiz saatler (yoksa kapalı).
    public var quietHours: QuietHoursConfig?
    /// Dokunma tepkisi (yoksa varsayılan: 20 sn bekleme).
    public var poke: PokeConfig?
    public var reminders: Reminders

    public var stateMachine: StateMachineConfig {
        StateMachineConfig(
            switchDelaySeconds: switchDelaySeconds,
            idleSleepSeconds: idleSleepSeconds,
            idleSleepSecondsByState: idleSleepSecondsByState,
            sleepExemptStates: Set(sleepExemptStates))
    }
}

public struct StreakConfig: Codable, Sendable, Equatable {
    /// Seriye sayılmak için bir günde gereken en az çalışma (dakika).
    public var minMinutes: Double
    public init(minMinutes: Double = 10) { self.minMinutes = minMinutes }
}

public struct WeeklySummaryConfig: Codable, Sendable, Equatable {
    /// 1 = pazartesi … 7 = pazar
    public var weekday: Int
    /// Bu saatten sonra (0–23)
    public var hour: Int
    public init(weekday: Int = 7, hour: Int = 18) { self.weekday = weekday; self.hour = hour }
}

public struct QuietHoursConfig: Codable, Sendable, Equatable {
    /// Başlangıç ve bitiş saati (0–23). start > end ise gece yarısını aşar (ör. 23 → 7).
    public var start: Int
    public var end: Int
    public init(start: Int = 0, end: Int = 7) { self.start = start; self.end = end }
}

public struct PokeConfig: Codable, Sendable, Equatable {
    public var cooldownSeconds: Double
    public init(cooldownSeconds: Double = 20) { self.cooldownSeconds = cooldownSeconds }
}

public enum ConfigLoader {
    /// Mac'te config/ klasörü uygulama paketine kaynak olarak kopyalanır: Bundle.main.url(forResource:withExtension:)
    public static func load<T: Decodable>(_ type: T.Type, from url: URL) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(contentsOf: url))
    }
}
