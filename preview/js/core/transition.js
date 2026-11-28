// Swift karşılığı: core/Sources/AssistantCore/TransitionPlayer.swift
// Davranış değişirse ikisini birlikte güncelle ve spec/transition-cases.json'a senaryo ekle.
//
// Durum makinesinin verdiği (mantıksal) durumu ekranda gösterilen poza çevirir:
// - Ayakta ↔ oturma geçişinde bulut bir kez oynar; poz swapAtFrame karesinin başında yeni duruma döner.
// - Aynı duruş grubunda bulut yok, anında geçilir (fade: true → arayüz kısa solma efekti uygular).
// - Bulut sürerken durum değişirse bulut baştan başlamaz; bitince en son duruma yeni geçiş oynar.
// Zaman saniye; saat dışarıdan verilir (önizlemede gerçek zaman, simülasyon hızından bağımsız).

export function postureOf(config, state) {
  for (const [name, states] of Object.entries(config.postures)) {
    if (states.includes(state)) return name;
  }
  return null;
}

export class TransitionPlayer {
  /**
   * @param {{frames: number, durationsMs: number[], swapAtFrame: number, postures: Record<string, string[]>}} config
   * @param {string} initial
   * @param {number} now saniye
   */
  constructor(config, initial, now = 0) {
    this.config = config;
    this.durations = config.durationsMs.map((ms) => ms / 1000);
    this.total = this.durations.reduce((a, b) => a + b, 0);
    this.swapOffset = this.durations.slice(0, config.swapAtFrame).reduce((a, b) => a + b, 0);
    this.pose = initial;
    this.poseSince = now;
    /** @type {{start: number, to: string, swapped: boolean} | null} */
    this.cloud = null;
  }

  get isPlaying() { return this.cloud !== null; }

  /**
   * @param {string} target durum makinesinin şu anki durumu
   * @param {number} now saniye
   * @returns {{pose: string, poseSince: number, overlayFrame: number|null, fade: boolean}}
   */
  update(target, now) {
    let fade = false;
    let from = now; // yeni bir geçişin başlayacağı an
    for (;;) {
      if (this.cloud) {
        const swapAt = this.cloud.start + this.swapOffset;
        if (!this.cloud.swapped && now >= swapAt) {
          this.pose = this.cloud.to;
          this.poseSince = swapAt;
          this.cloud.swapped = true;
        }
        const end = this.cloud.start + this.total;
        if (now < end) return this.#view(this.#frame(now - this.cloud.start), fade);
        this.cloud = null;
        from = end; // bir sonraki geçiş bulutun bittiği anda başlar
      }

      if (target === this.pose) return this.#view(null, fade);

      const a = postureOf(this.config, this.pose);
      const b = postureOf(this.config, target);
      if (a && b && a !== b) {
        this.cloud = { start: from, to: target, swapped: false };
        continue; // büyük zaman atlamalarında takas/bitişi aynı çağrıda işle
      }
      this.pose = target;
      this.poseSince = from;
      fade = true;
      return this.#view(null, fade);
    }
  }

  #frame(elapsed) {
    let t = Math.max(0, elapsed);
    for (let i = 0; i < this.durations.length; i++) {
      if (t < this.durations[i]) return i;
      t -= this.durations[i];
    }
    return this.durations.length - 1;
  }

  #view(overlayFrame, fade) {
    return { pose: this.pose, poseSince: this.poseSince, overlayFrame, fade };
  }
}
