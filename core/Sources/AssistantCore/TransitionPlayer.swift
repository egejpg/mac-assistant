import Foundation

// JS karşılığı: preview/js/core/transition.js — davranış değişirse ikisini birlikte güncelle
// ve spec/transition-cases.json'a senaryo ekle.
//
// Durum makinesinin verdiği (mantıksal) durumu ekranda gösterilen poza çevirir:
// - Ayakta ↔ oturma geçişinde bulut bir kez oynar; poz `swapAtFrame` karesinin başında yeni duruma döner.
// - Aynı duruş grubunda bulut yok, anında geçilir (`fade == true` → arayüz kısa solma efekti uygular).
// - Bulut sürerken durum değişirse bulut baştan başlamaz; bitince en son duruma yeni geçiş oynar.
//
// Zaman, saniye cinsinden monoton bir saattir (Mac'te CACurrentMediaTime / CVDisplayLink zamanı).
// Duvar saati (Date) kullanılmaz; sistem saati değişse de animasyon bozulmaz.

/// config/animations.json → "transition"
public struct TransitionConfig: Codable, Sendable, Equatable {
    public var sheet: String?
    public var frames: Int
    public var durationsMs: [Double]
    /// Poz bu karenin başında yeni duruma döner (0'dan sayılır).
    public var swapAtFrame: Int
    /// Duruş grubu adı → durumlar (ör. "standing": [neutral, focus]).
    public var postures: [String: [ActivityState]]

    public init(sheet: String? = nil, frames: Int, durationsMs: [Double], swapAtFrame: Int, postures: [String: [ActivityState]]) {
        self.sheet = sheet
        self.frames = frames
        self.durationsMs = durationsMs
        self.swapAtFrame = swapAtFrame
        self.postures = postures
    }

    public func posture(of state: ActivityState) -> String? {
        postures.first { $0.value.contains(state) }?.key
    }
}

public struct TransitionView: Sendable, Equatable {
    /// Ekranda çizilecek poz (durum animasyonu).
    public var pose: ActivityState
    /// Pozun animasyonunun başladığı an; kare = spec.frameIndex(at: now - poseSince).
    public var poseSince: Double
    /// Pozun üstüne çizilecek bulut karesi; nil → bulut yok.
    public var overlayFrame: Int?
    /// Bu güncellemede aynı gruptan bir geçiş oldu; kısa solma efekti uygulanmalı.
    public var fade: Bool
}

public struct TransitionPlayer: Sendable {
    private struct Cloud: Sendable {
        var start: Double
        var to: ActivityState
        var swapped = false
    }

    public let config: TransitionConfig
    public private(set) var pose: ActivityState
    public private(set) var poseSince: Double
    private var cloud: Cloud?
    private let durations: [Double]
    private let total: Double
    private let swapOffset: Double

    public init(config: TransitionConfig, initial: ActivityState, now: Double = 0) {
        self.config = config
        self.pose = initial
        self.poseSince = now
        self.durations = config.durationsMs.map { $0 / 1000 }
        self.total = durations.reduce(0, +)
        self.swapOffset = durations.prefix(max(0, config.swapAtFrame)).reduce(0, +)
    }

    public var isPlaying: Bool { cloud != nil }

    /// - Parameters:
    ///   - target: durum makinesinin şu anki durumu
    ///   - now: monoton saat, saniye
    public mutating func update(target: ActivityState, now: Double) -> TransitionView {
        var fade = false
        var from = now // yeni bir geçişin başlayacağı an
        while true {
            if var c = cloud {
                let swapAt = c.start + swapOffset
                if !c.swapped && now >= swapAt {
                    pose = c.to
                    poseSince = swapAt
                    c.swapped = true
                    cloud = c
                }
                let end = c.start + total
                if now < end { return view(overlay: frame(at: now - c.start), fade: fade) }
                cloud = nil
                from = end // bir sonraki geçiş bulutun bittiği anda başlar
            }

            if target == pose { return view(overlay: nil, fade: fade) }

            if let a = config.posture(of: pose), let b = config.posture(of: target), a != b {
                cloud = Cloud(start: from, to: target)
                continue // büyük zaman atlamalarında takas/bitişi aynı çağrıda işle
            }
            pose = target
            poseSince = from
            fade = true
            return view(overlay: nil, fade: fade)
        }
    }

    private func frame(at elapsed: Double) -> Int {
        var t = max(0, elapsed)
        for (i, d) in durations.enumerated() {
            if t < d { return i }
            t -= d
        }
        return max(0, durations.count - 1)
    }

    private func view(overlay: Int?, fade: Bool) -> TransitionView {
        TransitionView(pose: pose, poseSince: poseSince, overlayFrame: overlay, fade: fade)
    }
}
