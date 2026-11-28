// Swift karşılığı: core/Sources/AssistantCore/AssistantEngine.swift
// Davranış değişirse ikisini birlikte güncelle ve spec/engine-cases.json'a senaryo ekle.
//
// Uygulamanın beyni: eşleyici, durum makinesi, kronometre ve pomodoro'yu birlikte yürütür;
// ne zaman ne söyleneceğine, hangi bildirimin gösterileceğine ve hangi oturumun kaydedileceğine karar verir.
// Arayüz (önizleme ya da Mac uygulaması) yalnızca girdi verir ve dönen olayları uygular:
//   { type: 'stateChanged', from, to }
//   { type: 'say', event, values }       → config/messages.json events[event]'ten bir cümle
//   { type: 'notify', kind, values }     → config/messages.json notifications[kind]
//   { type: 'sessionRecorded', session } → engine.focusLog güncellendi, diske yazılmalı
// Görsel geçiş (TransitionPlayer) ve rastgele cümle seçimi motorun dışındadır.
// Zaman saniye (epoch); saat dışarıdan verilir.

import { createMapper } from './mapper.js';
import { StateMachine } from './stateMachine.js';
import { PomodoroTimer } from './pomodoro.js';
import { Stopwatch } from './stopwatch.js';
import { greetingEvent } from './messages.js';
import { dayKey } from './focusLog.js';
import { examMessage } from './exams.js';

const say = (event, values = {}) => ({ type: 'say', event, values });
const notify = (kind, values = {}) => ({ type: 'notify', kind, values });

export class AssistantEngine {
  /**
   * @param {{mapping: object, behavior: object, now: number, focusLog?: {sessions: object[]}, initialState?: string}} opts
   */
  /**
   * @param {(now: number) => string} [opts.dayKeyOf] zaman → "yyyy-aa-gg" (varsayılan: yerel saat). Testler UTC verir.
   * @param {{name: string, date: string}[]} [opts.exams] sınavlar (Mac'te exams.json)
   */
  constructor({ mapping, behavior, now, focusLog = { sessions: [] }, snapshot = null, exams = [], dayKeyOf = null, initialState = 'neutral' }) {
    this.behavior = behavior;
    this.stateFor = createMapper(mapping);
    this.machine = new StateMachine(behavior, initialState);
    this.stopwatch = new Stopwatch(behavior.stopwatch);
    this.pomodoro = new PomodoroTimer(behavior.pomodoro);
    this.timerMode = behavior.defaultTimerMode ?? 'stopwatch';
    this.focusLog = focusLog;
    this.activity = mapping.defaultState;
    this.stretch = { state: initialState, since: now, reminded: false };
    this.lastChatter = now;
    /** Son tick anı: Mac uykusu / uygulama kapanması boşluğunu algılamak için. */
    this.lastTick = now;
    /** Sınavlar: kişi ekler/siler, arayüz burayı günceller. */
    this.exams = exams;
    this.dayKeyOf = dayKeyOf ?? ((t) => dayKey(new Date(t * 1000)));
    /** Sınav geri sayımının en son söylendiği gün (günde bir kez). */
    this.lastExamDay = null;
    if (snapshot) this.#restore(snapshot);
  }

  /**
   * Kaydedilecek durum (zamanlayıcılar, mod, son tick). Ayarlar kaydedilmez, her açılışta config'ten gelir.
   * Mac'te: her zamanlayıcı komutundan sonra, dakikada bir ve kapanışta yazılır.
   */
  snapshot() {
    const { config: _s, ...stopwatch } = this.stopwatch;
    const { config: _p, ...pomodoro } = this.pomodoro;
    return structuredClone({ version: 1, timerMode: this.timerMode, lastTick: this.lastTick, lastExamDay: this.lastExamDay, stopwatch, pomodoro });
  }

