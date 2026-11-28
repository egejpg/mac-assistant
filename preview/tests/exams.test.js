import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { addDays, daysBetween, nextExam } from '../js/core/exams.js';

const spec = JSON.parse(readFileSync(new URL('../../spec/exam-cases.json', import.meta.url), 'utf8'));

test('sınav: gün farkı (artık yıl, ay/yıl geçişi, geçersiz tarih)', () => {
  for (const [from, to, want] of spec.daysBetween) assert.equal(daysBetween(from, to), want, `${from} → ${to}`);
});

test('gün ekleme (ay/yıl sonu, artık yıl, geçersiz)', () => {
  for (const [key, n, want] of spec.addDays) assert.equal(addDays(key, n), want, `${key} + ${n}`);
});

test('sınav: en yakın sınav', () => {
  for (const c of spec.nextExam) {
    const got = nextExam(c.exams, c.today);
    assert.deepEqual(got && { name: got.exam.name, days: got.days }, c.expect, JSON.stringify(c));
  }
});
