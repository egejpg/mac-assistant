// Swift karşılığı: core/Sources/AssistantCore/FocusLog.swift
import { addDays } from './exams.js';

// Oturum: { start, end, focusedSeconds, completed } — start/end saniye (epoch). Gün, yerel saate göre başlangıç anından alınır.

const pad = (n, w = 2) => String(n).padStart(w, '0');

export function dayKey(date) {
  return `${pad(date.getFullYear(), 4)}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`;
}

const localDayOf = (t) => dayKey(new Date(t * 1000));

/**
 * @param {(t: number) => string} [dayOf] zaman → gün anahtarı (varsayılan: yerel saat)
 * @returns {Map<string, number>} gün → dakika
 */
export function dailyMinutes(sessions, dayOf = localDayOf) {
  const seconds = new Map();
  for (const s of sessions) {
    const key = dayOf(s.start);
    seconds.set(key, (seconds.get(key) ?? 0) + s.focusedSeconds);
  }
  const minutes = new Map();
  for (const [key, sec] of seconds) minutes.set(key, Math.floor(sec / 60));
  return minutes;
}

/**
 * Çalışma serisi: günde en az minMinutes çalışılan ardışık günler.
 * Bugün eşik geçildiyse seri bugünden geriye sayılır (today: true); geçilmediyse dünden geriye (seri hâlâ "yaşıyor").
 * @param {Map<string, number>} minutesByDay dailyMinutes çıktısı
 * @returns {{days: number, today: boolean}}
 */
export function streakInfo(minutesByDay, todayKey, minMinutes) {
  const ok = (k) => k !== null && (minutesByDay.get(k) ?? 0) >= minMinutes;
  const today = ok(todayKey);
  let k = today ? todayKey : addDays(todayKey, -1);
  let days = 0;
  while (ok(k)) { days += 1; k = addDays(k, -1); }
  return { days, today };
}

/** 0–4 arası yoğunluk seviyesi (GitHub tarzı). */
export function levelForMinutes(m) {
  if (m <= 0) return 0;
  if (m < 25) return 1;
  if (m < 50) return 2;
  if (m < 100) return 3;
  return 4;
}

/** endDate dahil, geriye doğru weeks*7 gün. En eski gün başta. */
export function heatmapDays(sessions, endDate, weeks) {
  const minutes = dailyMinutes(sessions);
  const count = weeks * 7;
  const days = [];
  for (let i = count - 1; i >= 0; i--) {
    const d = new Date(endDate.getFullYear(), endDate.getMonth(), endDate.getDate() - i);
    const key = dayKey(d);
    const m = minutes.get(key) ?? 0;
    days.push({ key, date: d, minutes: m, level: levelForMinutes(m) });
  }
  return days;
}
