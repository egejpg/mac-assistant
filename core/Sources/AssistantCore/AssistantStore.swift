import Foundation

/// Uygulamanın kalıcı verisi: tek bir klasörde üç JSON dosyası.
/// Mac'te klasör `~/Library/Application Support/MacAssistant/`.
///
/// - `notes.json`: not defteri
/// - `focus-log.json`: çalışma oturumları (ısı haritası)
/// - `engine.json`: motor durumu (zamanlayıcılar, mod, son tick)
///
/// Bozuk bir dosya uygulamayı açılmaz hale getirmez: dosya `<ad>.bozuk-<zaman>.json` olarak kenara alınır,
/// varsayılan değerle devam edilir ve `recovered` listesine eklenir (kullanıcıya söylenebilir, veri silinmez).
public struct AssistantStore: Sendable {
    public enum File: String, CaseIterable, Sendable {
        case notes = "notes.json"
        case focusLog = "focus-log.json"
        case engine = "engine.json"
    }

    public struct Loaded: Sendable {
        public var notebook: Notebook
        public var focusLog: FocusLog
        public var engine: EngineSnapshot?
        /// Bozuk olduğu için kenara alınan dosyaların yeni adları.
        public var recovered: [String]
    }

    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public func url(_ file: File) -> URL {
        directory.appendingPathComponent(file.rawValue)
    }

    /// Hepsini yükler. Dosya yoksa varsayılan değer; bozuksa kenara alıp varsayılan değer.
    /// - Parameter now: kenara alınan dosyanın adındaki zaman damgası için.
    public func loadAll(now: Date) -> Loaded {
        var recovered: [String] = []
        let notebook = load(Notebook.self, .notes, now: now, recovered: &recovered) ?? Notebook()
        let focusLog = load(FocusLog.self, .focusLog, now: now, recovered: &recovered) ?? FocusLog()
        let engine = load(EngineSnapshot.self, .engine, now: now, recovered: &recovered)
        return Loaded(notebook: notebook, focusLog: focusLog, engine: engine, recovered: recovered)
    }

    public func save(_ notebook: Notebook) throws { try JSONFileStore<Notebook>(url: url(.notes)).save(notebook) }
    public func save(_ focusLog: FocusLog) throws { try JSONFileStore<FocusLog>(url: url(.focusLog)).save(focusLog) }
    public func save(_ snapshot: EngineSnapshot) throws { try JSONFileStore<EngineSnapshot>(url: url(.engine)).save(snapshot) }

    private func load<T: Codable>(_ type: T.Type, _ file: File, now: Date, recovered: inout [String]) -> T? {
        let store = JSONFileStore<T>(url: url(file))
        do {
            return try store.load()
        } catch {
            let stamp = Int(now.timeIntervalSince1970)
            let base = (file.rawValue as NSString).deletingPathExtension
            let aside = directory.appendingPathComponent("\(base).bozuk-\(stamp).json")
            try? FileManager.default.moveItem(at: url(file), to: aside)
            recovered.append(aside.lastPathComponent)
            return nil
        }
    }
}
