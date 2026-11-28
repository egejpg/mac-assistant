import Foundation

// JS karşılığı: preview/js/core/focusLog.js

public struct HeatmapDay: Sendable, Equatable {
    public var key: String
    public var date: Date
    public var minutes: Int
    public var level: Int
}

/// Odak oturumlarının kaydı. JSONFileStore ile diske yazılır.
public struct FocusLog: Codable, Sendable, Equatable {
    public var sessions: [FocusSession]

    public init(sessions: [FocusSession] = []) {
        self.sessions = sessions
    }

    /// Sıfır süreli oturumları kaydetmez.
    public mutating func record(_ session: FocusSession) {
        guard session.focusedSeconds > 0 else { return }
        sessions.append(session)
    }

    /// "yyyy-MM-dd" (verilen takvimin saat dilimine göre).
    public static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        // String(format:) yerine: Windows'ta %d/%ld genişlikleri farklı, taşınabilir olsun.
        func pad(_ n: Int, _ width: Int) -> String {
            let s = String(n)
            return String(repeating: "0", count: max(0, width - s.count)) + s
        }
        return "\(pad(c.year ?? 0, 4))-\(pad(c.month ?? 0, 2))-\(pad(c.day ?? 0, 2))"
    }

    /// Gün → dakika. Oturum, başladığı güne yazılır.
    public func dailyMinutes(calendar: Calendar) -> [String: Int] {
        var seconds: [String: Double] = [:]
        for s in sessions {
            seconds[Self.dayKey(s.start, calendar: calendar), default: 0] += s.focusedSeconds
        }
        return seconds.mapValues { Int(($0 / 60).rounded(.down)) }
    }

    /// Çalışma serisi: günde en az `minMinutes` çalışılan ardışık günler.
    /// Bugün eşik geçildiyse seri bugünden geriye sayılır (`today == true`); geçilmediyse dünden geriye (seri hâlâ "yaşıyor").
    public func streak(today: String, calendar: Calendar, minMinutes: Double) -> (days: Int, today: Bool) {
        let minutes = dailyMinutes(calendar: calendar)
        func ok(_ key: String?) -> Bool { key.map { Double(minutes[$0] ?? 0) >= minMinutes } ?? false }
        let todayOK = ok(today)
        var key: String? = todayOK ? today : ExamCalendar.addDays(today, -1)
        var days = 0
        while ok(key) { days += 1; key = key.flatMap { ExamCalendar.addDays($0, -1) } }
        return (days, todayOK)
    }

    /// 0–4 arası yoğunluk (GitHub tarzı).
    public static func level(forMinutes m: Int) -> Int {
        switch m {
        case ..<1: return 0
        case ..<25: return 1
        case ..<50: return 2
        case ..<100: return 3
        default: return 4
        }
    }

    /// `endingAt` günü dahil geriye doğru weeks*7 gün; en eski gün başta.
    public func heatmapDays(endingAt end: Date, weeks: Int, calendar: Calendar) -> [HeatmapDay] {
        let minutes = dailyMinutes(calendar: calendar)
        let endDay = calendar.startOfDay(for: end)
        let count = max(0, weeks * 7)
        return (0..<count).reversed().compactMap { back in
            guard let date = calendar.date(byAdding: .day, value: -back, to: endDay) else { return nil }
            let key = Self.dayKey(date, calendar: calendar)
            let m = minutes[key] ?? 0
            return HeatmapDay(key: key, date: date, minutes: m, level: Self.level(forMinutes: m))
        }
    }
}
