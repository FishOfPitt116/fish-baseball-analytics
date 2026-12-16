// The math of the green light decision, in runs gained or lost from the 3-0
// count. compareDecisions and breakEvenChase repeat compare_decisions() and
// break_even_chase() in R/decision_value.R; formula_cases.json checks both.

export function compareDecisions({ p, valueIfStrike, valueIfBall, swingValue, chaseRate, chaseValue }) {
  const take = p * valueIfStrike + (1 - p) * valueIfBall;
  const greenLight = p * swingValue + (1 - p) * (chaseRate * chaseValue + (1 - chaseRate) * valueIfBall);
  return { take, greenLight, difference: greenLight - take };
}

// The chase rate below which the green light is ahead.
export function breakEvenChase(p, gain, cost) {
  if (gain <= 0) return 0;
  return cost < 0 ? Math.min((p * gain) / ((1 - p) * -cost), 1) : 1;
}

const logistic = (x) => 1 / (1 + Math.exp(-x));

// The data's numbers for one pick: { batter, state, scenario, pitcher }, each an
// index. No pitcher (-1) means the average over pitchers. Against a chosen one
// the strike chance is rebuilt from its pieces, and the range moves with the
// difference; the rest is the same, chase rate included.
export function lookUp(data, pick) {
  const batter = data.batters[pick.batter];
  const state = data.states[pick.state];
  const average = batter.p[pick.state];
  const pitcher = pick.pitcher >= 0 ? data.pitchers[pick.pitcher] : null;
  const p = pitcher ? logistic(batter.zone[pitcher.hand] + data.zone_state[pick.state] + pitcher.zone) : average;
  const chaseRate = batter.q[pick.scenario];
  const shift = (p - average) * (state.gain - chaseRate * state.cost);
  return {
    p,
    valueIfStrike: state.value_if_strike,
    valueIfBall: state.value_if_ball,
    swingValue: state.value_if_strike + state.gain,
    chaseRate,
    chaseValue: state.value_if_ball + state.cost,
    low: batter.low[pick.scenario][pick.state] + shift,
    high: batter.high[pick.scenario][pick.state] + shift,
  };
}

// The decision for a pick, with any custom values in place of the data's. The
// data's range says nothing about custom values, so it's dropped with them.
export function decide(data, pick, custom) {
  const { low, high, ...found } = lookUp(data, pick);
  const inputs = { ...found, ...custom };
  return {
    ...compareDecisions(inputs),
    inputs,
    breakEven: breakEvenChase(inputs.p, inputs.swingValue - inputs.valueIfStrike, inputs.chaseValue - inputs.valueIfBall),
    range: Object.keys(custom).length === 0 ? [low, high] : null,
  };
}

// Which custom values no longer apply when a picker changes.
const DEPENDS_ON = {
  batter: ["p", "chaseRate"],
  pitcher: ["p"],
  state: ["p", "swingValue", "chaseValue"],
  scenario: ["chaseRate"],
};

export function forgetStale(custom, changed) {
  return Object.fromEntries(Object.entries(custom).filter(([key]) => !DEPENDS_ON[changed].includes(key)));
}
