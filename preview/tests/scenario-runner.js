// spec/engine-cases.json ve spec/display-cases.json için ortak senaryo çalıştırıcısı.
// Swift karşılığı: core/Tests/AssistantCoreTests/ScenarioRunner.swift
import assert from 'node:assert/strict';
import { AssistantEngine, describeEvent, utcTimeOf } from '../js/core/engine.js';
import { timerView, describeButton } from '../js/core/display.js';

export function runScenario(spec, s) {
  const behavior = structuredClone(spec.behavior);
  for (const [section, values] of Object.entries(s.behavior ?? {})) behavior[section] = { ...(behavior[section] ?? {}), ...values };
  // Günler UTC'ye göre (t=0 → 1970-01-01): sonuç makinenin saat diliminden bağımsız.
  const timeOf = utcTimeOf;
  let engine = new AssistantEngine({ mapping: spec.mapping, behavior, now: 0, timeOf });
  const input = {};
  for (const step of s.steps) {
    let events = [];
    let accepted;
    let view;
    if (step.restart) {
      // Uygulama kapanıp açıldı: yalnızca kaydedilen durum (JSON'dan geçirilmiş) ve oturum kaydı taşınır.
      const snapshot = JSON.parse(JSON.stringify(engine.snapshot()));
      engine = new AssistantEngine({ mapping: spec.mapping, behavior, now: step.t, snapshot, focusLog: engine.focusLog, exams: engine.exams, timeOf });
    } else if (step.view) view = timerView(engine, spec.ui, step.t);
    else if ('exams' in step) engine.exams = step.exams;
    else if ('greet' in step) events = engine.greet(step.greet, step.t);
    else if (step.poke) events = engine.poke(step.t);
    else if ('timer' in step) events = engine.timer(step.timer, step.t);
    else if ('mode' in step) accepted = engine.setTimerMode(step.mode);
    else {
      if ('app' in step) input.bundleId = step.app;
      if ('title' in step) input.windowTitle = step.title;
      events = engine.tick({ ...input }, step.idle ?? 0, step.t);
    }
    const e = step.expect;
    if (!e) continue;
    const at = `${s.name} @ t=${step.t}`;
    if ('events' in e) assert.deepEqual(events.map(describeEvent), e.events, `${at} events`);
    if ('state' in e) assert.equal(engine.state, e.state, `${at} state`);
    if ('mode' in e) assert.equal(engine.timerMode, e.mode, `${at} mode`);
    if ('accepted' in e) assert.equal(accepted, e.accepted, `${at} accepted`);
    if ('sessions' in e) assert.equal(engine.focusLog.sessions.length, e.sessions, `${at} sessions`);
    if ('elapsed' in e) assert.equal(engine.stopwatch.elapsed(step.t), e.elapsed, `${at} elapsed`);
    if ('view' in e) {
      for (const [key, want] of Object.entries(e.view)) {
        const got = ['start', 'pause', 'stop'].includes(key) ? describeButton(view[key]) : view[key];
        assert.equal(got, want, `${at} view.${key}`);
      }
    }
  }
}
