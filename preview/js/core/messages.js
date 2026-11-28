// Swift karşılığı: core/Sources/AssistantCore/Messages.swift

/** Saate göre selamlama olayı. */
export function greetingEvent(hour) {
  if (hour >= 5 && hour < 12) return 'morning';
  if (hour >= 12 && hour < 18) return 'afternoon';
  if (hour >= 18 && hour < 23) return 'evening';
  return 'lateNight';
}

/** "{minutes} dakika" → "52 dakika". Bilinmeyen yer tutucular olduğu gibi kalır. */
export function fillTemplate(text, values = {}) {
  return text.replace(/\{(\w+)\}/g, (whole, key) => (key in values ? String(values[key]) : whole));
}

/**
 * Bildirim metni: config.notifications[kind] → yer tutucuları doldurulmuş {title, body}.
 * @returns {{title: string, body: string} | null}
 */
export function renderNotification(config, kind, values = {}) {
  const n = config.notifications?.[kind];
  if (!n) return null;
  return { title: fillTemplate(n.title, values), body: fillTemplate(n.body, values) };
}

/**
 * @param {{events: Record<string, string[]>}} config
 * @param {string} event
 * @param {Record<string, string|number>} values yer tutucu değerleri
 * @param {() => number} random [0,1)
 * @returns {string|null}
 */
export function pickMessage(config, event, values = {}, random = Math.random) {
  const list = config.events[event];
  if (!list || list.length === 0) return null;
  return fillTemplate(list[Math.min(list.length - 1, Math.floor(random() * list.length))], values);
}
