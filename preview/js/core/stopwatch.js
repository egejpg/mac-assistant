// Swift karşılığı: core/Sources/AssistantCore/Stopwatch.swift
// Davranış değişirse ikisini birlikte güncelle ve spec/stopwatch-cases.json'a senaryo ekle.
// İleri sayan çalışma kronometresi. Çalışırken karakter "odakta", duraklatılınca "molada".
// Tüm zamanlar saniye (epoch); saat dışarıdan verilir.

export class Stopwatch {
  /** @param {{breakReminderMinutes: number, autoStopPausedMinutes: number}} config 0 → kapalı */
  constructor(config) {
    this.config = config;
    this.reset();
  }

  reset() {
    /** @type {number|null} oturumun ilk başlatıldığı an */
    this.startedAt = null;
    /** @type {number|null} çalışıyorsa son devam ettirildiği an */
    this.runningSince = null;
    /** @type {number|null} duraklatıldıysa o an */
    this.pausedAt = null;
    /** runningSince öncesinde biriken çalışma süresi */
    this.accumulated = 0;
    this.remindersSent = 0;
  }

  get isRunning() { return this.runningSince !== null; }
  get isActive() { return this.startedAt !== null; }

  elapsed(now) {
    return this.accumulated + (this.runningSince !== null ? Math.max(0, now - this.runningSince) : 0);
  }

  /** Durum makinesine giden sinyal: 'focus' | 'break' | 'none' */
  get signal() {
    if (this.isRunning) return 'focus';
    if (this.isActive) return 'break';
    return 'none';
  }

  /** Başlatır; duraklatılmışsa devam ettirir. */
  start(now) {
    if (this.isRunning) return [];
    if (this.isActive) {
      this.runningSince = now;
      this.pausedAt = null;
      return [{ type: 'resumed' }];
    }
    this.reset();
    this.startedAt = now;
    this.runningSince = now;
    return [{ type: 'started' }];
  }

  pause(now) {
    if (!this.isRunning) return [];
    this.accumulated = this.elapsed(now);
    this.runningSince = null;
    this.pausedAt = now;
    return [{ type: 'paused' }];
  }

  stop(now) {
    if (!this.isActive) return [];
    const session = this.#session(now);
    this.reset();
    return [{ type: 'stopped', session }];
  }

  tick(now) {
    const events = [];
    const remind = this.config.breakReminderMinutes * 60;
    if (this.isRunning && remind > 0) {
      const due = Math.floor(this.elapsed(now) / remind);
      if (due > this.remindersSent) {
        this.remindersSent = due;
        events.push({ type: 'breakSuggested' });
      }
    }
    const autoStop = this.config.autoStopPausedMinutes * 60;
    if (!this.isRunning && this.isActive && autoStop > 0 && now - this.pausedAt >= autoStop) {
      // Oturum, kullanıcının gerçekten bıraktığı anda (duraklattığında) biter.
      const session = this.#session(this.pausedAt);
      this.reset();
      events.push({ type: 'autoStopped', session });
    }
    return events;
  }

  #session(end) {
    return { start: this.startedAt, end, focusedSeconds: this.elapsed(end), completed: true };
  }
}
