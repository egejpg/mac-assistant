import { test } from 'node:test';
import assert from 'node:assert/strict';
import { frameIndex } from '../js/core/animation.js';
import { dailyMinutes, heatmapDays, levelForMinutes } from '../js/core/focusLog.js';
import { greetingEvent, pickMessage } from '../js/core/messages.js';

test('frameIndex: sabit fps ile döngü', () => {
  const spec = { frames: 4, fps: 4, loop: true };
  assert.equal(frameIndex(spec, 0, 6), 0);
  assert.equal(frameIndex(spec, 0.26, 6), 1);
  assert.equal(frameIndex(spec, 0.99, 6), 3);
  assert.equal(frameIndex(spec, 1.0, 6), 0);
});

test('frameIndex: döngüsüz son karede kalır', () => {
  assert.equal(frameIndex({ frames: 4, fps: 4, loop: false }, 10, 6), 3);
});

test('frameIndex: kare başına süreler', () => {
  const spec = { frames: 3, durationsMs: [100, 500, 100], loop: true };
  assert.equal(frameIndex(spec, 0.05, 6), 0);
  assert.equal(frameIndex(spec, 0.3, 6), 1);
  assert.equal(frameIndex(spec, 0.65, 6), 2);
});

test('frameIndex: fps yoksa defaultFps', () => {
  assert.equal(frameIndex({ frames: 2 }, 0.6, 2), 1);
});

test('dailyMinutes ve seviye', () => {
  const day = new Date(2026, 10, 28, 10, 0, 0).getTime() / 1000;
  const sessions = [
    { start: day, end: day + 1500, focusedSeconds: 1500, completed: true },
    { start: day + 3600, end: day + 4200, focusedSeconds: 600, completed: false },
  ];
  assert.equal(dailyMinutes(sessions).get('2026-11-28'), 35);
  assert.deepEqual([0, 1, 24, 25, 49, 50, 99, 100].map(levelForMinutes), [0, 1, 1, 2, 2, 3, 3, 4]);

  const days = heatmapDays(sessions, new Date(2026, 10, 28), 2);
  assert.equal(days.length, 14);
  assert.equal(days.at(-1).key, '2026-11-28');
  assert.equal(days.at(-1).minutes, 35);
  assert.equal(days[0].key, '2026-11-15');
});

test('greetingEvent', () => {
  assert.deepEqual([4, 5, 11, 12, 17, 18, 22, 23].map(greetingEvent),
    ['lateNight', 'morning', 'morning', 'afternoon', 'afternoon', 'evening', 'evening', 'lateNight']);
});

test('pickMessage', () => {
  const config = { events: { a: ['x', 'y'], empty: [], t: ['{minutes} dk, {missing}'] } };
  assert.equal(pickMessage(config, 'a', {}, () => 0), 'x');
  assert.equal(pickMessage(config, 'a', {}, () => 0.999), 'y');
  assert.equal(pickMessage(config, 't', { minutes: 52 }), '52 dk, {missing}');
  assert.equal(pickMessage(config, 'empty'), null);
  assert.equal(pickMessage(config, 'missing'), null);
});
