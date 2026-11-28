import Foundation

// JS karşılığı: preview/js/core/mapper.js — davranış değişirse ikisini birlikte güncelle
// ve spec/mapper-cases.json'a senaryo ekle.

public struct AppRule: Codable, Sendable, Equatable {
    public var name: String
    public var aliases: [String]?
    public var bundleId: String?
    public var state: ActivityState
}

public struct BrowserRule: Codable, Sendable, Equatable {
    public var name: String
    public var aliases: [String]?
    public var bundleId: String?
}

public struct SiteRule: Codable, Sendable, Equatable {
    /// Sekme başlığında aranan metin (büyük-küçük harf duyarsız).
    public var match: String
    public var state: ActivityState
}

/// config/app-mapping.json
public struct MappingConfig: Codable, Sendable, Equatable {
    public var version: Int
    public var defaultState: ActivityState
    public var browserDefaultState: ActivityState
    public var apps: [AppRule]
    public var browsers: [BrowserRule]
    public var sites: [SiteRule]
}

/// Ön plandaki uygulama hakkında bilinenler. Mac'te NSWorkspace.frontmostApplication'dan
/// (bundleId, appName) ve tarayıcıysa AppleScript/Erişilebilirlik'ten (windowTitle) doldurulur.
public struct ActivityInput: Codable, Sendable, Equatable {
    public var bundleId: String?
    public var appName: String?
    public var windowTitle: String?

    public init(bundleId: String? = nil, appName: String? = nil, windowTitle: String? = nil) {
        self.bundleId = bundleId
        self.appName = appName
        self.windowTitle = windowTitle
    }
}

public struct ActivityMapper: Sendable {
    private enum Target: Sendable {
        case app(ActivityState)
        case browser
    }

    public let config: MappingConfig
    private let byBundle: [String: Target]
    private let byName: [String: Target]

    public init(config: MappingConfig) {
        self.config = config
        var byBundle: [String: Target] = [:]
        var byName: [String: Target] = [:]

        func register(bundleId: String?, names: [String], target: Target) {
            if let bundleId, !bundleId.isEmpty {
                let key = bundleId.lowercased()
                if byBundle[key] == nil { byBundle[key] = target }
            }
            for name in names where !name.isEmpty {
                let key = name.lowercased()
                if byName[key] == nil { byName[key] = target }
            }
        }

        for app in config.apps {
            register(bundleId: app.bundleId, names: [app.name] + (app.aliases ?? []), target: .app(app.state))
        }
        for browser in config.browsers {
            register(bundleId: browser.bundleId, names: [browser.name] + (browser.aliases ?? []), target: .browser)
        }
        self.byBundle = byBundle
        self.byName = byName
    }

    /// Tarayıcı olup olmadığını bilmek, sekme başlığını okumaya (izin isteyen işlem) değip değmeyeceğini belirler.
    public func isBrowser(_ input: ActivityInput) -> Bool {
        if case .browser = lookup(input) { return true }
        return false
    }

    public func state(for input: ActivityInput) -> ActivityState {
        guard let target = lookup(input) else { return config.defaultState }
        switch target {
        case .app(let state):
            return state
        case .browser:
            let title = (input.windowTitle ?? "").lowercased()
            if !title.isEmpty,
               let site = config.sites.first(where: { !$0.match.isEmpty && title.contains($0.match.lowercased()) }) {
                return site.state
            }
            return config.browserDefaultState
        }
    }

    private func lookup(_ input: ActivityInput) -> Target? {
        if let bundleId = input.bundleId, let hit = byBundle[bundleId.lowercased()] { return hit }
        if let name = input.appName, let hit = byName[name.lowercased()] { return hit }
        return nil
    }
}
