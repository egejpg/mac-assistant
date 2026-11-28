import Foundation

// JS karşılığı: preview/js/core/display.js — davranış değişirse ikisini birlikte güncelle
// ve spec/display-cases.json'a senaryo ekle.
// Ekranda görünen yazılar: zamanlayıcı paneli, menü çubuğu, çalışma özeti. Metinler config/messages.json → ui.

/// config/messages.json → "ui"
public struct UIStrings: Codable, Sendable, Equatable {
    public struct StopwatchTexts: Codable, Sendable, Equatable {
        public var ready, running, paused, start, resume, pause, stop, meta, menuBar: String
    }
    public struct PomodoroTexts: Codable, Sendable, Equatable {
        public var idle, focus, shortBreak, longBreak, pausedSuffix: String
        public var start, skipBreak, pause, resume, stop, meta, menuBar: String

        func phase(_ p: PomodoroPhase) -> String {
            switch p {
            case .idle: return idle
            case .focus: return focus
            case .shortBreak: return shortBreak
            case .longBreak: return longBreak
            }
        }
    }
    public var stopwatch: StopwatchTexts
    public var pomodoro: PomodoroTexts
    public var summary: String
    /// Seri 2+ gün ise özete eklenir (" · 🔥 {days} gün seri").
    public var streakSuffix: String?
    public var minutes: String
    public var hours: String
    public var hoursMinutes: String
}

public enum DisplayFormat {
    /// Kayan nokta artığı (ör. 1499.9999998) yuvarlamayı bir saniye kaydırmasın.
    private static let eps = 1e-6

    private static func pad(_ n: Int) -> String { n < 10 ? "0\(n)" : String(n) }

    /// İleri sayan süre: "00:00", "59:59", "1:02:05".
    public static func elapsed(_ seconds: Double) -> String {
        let s = max(0, Int((seconds + eps).rounded(.down)))
        let h = s / 3600, m = (s % 3600) / 60, x = s % 60
        return h > 0 ? "\(h):\(pad(m)):\(pad(x))" : "\(pad(m)):\(pad(x))"
    }

    /// Geri sayım (yukarı yuvarlanır, 0'a ancak bitince iner): "25:00", "00:01".
    public static func countdown(_ seconds: Double) -> String {
        let s = max(0, Int((seconds - eps).rounded(.up)))
        return "\(pad(s / 60)):\(pad(s % 60))"
    }

    /// Dakika → "52 dk", "1 sa", "2 sa 15 dk".
    public static func minutes(_ minutes: Double, ui: UIStrings) -> String {
        let total = max(0, Int(minutes.rounded(.down)))
        let h = total / 60, m = total % 60
        if h == 0 { return MessagesConfig.fill(ui.minutes, values: ["m": String(m)]) }
        return m == 0
            ? MessagesConfig.fill(ui.hours, values: ["h": String(h)])
            : MessagesConfig.fill(ui.hoursMinutes, values: ["h": String(h), "m": String(m)])
    }
}

public struct TimerButton: Sendable, Equatable {
    public var label: String
    public var enabled: Bool
    /// `AssistantEngine.timer(_:now:)`'a verilecek komut.
    public var command: TimerCommand

    /// spec'teki kısa hali: "Başlat|on".
    public var specDescription: String { "\(label)|\(enabled ? "on" : "off")" }
}

/// Zamanlayıcı panelinin ve menü çubuğunun içeriği.
public struct TimerView: Sendable, Equatable {
    public var mode: TimerMode
    public var phase: String
    public var time: String
    public var meta: String
    /// Menü çubuğunda gösterilecek süre; nil → zamanlayıcı boşta, gösterme.
    public var menuBar: String?
    public var start: TimerButton
    public var pause: TimerButton
    public var stop: TimerButton
    /// Zamanlayıcı meşgul: mod değiştirilemez.
    public var modeLocked: Bool
}

