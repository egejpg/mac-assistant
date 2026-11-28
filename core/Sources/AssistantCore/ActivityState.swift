/// Karakterin gösterebileceği durumlar. Ham değerler config/*.json dosyalarındaki adlarla aynıdır.
public enum ActivityState: String, Codable, CaseIterable, Sendable {
    /// PDF, kitap, sunum okuyor (tarayıcıda eşleşmeyen sayfalar da buraya düşer)
    case reading
    /// Not alıyor / yazıyor (Notlar, Word, Goodnotes, Notion…)
    case writing
    case watching
    case listening
    /// Kronometre çalışıyor ya da pomodoro odakta
    case focus
    /// Kronometre duraklatıldı ya da pomodoro molası
    case onBreak = "break"
    case sleeping
    case neutral

    /// Ön plandaki uygulamadan türetilen durumlar. Bunlar arasındaki geçişler gecikmeli (debounce) yapılır.
    public var isActivity: Bool {
        switch self {
        case .reading, .writing, .watching, .listening, .neutral: return true
        case .focus, .onBreak, .sleeping: return false
        }
    }
}
