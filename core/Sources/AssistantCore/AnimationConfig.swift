import Foundation

/// config/animations.json. "placeholder" gibi yalnızca önizlemeye ait alanlar yok sayılır.
public struct AnimationConfig: Codable, Sendable, Equatable {
    public var version: Int
    public var frameWidth: Int
    public var frameHeight: Int
    public var scale: Double
    public var defaultFps: Double
    public var transitionMs: Double
    public var states: [String: AnimationSpec]
    /// Ayakta ↔ oturma geçiş bulutu (durumlardan ayrı).
    public var transition: TransitionConfig?

    public func spec(for state: ActivityState) -> AnimationSpec? {
        states[state.rawValue]
    }
}

public struct AnimationSpec: Codable, Sendable, Equatable {
    /// assets/ altına göre yatay sprite şeridi yolu.
    public var sheet: String
    public var frames: Int
    public var fps: Double?
    public var loop: Bool?
    /// Verilirse ve uzunluğu frames'e eşitse fps yerine kullanılır.
    public var durationsMs: [Double]?

    public init(sheet: String, frames: Int, fps: Double? = nil, loop: Bool? = true, durationsMs: [Double]? = nil) {
        self.sheet = sheet
        self.frames = frames
        self.fps = fps
        self.loop = loop
        self.durationsMs = durationsMs
    }

    // JS karşılığı: preview/js/core/animation.js → frameIndex
    /// Durum başladığından beri geçen süreye göre gösterilecek kare.
    public func frameIndex(at elapsed: Double, defaultFps: Double) -> Int {
        guard frames > 1 else { return 0 }

        let durations: [Double]
        if let ms = durationsMs, ms.count == frames {
            durations = ms.map { max($0, 1) / 1000 }
        } else {
            let rate = (fps ?? 0) > 0 ? fps! : (defaultFps > 0 ? defaultFps : 1)
            durations = Array(repeating: 1 / rate, count: frames)
        }
        let total = durations.reduce(0, +)

        var t = max(0, elapsed)
        t = (loop ?? true) ? t.truncatingRemainder(dividingBy: total) : min(t, total)

        for (i, d) in durations.enumerated() {
            if t < d { return i }
            t -= d
        }
        return frames - 1
    }
}
