import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { compareDecisions, breakEvenChase, lookUp, forgetStale, decide } from "./formula.js";

const cases = JSON.parse(readFileSync(new URL("./formula_cases.json", import.meta.url)));
const close = (actual, expected) => assert.ok(Math.abs(actual - expected) < 1e-9, `${actual} is not ${expected}`);

for (const c of cases) {
  test(`matches R: ${c.name}`, () => {
    const x = compareDecisions({
      p: c.p, valueIfStrike: c.value_if_strike, valueIfBall: c.value_if_ball,
      swingValue: c.swing_value, chaseRate: c.chase_rate, chaseValue: c.chase_value,
    });
    close(x.take, c.take);
    close(x.greenLight, c.green_light);
    close(x.difference, c.difference);
    close(breakEvenChase(c.p, c.swing_value - c.value_if_strike, c.chase_value - c.value_if_ball), c.break_even_chase);
  });
}

const data = {
  scenarios: ["as_3_0", "as_2_0", "as_3_1"],
  states: [{ state: "___ 0", value_if_strike: -0.07, value_if_ball: 0.16, gain: -0.02, cost: -0.27 }],
  batters: [{ id: 1, name: "A", has_history: true, p: [0.6], q: [0.05, 0.2, 0.3], low: [[-3], [-2], [-1]], high: [[1], [2], [3]] }],
};
const pick = { batter: 0, state: 0, scenario: 1 };

test("lookUp reads one batter, state and scenario", () => {
  const x = lookUp(data, pick);
  assert.equal(x.p, 0.6);
  assert.equal(x.chaseRate, 0.2);
  close(x.swingValue, -0.09);
  close(x.chaseValue, -0.11);
  assert.deepEqual([x.low, x.high], [-2, 2]);
});

test("decide uses the data and its range when nothing is changed", () => {
  const x = decide(data, pick, {});
  close(x.difference, 0.6 * -0.02 + 0.4 * 0.2 * -0.27);
  assert.deepEqual(x.range, [-2, 2]);
  assert.equal(x.breakEven, 0);
});

test("decide replaces only the changed values and drops the range", () => {
  const x = decide(data, pick, { swingValue: 0.03, chaseRate: 0 });
  close(x.difference, 0.6 * 0.1);
  assert.equal(x.inputs.p, 0.6);
  assert.equal(x.range, null);
});

test("forgetStale drops custom values once what they came from changes", () => {
  const all = { p: 0.5, swingValue: 0, chaseRate: 0.1, chaseValue: -0.2 };
  assert.deepEqual(forgetStale(all, "batter"), { swingValue: 0, chaseValue: -0.2 });
  assert.deepEqual(forgetStale(all, "state"), { chaseRate: 0.1 });
  assert.deepEqual(forgetStale(all, "scenario"), { p: 0.5, swingValue: 0, chaseValue: -0.2 });
});

const versus = {
  ...data,
  zone_state: [0.1],
  batters: [{ ...data.batters[0], zone: [0.2, 0.4] }],
  pitchers: [{ id: 9, name: "B", team: "", hand: 1, zone: -0.3 }],
};

test("lookUp rebuilds the strike chance against a chosen pitcher", () => {
  const average = lookUp(versus, { ...pick, pitcher: -1 });
  assert.equal(average.p, 0.6);
  const x = lookUp(versus, { ...pick, pitcher: 0 });
  const p = 1 / (1 + Math.exp(-(0.4 + 0.1 - 0.3)));
  close(x.p, p);
  // The range moves with the difference.
  const shift = (p - 0.6) * (-0.02 - 0.2 * -0.27);
  close(x.low, -2 + shift);
  close(x.high, 2 + shift);
});

test("a custom strike chance is dropped when the pitcher changes", () => {
  assert.deepEqual(forgetStale({ p: 0.5, chaseRate: 0.1 }, "pitcher"), { chaseRate: 0.1 });
});
