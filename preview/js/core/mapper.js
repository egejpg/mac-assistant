// Swift karşılığı: core/Sources/AssistantCore/ActivityMapper.swift
// Davranış değişirse ikisini birlikte güncelle ve spec/mapper-cases.json'a senaryo ekle.

/**
 * @param {object} config config/app-mapping.json içeriği
 * @returns {(input?: {bundleId?: string, appName?: string, windowTitle?: string}) => string}
 */
export function createMapper(config) {
  const byBundle = new Map();
  const byName = new Map();

  const register = (rule, target) => {
    if (rule.bundleId) {
      const key = rule.bundleId.toLowerCase();
      if (!byBundle.has(key)) byBundle.set(key, target);
    }
    for (const name of [rule.name, ...(rule.aliases ?? [])]) {
      if (!name) continue;
      const key = name.toLowerCase();
      if (!byName.has(key)) byName.set(key, target);
    }
  };

  for (const app of config.apps) register(app, { kind: 'app', state: app.state });
  for (const browser of config.browsers) register(browser, { kind: 'browser' });

  const lookup = ({ bundleId, appName }) => {
    if (bundleId) {
      const hit = byBundle.get(bundleId.toLowerCase());
      if (hit) return hit;
    }
    if (appName) {
      const hit = byName.get(appName.toLowerCase());
      if (hit) return hit;
    }
    return null;
  };

  return function stateFor(input = {}) {
    const target = lookup(input);
    if (!target) return config.defaultState;
    if (target.kind === 'app') return target.state;

    const title = (input.windowTitle ?? '').toLowerCase();
    if (title) {
      const site = config.sites.find((s) => s.match && title.includes(s.match.toLowerCase()));
      if (site) return site.state;
    }
    return config.browserDefaultState;
  };
}
