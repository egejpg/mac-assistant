import Foundation

// JS karşılığı: preview/js/core/messages.js

/// config/messages.json
public struct MessagesConfig: Codable, Sendable, Equatable {
    public struct NotificationText: Codable, Sendable, Equatable {
        public var title: String
        public var body: String
    }

    public var version: Int
    public var events: [String: [String]]
    /// Sistem bildirimleri: tür → başlık/metin (yer tutucular {anahtar}).
    public var notifications: [String: NotificationText]?
    /// Arayüz metinleri (zamanlayıcı paneli, menü çubuğu, özet).
    public var ui: UIStrings?

    public init(version: Int, events: [String: [String]], notifications: [String: NotificationText]? = nil, ui: UIStrings? = nil) {
        self.version = version
        self.events = events
        self.notifications = notifications
        self.ui = ui
    }

    /// Bildirim metni, yer tutucuları doldurulmuş olarak.
    public func notification(kind: String, values: [String: String] = [:]) -> NotificationText? {
        guard let n = notifications?[kind] else { return nil }
        return NotificationText(title: Self.fill(n.title, values: values), body: Self.fill(n.body, values: values))
    }

    /// Olaydan rastgele bir cümle seçer ve {anahtar} yer tutucularını doldurur.
    public func pick<R: RandomNumberGenerator>(event: String, values: [String: String] = [:], using rng: inout R) -> String? {
        events[event]?.randomElement(using: &rng).map { Self.fill($0, values: values) }
    }

    public func pick(event: String, values: [String: String] = [:]) -> String? {
        var rng = SystemRandomNumberGenerator()
        return pick(event: event, values: values, using: &rng)
    }

    /// "{minutes} dakika" → "52 dakika". Bilinmeyen yer tutucular olduğu gibi kalır.
    public static func fill(_ template: String, values: [String: String]) -> String {
        values.reduce(template) { text, pair in
            text.replacingOccurrences(of: "{\(pair.key)}", with: pair.value)
        }
    }

    /// Saate göre selamlama olayı: morning / afternoon / evening / lateNight.
    public static func greetingEvent(hour: Int) -> String {
        switch hour {
        case 5..<12: return "morning"
        case 12..<18: return "afternoon"
        case 18..<23: return "evening"
        default: return "lateNight"
        }
    }
}