  #restore(snap) {
    if (snap.timerMode === 'stopwatch' || snap.timerMode === 'pomodoro') this.timerMode = snap.timerMode;
    if (Number.isFinite(snap.lastTick)) this.lastTick = snap.lastTick;
    if (typeof snap.lastExamDay === 'string') this.lastExamDay = snap.lastExamDay;
    if (snap.stopwatch) Object.assign(this.stopwatch, snap.stopwatch);
    if (snap.pomodoro) Object.assign(this.pomodoro, snap.pomodoro);
  }

  /** Mantıksal durum (durum makinesi). */
  get state() { return this.machine.current; }

  get timerSignal() {
    return this.timerMode === 'stopwatch' ? this.stopwatch.signal : this.pomodoro.signal;
  }

  /** Bir zamanlayıcı çalışıyor ya da duraklatılmış mı (mod değiştirilemez). */
  get timerBusy() {
    return this.stopwatch.isActive || this.pomodoro.phase !== 'idle';
  }

  /** Açılışta saate göre selam; ardından (bugün henüz söylenmediyse) sınav geri sayımı. */
  greet(hour, now) {
    return [say(greetingEvent(hour)), ...this.#examReminder(now)];
  }

  /** @returns {boolean} mod artık istenen mod mu (zamanlayıcı meşgulse değişmez) */
  setTimerMode(mode) {
    if (mode !== this.timerMode && !this.timerBusy) this.timerMode = mode;
    return this.timerMode === mode;
  }

  /**
   * Kullanıcının zamanlayıcı komutu. Kronometrede 'resume' = 'start' (devam ettirir).
   * @param {'start'|'pause'|'resume'|'stop'} command
   */
  timer(command, now) {
    let raw;
    if (this.timerMode === 'stopwatch') {
      const sw = this.stopwatch;
      raw = { start: () => sw.start(now), resume: () => sw.start(now), pause: () => sw.pause(now), stop: () => sw.stop(now) }[command]();
    } else {
      const p = this.pomodoro;
      raw = { start: () => p.start(now), resume: () => p.resume(now), pause: () => p.pause(now), stop: () => p.stop(now) }[command]();
    }
    return this.#timerEvents(raw, now);
  }

  /**
   * Her saniye (önizlemede her karede) çağrılır.
   * @param {{bundleId?: string, appName?: string, windowTitle?: string}} input öndeki uygulama
   * @param {number} idleSeconds klavye/fare kullanılmayan süre
   */
  tick(input, idleSeconds, now) {
    // Boşluk: Mac uyudu ya da uygulama kapalıydı. Çalışan kronometre son tick anında molaya alınır,
    // aradaki süre sayılmaz. Boşluk otomatik kapanma süresini de aştıysa aşağıdaki tick oturumu kaydedip kapatır.
    const gapLimit = this.behavior.stopwatch.pauseOnGapSeconds ?? 0;
    let pausedForGap = false;
    if (gapLimit > 0 && now - this.lastTick > gapLimit && this.stopwatch.isRunning) {
      this.stopwatch.pause(this.lastTick);
      pausedForGap = true;
    }
    this.lastTick = now;

    const events = [
      ...this.#timerEvents(this.pomodoro.tick(now), now),
      ...this.#timerEvents(this.stopwatch.tick(now), now),
    ];
    if (pausedForGap && this.stopwatch.isActive) events.push(say('gapPaused'));

    this.activity = this.stateFor(input);
    const prev = this.machine.current;
    const state = this.machine.update({ activity: this.activity, idleSeconds, timer: this.timerSignal }, now);
    if (state !== prev) {
      events.push({ type: 'stateChanged', from: prev, to: state });
      if (prev === 'sleeping') events.push(say('wake'));
      this.stretch = { state, since: now, reminded: false };
    }

    events.push(...this.#reminders(state, now));
    return events;
  }

  #record(session) {
    if (!(session.focusedSeconds > 0)) return [];
    this.focusLog.sessions.push(session);
    return [{ type: 'sessionRecorded', session }];
  }

  #timerEvents(raw, now) {
    const out = [];
    for (const ev of raw) {
      switch (ev.type) {
        // kronometre
        case 'started': out.push(say('stopwatchStart')); break;
        case 'stopped': {
          const recorded = this.#record(ev.session);
          out.push(...recorded);
          // 0 saniyelik oturum kaydedilmez; kısa oturum (quietUnderSeconds altı) kaydedilir ama sessizce.
          const quiet = this.behavior.stopwatch.quietUnderSeconds ?? 60;
          if (recorded.length === 0 || ev.session.focusedSeconds < quiet) break;
          const minutes = Math.floor(ev.session.focusedSeconds / 60);
          out.push(notify('sessionSaved', { minutes }), say('stopwatchStop', { minutes }));
          break;
        }
        case 'autoStopped': out.push(...this.#record(ev.session), say('autoStopped')); break;
        case 'breakSuggested': {
          const minutes = Math.floor(this.stopwatch.elapsed(now) / 60);
          out.push(notify('breakSuggested', { minutes }), say('breakSuggested', { minutes }));
          break;
        }
        // pomodoro
        case 'focusStarted': out.push(say('focusStart')); break;
        case 'focusCompleted': out.push(...this.#record(ev.session), notify('focusCompleted'), say('focusEnd')); break;
        case 'focusAbandoned': out.push(...this.#record(ev.session)); break;
        case 'breakCompleted': out.push(notify('breakCompleted'), say('breakEnd')); break;
        // resumed, paused, breakStarted: söylenecek bir şey yok
      }
    }
    return out;
  }

  /** Sınav geri sayımı: günde bir kez. Söylenecek bir şey olmasa da gün işaretlenir. */
  #examReminder(now) {
    const today = this.dayKeyOf(now);
    if (today === this.lastExamDay) return [];
    this.lastExamDay = today;
    const msg = examMessage(this.exams, today, this.behavior.exams?.remindWithinDays ?? 30);
    return msg ? [say(msg.event, msg.values)] : [];
  }

  #reminders(state, now) {
    const r = this.behavior.reminders;
    const out = [];
    if (state !== 'sleeping') out.push(...this.#examReminder(now));
    const longStates = r.longActivityStates ?? ['reading', 'writing'];
    if (r.longActivityMinutes > 0 && longStates.includes(state) && !this.stretch.reminded
        && now - this.stretch.since >= r.longActivityMinutes * 60) {
      this.stretch.reminded = true;
      out.push(say('longActivity'));
    }
    if (r.chatterMinutes > 0 && state !== 'sleeping' && now - this.lastChatter >= r.chatterMinutes * 60) {
      this.lastChatter = now;
      out.push(say('personal'));
    }
    return out;
  }
}

/** Test senaryoları için olayın kısa metin hali: "say:wake", "notify:sessionSaved(minutes=60)", "session:600", "state:a->b". */
export function describeEvent(ev) {
  const vals = (v) => {
    const keys = Object.keys(v ?? {}).sort();
    return keys.length ? `(${keys.map((k) => `${k}=${v[k]}`).join(',')})` : '';
  };
  switch (ev.type) {
    case 'say': return `say:${ev.event}${vals(ev.values)}`;
    case 'notify': return `notify:${ev.kind}${vals(ev.values)}`;
    case 'sessionRecorded': return `session:${ev.session.focusedSeconds}`;
    case 'stateChanged': return `state:${ev.from}->${ev.to}`;
    default: return ev.type;
  }
}
