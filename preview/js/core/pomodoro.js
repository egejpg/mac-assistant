// Swift karşılığı: core/Sources/AssistantCore/Pomodoro.swift
// Davranış değişirse ikisini birlikte güncelle ve spec/pomodoro-cases.json'a senaryo ekle.
// Tüm zamanlar saniye (epoch). Saat dışarıdan verilir, böylece test edilebilir ve hızlandırılabilir.

export class PomodoroTimer {
  /** @param {{focusMinutes: number, shortBreakMinutes: number, longBreakMinutes: number, longBreakEvery: number}} config */
  constructor(config) {
    this.config = config;
    /** @type {'idle'|'focus'|'shortBreak'|'longBreak'} */
    this.phase = 'idle';
    /** @type {number|null} çalışıyorsa bitiş anı */
    this.endsAt = null;
    /** @type {number|null} duraklatılmışsa kalan süre */
    this.pausedRemaining = null;
    /** @type {number|null} */
    this.focusStartedAt = null;
    this.completedFocusCount = 0;
  }

  get isRunning() { return this.endsAt !== null; }
  get isPaused() { return this.pausedRemaining !== null; }

  duration(phase) {
    switch (phase) {
      case 'focus': return this.config.focusMinutes * 60;
      case 'shortBreak': return this.config.shortBreakMinutes * 60;
      case 'longBreak': return this.config.longBreakMinutes * 60;
      default: return 0;
    }
  }

  remaining(now) {
    if (this.endsAt !== null) return Math.max(0, this.endsAt - now);
    if (this.pausedRemaining !== null) return this.pausedRemaining;
    if (this.phase === 'idle') return this.duration('focus');
    return 0;
  }

  /** Durum makinesine giden sinyal: 'focus' | 'break' | 'none' */
  get signal() {
    if (this.phase === 'focus' && this.isRunning) return 'focus';
    if (this.phase === 'shortBreak' || this.phase === 'longBreak') return 'break';
    return 'none';
  }

  start(now) {
    if (this.phase === 'focus') return [];
    this.phase = 'focus';
    this.endsAt = now + this.duration('focus');
    this.pausedRemaining = null;
    this.focusStartedAt = now;
    return [{ type: 'focusStarted' }];
  }

  pause(now) {
    if (this.endsAt === null) return [];
    this.pausedRemaining = Math.max(0, this.endsAt - now);
    this.endsAt = null;
    return [];
  }

  resume(now) {
    if (this.pausedRemaining === null) return [];
    this.endsAt = now + this.pausedRemaining;
    this.pausedRemaining = null;
    return [];
  }

  stop(now) {
    const events = [];
    if (this.phase === 'focus') {
      const focusedSeconds = this.duration('focus') - this.remaining(now);
      events.push({
        type: 'focusAbandoned',
        session: { start: this.focusStartedAt ?? now, end: now, focusedSeconds, completed: false },
      });
    }
    this.phase = 'idle';
    this.endsAt = null;
    this.pausedRemaining = null;
    this.focusStartedAt = null;
    return events;
  }

  tick(now) {
    const events = [];
    while (this.endsAt !== null && now >= this.endsAt) {
      const endedAt = this.endsAt;
      if (this.phase === 'focus') {
        this.completedFocusCount += 1;
        events.push({
          type: 'focusCompleted',
          session: {
            start: this.focusStartedAt ?? endedAt - this.duration('focus'),
            end: endedAt,
            focusedSeconds: this.duration('focus'),
            completed: true,
          },
        });
        const every = this.config.longBreakEvery;
        const next = every > 0 && this.completedFocusCount % every === 0 ? 'longBreak' : 'shortBreak';
        this.phase = next;
        this.endsAt = endedAt + this.duration(next);
        this.focusStartedAt = null;
        events.push({ type: 'breakStarted', phase: next });
      } else {
        this.phase = 'idle';
        this.endsAt = null;
        events.push({ type: 'breakCompleted' });
      }
    }
    return events;
  }
}
