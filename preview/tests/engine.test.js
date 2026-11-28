// spec/engine-cases.json senaryolarını JS motoruna karşı çalıştırır. Swift tarafı aynı dosyayı kullanır.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { runScenario } from './scenario-runner.js';
import { renderNotification } from '../js/core/messages.js';

const repo = new URL('../../', import.meta.url);
const json = (rel) => JSON.parse(readFileSync(new URL(rel, repo), 'utf8'));
const spec = json('spec/engine-cases.json');

for (const s of spec.scenarios) {
  test(`engine: ${s.name}`, () => runScenario(spec, s));
}

test('motorun gönderebileceği her bildirimin metni ve her mesaj olayının cümlesi var', () => {
  const messages = json('config/messages.json');
  for (const kind of ['sessionSaved', 'breakSuggested', 'focusCompleted', 'breakCompleted']) {
    const n = renderNotification(messages, kind, { minutes: 50 });
    assert.ok(n && n.title && n.body, `bildirim metni yok: ${kind}`);
    assert.ok(!n.body.includes('{'), `${kind}: doldurulmamış yer tutucu`);
  }
  for (const ev of ['morning', 'afternoon', 'evening', 'lateNight', 'wake', 'stopwatchStart', 'stopwatchStop',
    'autoStopped', 'gapPaused', 'examCountdown', 'examTomorrow', 'examToday', 'breakSuggested', 'focusStart', 'focusEnd', 'breakEnd', 'longActivity', 'personal']) {
    assert.ok(messages.events[ev]?.length > 0, `mesaj yok: ${ev}`);
  }
});
