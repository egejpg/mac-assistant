// Swift karşılığı: core/Sources/AssistantCore/StateMachine.swift
// Davranış değişirse ikisini birlikte güncelle ve spec/state-machine-cases.json'a senaryo ekle.

/** Ön plandaki uygulamadan türetilen durumlar. Bunlar arası geçişler gecikmeli yapılır. */
export const ACTIVITY_STATES = new Set(['reading', 'writing', 'watching', 'listening', 'neutral']);

export class StateMachine {
  /**
   * @param {{switchDelaySeconds: number, idleSleepSeconds: number, idleSleepSecondsByState?: Record<string, number>, sleepExemptStates: string[]}} config
   * @param {string} initial
   */
  constructor(config, initial = 'neutral') {
    this.switchDelaySeconds = config.switchDelaySeconds;
    this.idleSleepSeconds = config.idleSleepSeconds;
    this.idleSleepSecondsByState = config.idleSleepSecondsByState ?? {};
    this.sleepExempt = new Set(config.sleepExemptStates);
    this.current = initial;
    /** @type {{state: string, since: number} | null} */
    this.pending = null;
  }

  /** Bu aktivitede uyumak için gereken boşta süresi; uyumuyorsa Infinity. */
  sleepThreshold(activity) {
    if (this.sleepExempt.has(activity)) return Infinity;
    return this.idleSleepSecondsByState[activity] ?? this.idleSleepSeconds;
  }

  /** Girdiye göre olması gereken durum (gecikme uygulanmadan). Öncelik: zamanlayıcı > uyku > aktivite. */
  target({ activity, idleSeconds = 0, timer = 'none' }) {
    if (timer === 'focus') return 'focus';
    if (timer === 'break') return 'break';
    if (idleSeconds >= this.sleepThreshold(activity)) return 'sleeping';
    return activity;
  }

  /**
   * @param {{activity: string, idleSeconds?: number, timer?: 'none'|'focus'|'break'}} input
   * @param {number} now saniye
   */
  update(input, now) {
    const target = this.target(input);

    if (target === this.current) {
      this.pending = null;
      return this.current;
    }

    // Zamanlayıcı, uyku ve uyanma anında; yalnızca aktivite→aktivite geçişleri gecikmeli.
    if (!ACTIVITY_STATES.has(this.current) || !ACTIVITY_STATES.has(target)) {
      this.current = target;
      this.pending = null;
      return this.current;
    }

    if (!this.pending || this.pending.state !== target) {
      this.pending = { state: target, since: now };
    }
    if (now - this.pending.since >= this.switchDelaySeconds) {
      this.current = target;
      this.pending = null;
    }
    return this.current;
  }
}
