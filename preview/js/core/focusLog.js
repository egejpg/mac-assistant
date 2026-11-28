// Swift karşılığı: core/Sources/AssistantCore/FocusLog.swift
// Oturum: { start, end, focusedSeconds, completed } — start/end saniye (epoch). Gün, yerel saate göre başlangıç anından alınır.

const pad = (n, w = 2) => String(n).padStart(w, '0');

export function dayKey(date) {
  return `${pad(date.getFullYear(), 4)}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`;
}

/** @returns {Map<string, number>} gün → dakika */
export function dailyMinutes(sessions) {
  const seconds = new Map();
  for (const s of sessions) {
    const key = dayKey(new Date(s.start * 1000));
    seconds.set(key, (seconds.get(key) ?? 0) + s.focusedSeconds);
  }
  const minutes = new Map();
  for (const [key, sec] of seconds) minutes.set(key, Math.floor(sec / 60));
  return minutes;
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