extension AssistantEngine {
    public func timerView(ui: UIStrings, now: Date) -> TimerView {
        func num(_ d: Double) -> String { d == d.rounded() ? String(Int(d)) : String(d) }
        switch timerMode {
        case .stopwatch:
            let sw = stopwatch, t = ui.stopwatch, c = behavior.stopwatch
            let time = DisplayFormat.elapsed(sw.elapsed(at: now))
            return TimerView(
                mode: .stopwatch,
                phase: sw.isRunning ? t.running : sw.isActive ? t.paused : t.ready,
                time: time,
                meta: MessagesConfig.fill(t.meta, values: ["reminder": num(c.breakReminderMinutes), "autoStop": num(c.autoStopPausedMinutes)]),
                menuBar: sw.isActive ? MessagesConfig.fill(t.menuBar, values: ["time": time]) : nil,
                start: TimerButton(label: sw.isActive ? t.resume : t.start, enabled: !sw.isRunning, command: .start),
                pause: TimerButton(label: t.pause, enabled: sw.isRunning, command: .pause),
                stop: TimerButton(label: t.stop, enabled: sw.isActive, command: .stop),
                modeLocked: timerBusy)
        case .pomodoro:
            let p = pomodoro, t = ui.pomodoro, c = behavior.pomodoro
            let time = DisplayFormat.countdown(p.remaining(at: now))
            return TimerView(
                mode: .pomodoro,
                phase: t.phase(p.phase) + (p.isPaused ? t.pausedSuffix : ""),
                time: time,
                meta: MessagesConfig.fill(t.meta, values: [
                    "focus": num(c.focusMinutes), "short": num(c.shortBreakMinutes), "every": String(c.longBreakEvery),
                    "long": num(c.longBreakMinutes), "done": String(p.completedFocusCount),
                ]),
                menuBar: p.phase != .idle ? MessagesConfig.fill(t.menuBar, values: ["time": time]) : nil,
                start: TimerButton(label: p.phase == .idle || p.phase == .focus ? t.start : t.skipBreak, enabled: p.phase != .focus, command: .start),
                pause: TimerButton(label: p.isPaused ? t.resume : t.pause, enabled: p.isRunning || p.isPaused, command: p.isPaused ? .resume : .pause),
                stop: TimerButton(label: t.stop, enabled: p.phase != .idle, command: .stop),
                modeLocked: timerBusy)
        }
    }
}

/// Çalışma özeti: bugün, bu hafta (pazartesiden bugüne) ve toplam oturum.
public struct FocusSummary: Sendable, Equatable {
    public var todayMinutes: Int
    public var weekMinutes: Int
    public var sessions: Int
    public var streak: Int
    public var text: String

    public init(log: FocusLog, today: Date, calendar: Calendar, ui: UIStrings, streakMinMinutes: Double = 10) {
        let minutes = log.dailyMinutes(calendar: calendar)
        let todayStart = calendar.startOfDay(for: today)
        // weekday: pazar = 1 … cumartesi = 7 → pazartesiden bu yana geçen gün.
        let mondayIndex = (calendar.component(.weekday, from: todayStart) + 5) % 7
        var week = 0
        for back in 0...mondayIndex {
            if let d = calendar.date(byAdding: .day, value: -back, to: todayStart) {
                week += minutes[FocusLog.dayKey(d, calendar: calendar)] ?? 0
            }
        }
        todayMinutes = minutes[FocusLog.dayKey(todayStart, calendar: calendar)] ?? 0
        weekMinutes = week
        sessions = log.sessions.count
        streak = log.streak(today: FocusLog.dayKey(todayStart, calendar: calendar), calendar: calendar, minMinutes: streakMinMinutes).days
        var text = MessagesConfig.fill(ui.summary, values: [
            "today": DisplayFormat.minutes(Double(todayMinutes), ui: ui),
            "week": DisplayFormat.minutes(Double(week), ui: ui),
            "sessions": String(sessions),
        ])
        if streak >= 2, let suffix = ui.streakSuffix {
            text += MessagesConfig.fill(suffix, values: ["days": String(streak)])
        }
        self.text = text
    }
}
