import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { formatElapsed, formatCountdown, formatMinutes, focusSummary } from '../js/core/display.js';
import { runScenario } from './scenario-runner.js';

const repo = new URL('../../', import.meta.url);
const json = (rel) => JSON.parse(readFileSync(new URL(rel, repo), 'utf8'));
const spec = json('spec/display-cases.json');

test('süre biçimleri (spec/display-cases.json → formats)', () => {
  for (const [sec, want] of spec.formats.elapsed) assert.equal(formatElapsed(sec), want, `elapsed ${sec}`);
  for (const [sec, want] of spec.formats.countdown) assert.equal(formatCountdown(sec), want, `countdown ${sec}`);
  for (const [min, want] of spec.formats.minutes) assert.equal(formatMinutes(min, spec.ui), want, `minutes ${min}`);
});

for (const s of spec.scenarios) {
  test(`display: ${s.name}`, () => runScenario(spec, s));
}

test('çalışma özeti: bugün, pazartesiden bu yana, oturum sayısı', () => {
  // 2026-11-28 cumartesi; hafta 23 Kasım pazartesi başlar.
  const at = (d, h = 10) => new Date(2026, 10, d, h).getTime() / 1000;
  const sessions = [
    { start: at(28), end: at(28) + 3000, focusedSeconds: 3000, completed: true }, // bugün 50 dk
    { start: at(28, 14), end: at(28, 14) + 1500, focusedSeconds: 1500, completed: true }, // bugün +25 dk
    { start: at(23), end: at(23) + 3600, focusedSeconds: 3600, completed: true }, // pazartesi 60 dk
    { start: at(22), end: at(22) + 6000, focusedSeconds: 6000, completed: true }, // önceki pazar: bu haftaya girmez
  ];
  const s = focusSummary(sessions, new Date(2026, 10, 28, 18), spec.ui);
  assert.equal(s.todayMinutes, 75);
  assert.equal(s.weekMinutes, 135);
  assert.equal(s.sessions, 4);
  assert.equal(s.text, 'Bugün 1 sa 15 dk · bu hafta 2 sa 15 dk · 4 oturum');
  // Seri: 26-27-28 Kasım her gün ≥ 10 dk → özete eklenir.
  const withStreak = [...sessions, { start: at(26), end: at(26) + 900, focusedSeconds: 900, completed: true },
    { start: at(27), end: at(27) + 600, focusedSeconds: 600, completed: true }];
  const ss = focusSummary(withStreak, new Date(2026, 10, 28, 18), spec.ui);
  assert.equal(ss.streak, 3);
  assert.ok(ss.text.endsWith(' · 🔥 3 gün seri'), ss.text);
  // Bugün henüz çalışılmadıysa seri dünden sayılır (29 Kasım sabahı).
  assert.equal(focusSummary(withStreak, new Date(2026, 10, 29, 8), spec.ui).streak, 3);
  // Pazartesi günü hafta yalnızca o günden oluşur.
  assert.equal(focusSummary(sessions, new Date(2026, 10, 23, 18), spec.ui).weekMinutes, 60);
});

test('gerçek config: ui metinleri eksiksiz', () => {
  const ui = json('config/messages.json').ui;
  for (const k of ['ready', 'running', 'paused', 'start', 'resume', 'pause', 'stop', 'meta', 'menuBar']) assert.ok(ui.stopwatch[k], `ui.stopwatch.${k}`);
  for (const k of ['idle', 'focus', 'shortBreak', 'longBreak', 'pausedSuffix', 'start', 'skipBreak', 'pause', 'resume', 'stop', 'meta', 'menuBar']) assert.ok(ui.pomodoro[k], `ui.pomodoro.${k}`);
  for (const k of ['summary', 'minutes', 'hours', 'hoursMinutes']) assert.ok(ui[k], `ui.${k}`);
});
