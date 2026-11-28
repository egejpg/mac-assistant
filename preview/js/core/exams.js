// Swift karşılığı: core/Sources/AssistantCore/Exams.swift
// Sınav geri sayımı. Tarihler "yyyy-aa-gg" metni; gün farkı saat diliminden bağımsız tamsayı aritmetiğiyle
// hesaplanır (Swift ile birebir aynı sonuç için).

/** "2026-12-05" → { y, m, d } ya da geçersizse null. */
export function parseDayKey(key) {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(key ?? '');
  if (!m) return null;
  const [y, mo, d] = [Number(m[1]), Number(m[2]), Number(m[3])];
  if (mo < 1 || mo > 12 || d < 1 || d > 31) return null;
  return { y, m: mo, d };
}

/** 1970-01-01'den bu yana gün sayısı (proleptik Gregoryen; Howard Hinnant'ın days_from_civil algoritması). */
export function daysFromCivil({ y, m, d }) {
  const yy = m <= 2 ? y - 1 : y;
  const era = Math.floor(yy / 400);
  const yoe = yy - era * 400;
  const doy = Math.floor((153 * (m + (m > 2 ? -3 : 9)) + 2) / 5) + d - 1;
  const doe = yoe * 365 + Math.floor(yoe / 4) - Math.floor(yoe / 100) + doy;
  return era * 146097 + doe - 719468;
}

/** İki gün anahtarı arasındaki gün farkı (to - from); geçersiz anahtarda null. */
export function daysBetween(fromKey, toKey) {
  const a = parseDayKey(fromKey), b = parseDayKey(toKey);
  if (!a || !b) return null;
  return daysFromCivil(b) - daysFromCivil(a);
}

/**
 * Bugünden itibaren en yakın sınav (bugün dahil, geçmişler atlanır). Eşitlikte listedeki ilk sınav.
 * @param {{name: string, date: string}[]} exams
 * @returns {{exam: {name: string, date: string}, days: number} | null}
 */
export function nextExam(exams, todayKey) {
  let best = null;
  for (const exam of exams ?? []) {
    const days = daysBetween(todayKey, exam.date);
    if (days === null || days < 0) continue;
    if (!best || days < best.days) best = { exam, days };
  }
  return best;
}

/**
 * Söylenecek geri sayım mesajı (olay adı + değerler) ya da null.
 * @param {number} withinDays en yakın sınav bu kadar gün içindeyse söylenir
 */
export function examMessage(exams, todayKey, withinDays) {
  const next = nextExam(exams, todayKey);
  if (!next || next.days > withinDays) return null;
  const event = next.days === 0 ? 'examToday' : next.days === 1 ? 'examTomorrow' : 'examCountdown';
  return { event, values: { exam: next.exam.name, days: next.days } };
}
