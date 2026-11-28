// Swift karşılığı: core/Sources/AssistantCore/Display.swift
// Davranış değişirse ikisini birlikte güncelle ve spec/display-cases.json'a senaryo ekle.
// Ekranda görünen yazılar: zamanlayıcı paneli, menü çubuğu, çalışma özeti. Metinler config/messages.json → ui.

import { fillTemplate } from './messages.js';
import { dayKey, dailyMinutes, streakInfo } from './focusLog.js';

const pad = (n) => String(n).padStart(2, '0');
// Kayan nokta artığı (ör. 1499.9999998) yuvarlamayı bir saniye kaydırmasın.
const EPS = 1e-6;

/** İleri sayan süre: "00:00", "59:59", "1:02:05". */
export function formatElapsed(seconds) {
  const s = Math.max(0, Math.floor(seconds + EPS));
  const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), x = s % 60;
  return h > 0 ? `${h}:${pad(m)}:${pad(x)}` : `${pad(m)}:${pad(x)}`;
}

/** Geri sayım (yukarı yuvarlanır, 0'a ancak bitince iner): "25:00", "00:01". */
export function formatCountdown(seconds) {
  const s = Math.max(0, Math.ceil(seconds - EPS));
  return `${pad(Math.floor(s / 60))}:${pad(s % 60)}`;
}

/** Dakika → "52 dk", "1 sa", "2 sa 15 dk". */
export function formatMinutes(minutes, ui) {
  const total = Math.max(0, Math.floor(minutes));
  const h = Math.floor(total / 60), m = total % 60;
  if (h === 0) return fillTemplate(ui.minutes, { m });
  return m === 0 ? fillTemplate(ui.hours, { h }) : fillTemplate(ui.hoursMinutes, { h, m });
}

/**
 * Zamanlayıcı panelinin ve menü çubuğunun içeriği.
 * Düğme: { label, enabled, command } — command, engine.timer()'a verilecek komut.
 * @returns {{mode: string, phase: string, time: string, meta: string, menuBar: string|null,
 *   start: object, pause: object, stop: object, modeLocked: boolean}}
 */
export function timerView(engine, ui, now) {
  const b = engine.behavior;
  if (engine.timerMode === 'stopwatch') {
    const sw = engine.stopwatch, t = ui.stopwatch;
    const time = formatElapsed(sw.elapsed(now));
    return {
      mode: 'stopwatch',
      phase: sw.isRunning ? t.running : sw.isActive ? t.paused : t.ready,
      time,
      meta: fillTemplate(t.meta, { reminder: b.stopwatch.breakReminderMinutes, autoStop: b.stopwatch.autoStopPausedMinutes }),
      menuBar: sw.isActive ? fillTemplate(t.menuBar, { time }) : null,
      start: { label: sw.isActive ? t.resume : t.start, enabled: !sw.isRunning, command: 'start' },
      pause: { label: t.pause, enabled: sw.isRunning, command: 'pause' },
      stop: { label: t.stop, enabled: sw.isActive, command: 'stop' },
      modeLocked: engine.timerBusy,
    };
  }
  const p = engine.pomodoro, t = ui.pomodoro, c = b.pomodoro;
  const time = formatCountdown(p.remaining(now));
  return {
    mode: 'pomodoro',
    phase: t[p.phase] + (p.isPaused ? t.pausedSuffix : ''),
    time,
    meta: fillTemplate(t.meta, { focus: c.focusMinutes, short: c.shortBreakMinutes, every: c.longBreakEvery, long: c.longBreakMinutes, done: p.completedFocusCount }),
    menuBar: p.phase !== 'idle' ? fillTemplate(t.menuBar, { time }) : null,
    start: { label: p.phase === 'idle' || p.phase === 'focus' ? t.start : t.skipBreak, enabled: p.phase !== 'focus', command: 'start' },
    pause: { label: p.isPaused ? t.resume : t.pause, enabled: p.isRunning || p.isPaused, command: p.isPaused ? 'resume' : 'pause' },
    stop: { label: t.stop, enabled: p.phase !== 'idle', command: 'stop' },
    modeLocked: engine.timerBusy,
  };
}

/**
 * Çalışma özeti: bugün, bu hafta (pazartesiden bugüne), toplam oturum ve (2+ gün ise) seri. Gün yerel saate göre.
 * @param {Date} today
 * @param {number} streakMinMinutes seriye sayılmak için bir günde gereken en az çalışma
 */
export function focusSummary(sessions, today, ui, streakMinMinutes = 10) {
  const minutes = dailyMinutes(sessions);
  const mondayIndex = (today.getDay() + 6) % 7;
  let week = 0;
  for (let k = 0; k <= mondayIndex; k++) {
    const d = new Date(today.getFullYear(), today.getMonth(), today.getDate() - mondayIndex + k);
    week += minutes.get(dayKey(d)) ?? 0;
  }
  const todayMinutes = minutes.get(dayKey(today)) ?? 0;
  const streak = streakInfo(minutes, dayKey(today), streakMinMinutes).days;
  let text = fillTemplate(ui.summary, { today: formatMinutes(todayMinutes, ui), week: formatMinutes(week, ui), sessions: sessions.length });
  if (streak >= 2 && ui.streakSuffix) text += fillTemplate(ui.streakSuffix, { days: streak });
  return { todayMinutes, weekMinutes: week, sessions: sessions.length, streak, text };
}

/** Test senaryoları için düğmenin kısa hali: "Başlat|on". */
export const describeButton = (b) => `${b.label}|${b.enabled ? 'on' : 'off'}`;
