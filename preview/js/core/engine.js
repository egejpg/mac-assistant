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
import { fillTemplate, greetingEvent } from './messages.js';
import { dayKey, dailyMinutes, streakInfo } from './focusLog.js';
import { addDays, examMessage } from './exams.js';

const say = (event, values = {}) => ({ type: 'say', event, values });
const notify = (kind, values = {}) => ({ type: 'notify', kind, values });

/** Yerel saate göre gün, haftanın günü (1 = pazartesi … 7 = pazar) ve saat. */
export function localTimeOf(t) {
  const d = new Date(t * 1000);
  return { day: dayKey(d), weekday: ((d.getDay() + 6) % 7) + 1, hour: d.getHours() };
}

/** UTC'ye göre aynı bilgiler (testler: sonuç makinenin saat diliminden bağımsız). */
export function utcTimeOf(t) {
  const d = new Date(t * 1000);
  return { day: d.toISOString().slice(0, 10), weekday: ((d.getUTCDay() + 6) % 7) + 1, hour: d.getUTCHours() };
}

/** Süre metni için varsayılan kalıplar (config/messages.json → ui verilmezse). */
const DEFAULT_DURATION = { minutes: '{m} dk', hours: '{h} sa', hoursMinutes: '{h} sa {m} dk' };

export class AssistantEngine {
  /**
   * @param {object} opts
   * @param {object} opts.mapping config/app-mapping.json
   * @param {object} opts.behavior config/behavior.json
   * @param {number} opts.now
   * @param {{sessions: object[]}} [opts.focusLog] diskten yüklenen oturum kaydı
   * @param {object} [opts.snapshot] diskten yüklenen motor durumu
   * @param {{name: string, date: string}[]} [opts.exams] sınavlar (Mac'te exams.json)
   * @param {(t: number) => {day: string, weekday: number, hour: number}} [opts.timeOf] varsayılan: yerel saat
   * @param {{minutes: string, hours: string, hoursMinutes: string}} [opts.ui] süre metni kalıpları
   */
  constructor({ mapping, behavior, now, focusLog = { sessions: [] }, snapshot = null, exams = [], timeOf = localTimeOf, ui = null, initialState = 'neutral' }) {
    this.behavior = behavior;
    this.stateFor = createMapper(mapping);
    this.machine = new StateMachine(behavior, initialState);
    this.stopwatch = new Stopwatch(behavior.stopwatch);
    this.pomodoro = new PomodoroTimer(behavior.pomodoro);
    this.timerMode = behavior.defaultTimerMode ?? 'stopwatch';
    this.focusLog = focusLog;
    this.activity = mapping.defaultState;
    /** Sınavlar: kişi ekler/siler, arayüz burayı günceller. */
    this.exams = exams;
    this.timeOf = timeOf;
    this.durationTexts = ui ?? DEFAULT_DURATION;

    this.stretch = { state: initialState, since: now, reminded: false };
    this.lastChatter = now;
    this.lastPoke = null;
    /** Son tick anı: Mac uykusu / uygulama kapanması boşluğunu algılamak için. */
    this.lastTick = now;
    /** Günlük mesajların (sınav, seri) en son söylendiği gün. */
    this.lastDailyDay = null;
    /** Haftalık özetin en son söylendiği haftanın pazartesisi. */
    this.lastWeekly = null;
    /** "Saat geç oldu" mesajının en son söylendiği gece. */
    this.lastBedtime = null;
    /** Bu komut/tick'te bugünün seri eşiği aşıldıysa söylenecek kutlama (zamanlayıcı mesajlarından sonra). */
    this.pendingStreak = null;
    if (snapshot) this.#restore(snapshot);
  }

  /**
   * Kaydedilecek durum. Ayarlar kaydedilmez, her açılışta config'ten gelir.
   * Mac'te: her zamanlayıcı komutundan sonra, dakikada bir ve kapanışta yazılır.
   */
  snapshot() {
    const { config: _s, ...stopwatch } = this.stopwatch;
    const { config: _p, ...pomodoro } = this.pomodoro;
    return structuredClone({
      version: 1, timerMode: this.timerMode, lastTick: this.lastTick,
      lastDailyDay: this.lastDailyDay, lastWeekly: this.lastWeekly, lastBedtime: this.lastBedtime,
      stopwatch, pomodoro,
    });
  }

  #restore(snap) {
    if (snap.timerMode === 'stopwatch' || snap.timerMode === 'pomodoro') this.timerMode = snap.timerMode;
    if (Number.isFinite(snap.lastTick)) this.lastTick = snap.lastTick;
    for (const key of ['lastDailyDay', 'lastWeekly', 'lastBedtime']) {
      if (typeof snap[key] === 'string') this[key] = snap[key];
    }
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

