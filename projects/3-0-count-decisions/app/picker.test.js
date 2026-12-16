import { test } from "node:test";
import assert from "node:assert/strict";
import { matchNames, stepIndex } from "./picker.js";
import { teamColors, TEAMS } from "./teams.js";

const names = ["Aaron Judge", "Salvador Pérez", "Juan Soto", "Austin Wells"];

test("matchNames finds every name holding each typed word, in any case or accent", () => {
  assert.deepEqual(matchNames(names, ""), [0, 1, 2, 3]);
  assert.deepEqual(matchNames(names, "perez"), [1]);
  assert.deepEqual(matchNames(names, "  SOTO ju "), [2]);
  assert.deepEqual(matchNames(names, "au"), [3]);
  assert.deepEqual(matchNames(names, "zzz"), []);
});

test("stepIndex moves through the list and stops at its ends", () => {
  assert.equal(stepIndex(0, 1, 4), 1);
  assert.equal(stepIndex(3, 1, 4), 3);
  assert.equal(stepIndex(0, -1, 4), 0);
  assert.equal(stepIndex(-1, 1, 4), 0);
  assert.equal(stepIndex(0, 1, 0), -1);
});

test("teamColors knows all thirty teams and falls back to gray", () => {
  assert.equal(Object.keys(TEAMS).length, 30);
  for (const { jersey, trim } of Object.values(TEAMS)) {
    assert.match(jersey, /^#[0-9a-f]{6}$/);
    assert.match(trim, /^#[0-9a-f]{6}$/);
  }
  assert.equal(teamColors("NYY"), TEAMS.NYY);
  assert.equal(teamColors("").name, "");
});
