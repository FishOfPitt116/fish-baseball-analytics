// A list of players: a text box that opens a scrolling list of its own width,
// with each player's drawing and team.
import { playerSvg } from "./player.js";
import { teamColors } from "./teams.js";

const plain = (text) => text.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLowerCase();

// Positions of the names holding every typed word, ignoring case and accents.
export function matchNames(names, query) {
  const words = plain(query).split(/\s+/).filter(Boolean);
  return names.flatMap((name, i) => (words.every((w) => plain(name).includes(w)) ? [i] : []));
}

export function stepIndex(current, delta, length) {
  return length === 0 ? -1 : Math.min(Math.max(current + delta, 0), length - 1);
}

export function paint(element, team) {
  const { jersey, trim } = teamColors(team);
  element.style.setProperty("--jersey", jersey);
  element.style.setProperty("--trim", trim);
}

// players: [{ label, team }]. selected() gives the current one's position, and
// choose(position) is called when another is picked. Returns a function that
// puts the current name back in the box.
export function playerList({ box, list, players, role, selected, choose }) {
  const options = players.map(({ label, team }, i) => {
    const option = document.createElement("li");
    option.id = `${list.id}_${i}`;
    option.role = "option";
    option.dataset.index = i;
    paint(option, team);
    option.innerHTML = playerSvg(role);
    option.append(
      Object.assign(document.createElement("span"), { className: "name", textContent: label }),
      Object.assign(document.createElement("span"), { className: "team", textContent: team }),
    );
    return option;
  });
  const none = Object.assign(document.createElement("li"), { className: "none", textContent: "No player by that name" });
  list.replaceChildren(...options, none);
  const labels = players.map((p) => p.label);
  let matches = [];
  let active = -1; // position in matches

  function highlight(position) {
    options[matches[active]]?.classList.remove("active");
    active = position;
    const option = options[matches[active]];
    option?.classList.add("active");
    option?.scrollIntoView({ block: "nearest" });
    box.setAttribute("aria-activedescendant", option?.id ?? "");
  }
  function show(query) {
    highlight(-1);
    matches = matchNames(labels, query);
    const found = new Set(matches);
    options.forEach((option, i) => {
      option.hidden = !found.has(i);
      option.setAttribute("aria-selected", String(i === selected()));
    });
    none.hidden = matches.length > 0;
    list.hidden = false;
    box.setAttribute("aria-expanded", "true");
    highlight(query ? stepIndex(-1, 1, matches.length) : matches.indexOf(selected()));
  }
  function close() {
    list.hidden = true;
    box.setAttribute("aria-expanded", "false");
    box.removeAttribute("aria-activedescendant");
    box.value = labels[selected()];
  }
  function pickOne(index) {
    choose(index);
    close();
  }
  const open = () => {
    if (!list.hidden) return;
    show("");
    box.select(); // typing replaces the name
  };
  box.addEventListener("focus", open);
  box.addEventListener("click", open);
  box.addEventListener("blur", close);
  box.addEventListener("input", () => show(box.value));
  box.addEventListener("keydown", (e) => {
    if (e.key === "ArrowDown" || e.key === "ArrowUp") {
      e.preventDefault();
      if (list.hidden) open();
      else highlight(stepIndex(active, e.key === "ArrowDown" ? 1 : -1, matches.length));
    } else if (e.key === "Enter" && !list.hidden && active >= 0) {
      e.preventDefault();
      pickOne(matches[active]);
    } else if (e.key === "Escape") close();
  });
  // Pressing in the list (a name or the scroll bar) mustn't take focus from the box.
  list.addEventListener("mousedown", (e) => e.preventDefault());
  list.addEventListener("click", (e) => {
    const option = e.target.closest("[role=option]");
    if (option) pickOne(Number(option.dataset.index));
  });
  return close;
}