  /**
   * Açılışta, ilk tick'ten ÖNCE çağrılır: saate göre selam; ardından (sessiz saatte değilse) günün mesajları
   * (sınav geri sayımı, seri hatırlatması) ve haftalık özet. Sessiz saatteyse bunlar sabaha kalır.
   */
  greet(hour, now) {
    const out = [say(greetingEvent(hour))];
    const t = this.timeOf(now);
    if (this.#isQuiet(t.hour)) {
      this.lastBedtime = this.#nightKey(t); // selam zaten verildi; o gece ayrıca "uyusan mı" deme
      return out;
    }
    return [...out, ...this.#daily(t), ...this.#weekly(t)];
  }

  /** Karaktere dokunuldu (çift tıklama): duruma göre kısa bir tepki. Bekleme süresi içinde tekrar konuşmaz. */
  poke(now) {
    const cooldown = this.behavior.poke?.cooldownSeconds ?? 20;
    if (this.lastPoke !== null && now - this.lastPoke < cooldown) return [];
    this.lastPoke = now;
    const state = this.machine.current;
    return [say(state === 'sleeping' ? 'pokeSleeping' : state === 'focus' ? 'pokeFocus' : 'poke')];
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
    return [...this.#timerEvents(raw, now), ...this.#flushStreak()];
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
      ...this.#flushStreak(),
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

  // ---------- İç işler ----------

  #dayOf = (t) => this.timeOf(t).day;

  #streak(todayKey) {
    return streakInfo(dailyMinutes(this.focusLog.sessions, this.#dayOf), todayKey, this.behavior.streak?.minMinutes ?? 10);
  }

  #record(session) {
    if (!(session.focusedSeconds > 0)) return [];
    const today = this.#dayOf(session.end);
    const before = this.#streak(today);
    this.focusLog.sessions.push(session);
    const after = this.#streak(today);
    // Bugün eşik bu oturumla aşıldıysa ve seri 2+ günse kutla (zamanlayıcı mesajlarından sonra söylenir).
    if (!before.today && after.today && after.days >= 2) this.pendingStreak = say('streakUp', { days: after.days });
    return [{ type: 'sessionRecorded', session }];
  }

  #flushStreak() {
    const ev = this.pendingStreak;
    this.pendingStreak = null;
    return ev ? [ev] : [];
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

  #isQuiet(hour) {
    const q = this.behavior.quietHours;
    if (!q || q.start === q.end) return false;
    return q.start < q.end ? hour >= q.start && hour < q.end : hour >= q.start || hour < q.end;
  }

  /** Gecenin anahtarı: gece yarısını aşan sessiz saatlerde sabah saatleri bir önceki güne sayılır. */
  #nightKey(t) {
    const q = this.behavior.quietHours;
    return q && q.start > q.end && t.hour < q.end ? addDays(t.day, -1) : t.day;
  }

  /** Günün mesajları (günde bir kez): sınav geri sayımı, seri hatırlatması. */
  #daily(t) {
    if (t.day === this.lastDailyDay) return [];
    this.lastDailyDay = t.day;
    const out = [];
    const exam = examMessage(this.exams, t.day, this.behavior.exams?.remindWithinDays ?? 30);
    if (exam) out.push(say(exam.event, exam.values));
    const streak = this.#streak(t.day);
    if (!streak.today && streak.days >= 2) out.push(say('streakKeep', { days: streak.days }));
    return out;
  }

  /** Haftalık özet: ayarlanan gün ve saatten sonra haftada bir kez; o hafta hiç çalışılmadıysa susar. */
  #weekly(t) {
    const cfg = this.behavior.weeklySummary;
    if (!cfg || t.weekday !== cfg.weekday || t.hour < cfg.hour) return [];
    const monday = addDays(t.day, -(t.weekday - 1));
    if (monday === this.lastWeekly) return [];
    this.lastWeekly = monday;
    const minutes = dailyMinutes(this.focusLog.sessions, this.#dayOf);
    const sum = (start) => {
      let total = 0;
      for (let i = 0; i < 7; i++) total += minutes.get(addDays(start, i)) ?? 0;
      return total;
    };
    const week = sum(monday);
    if (week <= 0) return [];
    const prev = sum(addDays(monday, -7));
    const fmt = (m) => this.#formatMinutes(m);
    if (prev > 0 && week > prev) return [say('weeklyUp', { week: fmt(week), diff: fmt(week - prev) })];
    if (prev > 0 && week < prev) return [say('weeklyDown', { week: fmt(week) })];
    return [say('weeklySummary', { week: fmt(week) })];
  }

  #formatMinutes(minutes) {
    const ui = this.durationTexts;
    const h = Math.floor(minutes / 60), m = minutes % 60;
    if (h === 0) return fillTemplate(ui.minutes, { m });
    return m === 0 ? fillTemplate(ui.hours, { h }) : fillTemplate(ui.hoursMinutes, { h, m });
  }

  #reminders(state, now) {
    const t = this.timeOf(now);
    // Sessiz saatler: yalnızca (uyanıksa) gecede bir "saat geç oldu"; diğer her şey susar, günlük mesajlar sabaha kalır.
    if (this.#isQuiet(t.hour)) {
      if (state === 'sleeping') return [];
      const night = this.#nightKey(t);
      if (night === this.lastBedtime) return [];
      this.lastBedtime = night;
      return [say('bedtime')];
    }
    if (state === 'sleeping') return [];

    const out = [...this.#daily(t), ...this.#weekly(t)];
    const r = this.behavior.reminders;
    const longStates = r.longActivityStates ?? ['reading', 'writing'];
    if (r.longActivityMinutes > 0 && longStates.includes(state) && !this.stretch.reminded
        && now - this.stretch.since >= r.longActivityMinutes * 60) {
      this.stretch.reminded = true;
      out.push(say('longActivity'));
    }
    if (r.chatterMinutes > 0 && now - this.lastChatter >= r.chatterMinutes * 60) {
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
