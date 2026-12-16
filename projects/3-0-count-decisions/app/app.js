import { decide, forgetStale } from "./formula.js";
import { paint, playerList } from "./picker.js";
import { playerSvg } from "./player.js";
import { teamColors } from "./teams.js";

const $ = (id) => document.getElementById(id);
// Inputs typed as percentages but used as shares.
const PERCENT = { p: true, chaseRate: true, swingValue: false, chaseValue: false };

const runs = (x) => {
  const text = x.toFixed(3);
  return Number(text) === 0 ? "0.000" : x > 0 ? `+${text}` : text.replace("-", "−");
};
const shown = (key, x) => (PERCENT[key] ? String(Math.round(x * 1000) / 10) : x.toFixed(3));

function start(data) {
  const pick = { batter: 0, pitcher: -1, state: 0, scenario: data.scenarios.indexOf("as_2_0") };
  let custom = {};

  // Names are unique in each list; a shared name gets the player's ID.
  const listed = (players) => {
    const counts = new Map();
    for (const p of players) counts.set(p.name, (counts.get(p.name) ?? 0) + 1);
    return players.map((p) => ({ label: counts.get(p.name) > 1 ? `${p.name} (${p.id})` : p.name, team: p.team }));
  };
  const hitters = listed(data.batters);
  // The pitcher list leads with the average pitcher, at -1 in the pick.
  const pitchers = [{ label: "Average pitcher", team: "" }, ...listed(data.pitchers)];

  const drawn = {}; // who each portrait shows, so it only animates on a change
  function portrait(role, index, player) {
    if (drawn[role] === index) return;
    drawn[role] = index;
    paint($(`${role}_portrait`), player.team);
    $(`${role}_portrait`).innerHTML = playerSvg(role); // redrawn, so it steps in again
    const hand = player.hand === undefined ? "" : `, throws ${player.hand === 0 ? "left" : "right"}`;
    $(`${role}_note`).textContent = teamColors(player.team).name + hand;
  }

  function render() {
    const batter = data.batters[pick.batter];
    const x = decide(data, pick, custom);
    const swing = x.difference > 0;

    portrait("batter", pick.batter, batter);
    portrait("pitcher", pick.pitcher, data.pitchers[pick.pitcher] ?? { team: "" });
    $("history_note").hidden = batter.has_history;
    $("history_note").textContent = "No earlier seasons for this hitter, so these numbers are close to league average.";
    $("verdict").textContent = swing ? "Green light" : "Take";
    document.querySelector(".result").dataset.verdict = swing ? "swing" : "take";
    const unclear = x.range && x.range[0] < 0 && x.range[1] > 0;
    $("margin").textContent =
      `Green light is ${Math.abs(x.difference).toFixed(3)} runs ${swing ? "better" : "worse"} than taking` +
      (x.range ? ` (likely ${runs(x.range[0])} to ${runs(x.range[1])})` : " with your numbers") +
      (unclear ? ". Too close to call." : ".");
    $("take").textContent = runs(x.take);
    $("green_light").textContent = runs(x.greenLight);
    document.querySelector(".choice.take").classList.toggle("best", !swing);
    document.querySelector(".choice.swing").classList.toggle("best", swing);
    $("break_even").textContent =
      x.breakEven <= 0 ? "Swinging at a strike gains nothing here, so no chase rate makes the green light pay."
      : x.breakEven >= 1 ? "The green light pays at any chase rate."
      : `The green light pays if the hitter chases fewer than ${(100 * x.breakEven).toFixed(0)}% of balls (here: ${(100 * x.inputs.chaseRate).toFixed(0)}%).`;

    for (const key of Object.keys(PERCENT)) {
      const input = $(key);
      // Leave a box being typed in alone.
      if (document.activeElement !== input) input.value = shown(key, x.inputs[key]);
      input.classList.toggle("custom", key in custom);
    }
    $("value_if_strike").textContent = runs(x.inputs.valueIfStrike);
    $("value_if_ball").textContent = runs(x.inputs.valueIfBall);
  }

  function change(what, index) {
    if (pick[what] === index) return;
    pick[what] = index;
    custom = forgetStale(custom, what);
    render();
  }

  const lists = [
    playerList({
      box: $("batter"), list: $("batter_list"), players: hitters, role: "batter",
      selected: () => pick.batter, choose: (i) => change("batter", i),
    }),
    playerList({
      box: $("pitcher"), list: $("pitcher_list"), players: pitchers, role: "pitcher",
      selected: () => pick.pitcher + 1, choose: (i) => change("pitcher", i - 1),
    }),
  ];

  const situation = () => {
    const bases = [1, 2, 3].map((n) => ($(`on${n}`).checked ? n : "_")).join("");
    const outs = document.querySelector("input[name=outs]:checked").value;
    change("state", data.states.findIndex((s) => s.state === `${bases} ${outs}`));
  };
  for (const input of document.querySelectorAll("fieldset input")) input.addEventListener("change", situation);

  $("scenario").addEventListener("change", (e) => change("scenario", data.scenarios.indexOf(e.target.value)));

  for (const key of Object.keys(PERCENT)) {
    $(key).addEventListener("input", (e) => {
      const value = e.target.valueAsNumber;
      if (Number.isNaN(value)) delete custom[key];
      else custom[key] = PERCENT[key] ? Math.min(Math.max(value, 0), 100) / 100 : value;
      render();
    });
    $(key).addEventListener("change", render);
    $(key).addEventListener("blur", render);
  }
  $("reset").addEventListener("click", () => { custom = {}; render(); });

  // "Change the numbers" slides open and shut, as the bracket does on FishCFB:
  // from a set height, then left to size itself once it's open.
  const toggle = $("numbers_toggle");
  const panel = $("numbers_panel");
  const isOpen = () => toggle.getAttribute("aria-expanded") === "true";
  toggle.addEventListener("click", () => {
    const open = !isOpen();
    panel.style.height = `${panel.offsetHeight}px`; // where it is now, even mid-slide
    panel.offsetHeight; // apply that before changing it
    panel.style.height = open ? `${panel.scrollHeight}px` : "0px";
    toggle.setAttribute("aria-expanded", String(open));
    panel.inert = !open; // nothing to tab into while it's shut
    if (open && getComputedStyle(panel).transitionDuration === "0s") panel.style.height = "auto";
  });
  panel.addEventListener("transitionend", (e) => {
    if (e.target === panel && isOpen()) panel.style.height = "auto";
  });

  // Start on a sample matchup of two well-known players, if they're there, and
  // reset any form values the browser remembered.
  const position = (players, name) => players.findIndex((p) => p.label === name);
  pick.batter = Math.max(position(hitters, "Juan Soto"), 0);
  pick.pitcher = Math.max(position(pitchers, "Paul Skenes"), 0) - 1;
  for (const restore of lists) restore();
  $("scenario").value = data.scenarios[pick.scenario];
  for (const n of [1, 2, 3]) $(`on${n}`).checked = false;
  document.querySelector("input[name=outs][value='0']").checked = true;
  pick.state = data.states.findIndex((s) => s.state === "___ 0");
  $("status").hidden = true;
  $("app").hidden = false;
  render();
}

try {
  const response = await fetch("data.json");
  if (!response.ok) throw new Error(`HTTP ${response.status}`);
  start(await response.json());
} catch (error) {
  $("status").textContent = "The data didn't load. Try reloading the page.";
  console.error(error);
}
