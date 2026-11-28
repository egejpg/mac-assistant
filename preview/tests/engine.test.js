// spec/engine-cases.json senaryolarını JS motoruna karşı çalıştırır. Swift tarafı aynı dosyayı kullanır.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { AssistantEngine, describeEvent } from '../js/core/engine.js';
import { renderNotification } from '../js/core/messages.js';

const repo = new URL('../../', import.meta.url);
const json = (rel) => JSON.parse(readFileSync(new URL(rel, repo), 'utf8'));
const spec = json('spec/engine-cases.json');

for (const s of spec.scenarios) {
  test(`engine: ${s.name}`, () => {
    const behavior = structuredClone(spec.behavior);
    for (const [section, values] of Object.entries(s.behavior ?? {})) Object.assign(behavior[section], values);
    let engine = new AssistantEngine({ mapping: spec.mapping, behavior, now: 0 });
    const input = {};
    for (const step of s.steps) {
      let events = [];
      let accepted;
      if (step.restart) {
        // Uygulama kapanıp açıldı: yalnızca kaydedilen durum (JSON'dan geçirilmiş) ve oturum kaydı taşınır.
        const snapshot = JSON.parse(JSON.stringify(engine.snapshot()));
        engine = new AssistantEngine({ mapping: spec.mapping, behavior, now: step.t, snapshot, focusLog: engine.focusLog });
      } else if ('greet' in step) events = engine.greet(step.greet);
      else if ('timer' in step) events = engine.timer(step.timer, step.t);
      else if ('mode' in step) accepted = engine.setTimerMode(step.mode);
      else {
        if ('app' in step) input.bundleId = step.app;
        if ('title' in step) input.windowTitle = step.title;
        events = engine.tick({ ...input }, step.idle ?? 0, step.t);
      }
      const e = step.expect;
      if (!e) continue;
      const at = `t=${step.t}`;
      if ('events' in e) assert.deepEqual(events.map(describeEvent), e.events, `${at} events`);
      if ('state' in e) assert.equal(engine.state, e.state, `${at} state`);
      if ('mode' in e) assert.equal(engine.timerMode, e.mode, `${at} mode`);
      if ('accepted' in e) assert.equal(accepted, e.accepted, `${at} accepted`);
      if ('sessions' in e) assert.equal(engine.focusLog.sessions.length, e.sessions, `${at} sessions`);
      if ('elapsed' in e) assert.equal(engine.stopwatch.elapsed(step.t), e.elapsed, `${at} elapsed`);
    }
  });
}

test('motorun gönderebileceği her bildirimin metni ve her mesaj olayının cümlesi var', () => {
  const messages = json('config/messages.json');
  for (const kind of ['sessionSaved', 'breakSuggested', 'focusCompleted', 'breakCompleted']) {
    const n = renderNotification(messages, kind, { minutes: 50 });
    assert.ok(n && n.title && n.body, `bildirim metni yok: ${kind}`);
    assert.ok(!n.body.includes('{'), `${kind}: doldurulmamış yer tutucu`);
  }
  for (const ev of ['morning', 'afternoon', 'evening', 'lateNight', 'wake', 'stopwatchStart', 'stopwatchStop',
    'autoStopped', 'gapPaused', 'breakSuggested', 'focusStart', 'focusEnd', 'breakEnd', 'longActivity', 'personal']) {
    assert.ok(messages.events[ev]?.length > 0, `mesaj yok: ${ev}`);
  }
});
