import Foundation

// JS karşılığı: preview/js/core/exams.js — davranış değişirse ikisini birlikte güncelle
// ve spec/exam-cases.json ile spec/engine-cases.json'a senaryo ekle.
// Sınav geri sayımı. Tarihler "yyyy-aa-gg" metni; gün farkı saat diliminden bağımsız tamsayı aritmetiğiyle hesaplanır.

/// Kişinin eklediği bir sınav. Mac'te exams.json'da tutulur.
public struct Exam: Codable, Sendable, Equatable {
    public var name: String
    /// "yyyy-aa-gg"
    public var date: String

    public init(name: String, date: String) {
        self.name = name
        self.date = date
    }
}

/// config/behavior.json → "exams"
public struct ExamsConfig: Codable, Sendable, Equatable {
    /// En yakın sınav bu kadar gün içindeyse karakter günde bir kez geri sayımı söyler.
    public var remindWithinDays: Int

    public init(remindWithinDays: Int = 30) {
        self.remindWithinDays = remindWithinDays
    }
}

public enum ExamCalendar {
    /// "2026-12-05" → (2026, 12, 5) ya da geçersizse nil.
    public static func parse(_ key: String) -> (y: Int, m: Int, d: Int)? {
        let parts = key.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              parts.allSatisfy({ $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }),
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              (1...12).contains(m), (1...31).contains(d) else { return nil }
        return (y, m, d)
    }

    /// 1970-01-01'den bu yana gün sayısı (proleptik Gregoryen; Howard Hinnant'ın days_from_civil algoritması).
    public static func daysFromCivil(y: Int, m: Int, d: Int) -> Int {
        let yy = m <= 2 ? y - 1 : y
        let era = (yy >= 0 ? yy : yy - 399) / 400
        let yoe = yy - era * 400
        let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146097 + doe - 719468
    }

    /// daysFromCivil'in tersi: gün sayısı → (yıl, ay, gün) (Howard Hinnant'ın civil_from_days algoritması).
    public static func civilFromDays(_ z: Int) -> (y: Int, m: Int, d: Int) {
        let zz = z + 719468
        let era = (zz >= 0 ? zz : zz - 146096) / 146097
        let doe = zz - era * 146097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        return (yoe + era * 400 + (m <= 2 ? 1 : 0), m, d)
    }

    /// "2026-02-28" + 1 → "2026-03-01". Geçersiz anahtarda nil.
    public static func addDays(_ key: String, _ n: Int) -> String? {
        guard let c = parse(key) else { return nil }
        let r = civilFromDays(daysFromCivil(y: c.y, m: c.m, d: c.d) + n)
        func pad(_ v: Int, _ w: Int) -> String { let s = String(v); return String(repeating: "0", count: max(0, w - s.count)) + s }
        return "\(pad(r.y, 4))-\(pad(r.m, 2))-\(pad(r.d, 2))"
    }

    /// İki gün anahtarı arasındaki gün farkı (to - from); geçersiz anahtarda nil.
    public static func daysBetween(_ from: String, _ to: String) -> Int? {
        guard let a = parse(from), let b = parse(to) else { return nil }
        return daysFromCivil(y: b.y, m: b.m, d: b.d) - daysFromCivil(y: a.y, m: a.m, d: a.d)
    }

    /// Bugünden itibaren en yakın sınav (bugün dahil, geçmişler atlanır). Eşitlikte listedeki ilk sınav.
    public static func nextExam(_ exams: [Exam], today: String) -> (exam: Exam, days: Int)? {
        var best: (exam: Exam, days: Int)?
        for exam in exams {
            guard let days = daysBetween(today, exam.date), days >= 0 else { continue }
            if best == nil || days < best!.days { best = (exam, days) }
        }
        return best
    }

    /// Söylenecek geri sayım mesajı (olay adı + değerler) ya da nil.
    public static func message(_ exams: [Exam], today: String, withinDays: Int) -> (event: String, values: [String: String])? {
        guard let next = nextExam(exams, today: today), next.days <= withinDays else { return nil }
        let event = next.days == 0 ? "examToday" : next.days == 1 ? "examTomorrow" : "examCountdown"
        return (event, ["exam": next.exam.name, "days": String(next.days)])
    }
}
