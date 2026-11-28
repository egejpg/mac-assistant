import { test } from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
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

// ---- config/animations.json ve eklenmiş sprite şeritleri ----
const repo = new URL('../../', import.meta.url);
const anim = JSON.parse(readFileSync(new URL('config/animations.json', repo), 'utf8'));

const ALL_STATES = ['reading', 'writing', 'watching', 'listening', 'focus', 'break', 'sleeping', 'neutral'];
const FRAME = 128;

test('kare boyutu 128×128', () => {
  assert.equal(anim.frameWidth, FRAME);
  assert.equal(anim.frameHeight, FRAME);
});

for (const state of ALL_STATES) {
  test(`sprite şeridi: ${state} — genişlik = kare × 128, yükseklik = 128, RGBA, süreler`, () => {
    const spec = anim.states[state];
    assert.ok(spec, `${state}: animations.json'da yok`);
    const file = new URL(`assets/${spec.sheet}`, repo);
    assert.ok(existsSync(file), `${state}: ${spec.sheet} bulunamadı`);
    const png = readFileSync(file);
    assert.equal(png.subarray(1, 4).toString('latin1'), 'PNG', `${state}: PNG değil`);
    const width = png.readUInt32BE(16), height = png.readUInt32BE(20);
    assert.equal(width, spec.frames * FRAME, `${state}: genişlik ${width}, beklenen ${spec.frames}×${FRAME}`);
    assert.equal(height, FRAME, `${state}: yükseklik ${height}, beklenen ${FRAME}`);
    assert.equal(png[25], 6, `${state}: şeffaflık için RGBA olmalı`);
    assert.ok(Array.isArray(spec.durationsMs), `${state}: durationsMs yok`);
    assert.equal(spec.durationsMs.length, spec.frames, `${state}: durationsMs uzunluğu kare sayısıyla uyuşmalı`);
  });
}

test('neutral: uzun bekleme + hızlı göz kırpma', () => {
  const spec = anim.states.neutral;
  const at = (t) => frameIndex(spec, t, anim.defaultFps);
  assert.deepEqual([0, 2.19, 2.21, 2.3, 2.42, 2.47].map(at), [0, 0, 1, 2, 3, 0]);
});

test('geçiş bulutu şeridi: genişlik = kare × 128, yükseklik = 128, RGBA, süreler', () => {
  const tr = anim.transition;
  assert.ok(tr, "animations.json'da transition anahtarı yok");
  assert.equal(anim.states.transition, undefined, 'transition bir durum değil, states altında olmamalı');
  const file = new URL(`assets/${tr.sheet}`, repo);
  assert.ok(existsSync(file), `${tr.sheet} bulunamadı`);
  const png = readFileSync(file);
  assert.equal(png.subarray(1, 4).toString('latin1'), 'PNG');
  assert.equal(png.readUInt32BE(16), tr.frames * FRAME, 'genişlik');
  assert.equal(png.readUInt32BE(20), FRAME, 'yükseklik');
  assert.equal(png[25], 6, 'RGBA olmalı');
  assert.deepEqual(tr.durationsMs, [70, 110, 100, 90]);
  assert.equal(tr.durationsMs.length, tr.frames);
  assert.ok(tr.swapAtFrame > 0 && tr.swapAtFrame < tr.frames, 'swapAtFrame aralık dışında');
});

test('her durum tam olarak bir duruş grubunda', () => {
  const groups = Object.values(anim.transition.postures).flat();
  assert.deepEqual([...groups].sort(), [...ALL_STATES].sort());
});
