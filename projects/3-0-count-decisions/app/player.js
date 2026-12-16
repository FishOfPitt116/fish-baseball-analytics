// Original drawings of a player, head and shoulders: a hitter with the bat on
// the shoulder, or a pitcher holding the ball by the glove.
// The cap and jersey take the --jersey and --trim colors of the element around it.

const BAT = `<g class="bat">
    <path d="M45 44 57.5 7.5a3.6 3.6 0 0 1 6.8 2.3L50 46z" fill="#c89b63" />
  </g>`;

// Drawn after the body, so the glove sits in front of the jersey.
const GLOVE = `<g class="glove">
    <circle cx="51" cy="42" r="4.2" fill="#f4f1ea" />
    <path d="M48.6 39.2c1.4 1.8 1.4 3.8 0 5.6M53.4 39.2c-1.4 1.8-1.4 3.8 0 5.6" fill="none" stroke="#c0392b" stroke-width="0.8" />
    <path d="M40 47c0-5 3-6 4-3 0-4 4-5 4.500-1 1-3 5-2 4 1 3-2 6 1 3 4-1 7-5 10-10 9s-6-5-5.500-10z" fill="#9a6a3a" stroke="#5e3f20" stroke-width="1" />
  </g>`;

export const playerSvg = (role = "batter") => `<svg class="player" viewBox="0 0 64 64" aria-hidden="true">
  ${role === "batter" ? BAT : ""}
  <g class="body">
    <path class="jersey" d="M6 64c1-13 8-19 18-21l8 5 8-5c10 2 17 8 18 21z" />
    <path class="trim" d="M24 43l8 5 8-5M32 48v16" />
    <g class="head">
      <path class="skin" d="M27 37h10v7l-5 4-5-4z" />
      <ellipse class="skin" cx="32" cy="27" rx="11" ry="13" />
      <path class="cap" d="M20 24C19 12 25 8 32 8s13 4 12 16c-7-3-17-3-24 0z" />
      <path class="brim" d="M21 23c5-3.5 17-3.5 22 0l2 3c-8-3.5-18-3.5-26 0z" />
      <circle class="button" cx="32" cy="8.5" r="1.8" />
    </g>
  </g>
  ${role === "pitcher" ? GLOVE : ""}
</svg>`;
