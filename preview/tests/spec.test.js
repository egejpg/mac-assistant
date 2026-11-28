// spec/*.json senaryolarını JS çekirdeğine karşı çalıştırır. Swift tarafı aynı dosyaları kullanır.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createMapper } from '../js/core/mapper.js';
import { StateMachine } from '../js/core/stateMachine.js';
import { PomodoroTimer } from '../js/core/pomodoro.js';
import { Stopwatch } from '../js/core/stopwatch.js';
import { TransitionPlayer } from '../js/core/transition.js';

const repo = new URL('../../', import.meta.url);
const json = (rel) => JSON.parse(readFileSync(new URL(rel, repo), 'utf8'));

const mapping = json('config/app-mapping.json');
const mapperCases = json('spec/mapper-cases.json');
const smCases = json('spec/state-machine-cases.json');
const pomoCases = json('spec/pomodoro-cases.json');
const swCases = json('spec/stopwatch-cases.json');
const trCases = json('spec/transition-cases.json');

const stateFor = createMapper(mapping);
for (const c of mapperCases.cases) {
  test(`mapper: ${c.name}`, () => {
    assert.equal(stateFor(c.input), c.expect);
  });
}

for (const s of smCases.scenarios) {
  test(`state machine: ${s.name}`, () => {
    const sm = new StateMachine(smCases.config, s.initial ?? 'neutral');
    for (const step of s.steps) {
      const got = sm.update(
        { activity: step.activity, idleSeconds: step.idle ?? 0, timer: step.timer ?? 'none' },
        step.t,
      );
      assert.equal(got, step.expect, `t=${step.t}`);
    }
  });
}

for (const s of pomoCases.scenarios) {
  test(`pomodoro: ${s.name}`, () => {
    const timer = new PomodoroTimer(pomoCases.config);
    for (const step of s.steps) {
      const events = timer[step.action](step.t);
      const e = step.expect;
      if (!e) continue;
      const at = `t=${step.t} ${step.action}`;
      if ('phase' in e) assert.equal(timer.phase, e.phase, `${at} phase`);
      if ('remaining' in e) assert.equal(timer.remaining(step.t), e.remaining, `${at} remaining`);
      if ('running' in e) assert.equal(timer.isRunning, e.running, `${at} running`);
      if ('signal' in e) assert.equal(timer.signal, e.signal, `${at} signal`);
      if ('events' in e) assert.deepEqual(events.map((x) => x.type), e.events, `${at} events`);
      if ('session' in e) {
        const session = events.find((x) => x.session)?.session;
        assert.ok(session, `${at} session missing`);
        assert.deepEqual(session, e.session, `${at} session`);
      }
    }
  });
}

for (const s of swCases.scenarios) {
  test(`stopwatch: ${s.name}`, () => {
    const sw = new Stopwatch(swCases.config);
    for (const step of s.steps) {
      const events = sw[step.action](step.t);
      const e = step.expect;
      if (!e) continue;
      const at = `t=${step.t} ${step.action}`;
      if ('elapsed' in e) assert.equal(sw.elapsed(step.t), e.elapsed, `${at} elapsed`);
      if ('running' in e) assert.equal(sw.isRunning, e.running, `${at} running`);
      if ('active' in e) assert.equal(sw.isActive, e.active, `${at} active`);
      if ('signal' in e) assert.equal(sw.signal, e.signal, `${at} signal`);
      if ('events' in e) assert.deepEqual(events.map((x) => x.type), e.events, `${at} events`);
      if ('session' in e) {
        const session = events.find((x) => x.session)?.session;
        assert.ok(session, `${at} session missing`);
        assert.deepEqual(session, e.session, `${at} session`);
      }
    }
  });
}

for (const s of trCases.scenarios) {
  test(`transition: ${s.name}`, () => {
    const player = new TransitionPlayer(trCases.config, s.initial, 0);
    for (const step of s.steps) {
      const view = player.update(step.state, step.t / 1000);
      const e = step.expect;
      if (!e) continue;
      const at = `t=${step.t}ms → ${step.state}`;
      if ('pose' in e) assert.equal(view.pose, e.pose, `${at} pose`);
      if ('poseSince' in e) assert.ok(Math.abs(view.poseSince * 1000 - e.poseSince) < 1e-6, `${at} poseSince ${view.poseSince * 1000} ≠ ${e.poseSince}`);
      if ('overlay' in e) assert.equal(view.overlayFrame, e.overlay, `${at} overlay`);
      if ('fade' in e) assert.equal(view.fade, e.fade, `${at} fade`);
    }
  });
}
