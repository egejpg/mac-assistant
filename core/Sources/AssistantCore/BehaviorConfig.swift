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
    public var reminders: Reminders

    public var stateMachine: StateMachineConfig {
        StateMachineConfig(
            switchDelaySeconds: switchDelaySeconds,
            idleSleepSeconds: idleSleepSeconds,
            idleSleepSecondsByState: idleSleepSecondsByState,
            sleepExemptStates: Set(sleepExemptStates))
    }
}

public enum ConfigLoader {
    /// Mac'te config/ klasörü uygulama paketine kaynak olarak kopyalanır: Bundle.main.url(forResource:withExtension:)
    public static func load<T: Decodable>(_ type: T.Type, from url: URL) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(contentsOf: url))
    }
}
