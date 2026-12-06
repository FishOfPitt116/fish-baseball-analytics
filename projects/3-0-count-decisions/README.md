# 3-0 count decisions

**Question:** on a 3-0 count, how much does it help a batter to take the pitch
versus swing at it?

**Data:** Retrosheet play-by-play, 2016-2025 regular season, with player names
from Lahman.

## Steps

Run everything: `Rscript projects/3-0-count-decisions/run_all.R`

| Step | Reads | Writes to `output/` |
|---|---|---|
| `01_build_dataset.R` | Retrosheet plays (downloaded and cached by the loaders), Lahman People | `three_oh_pas.parquet` |
| `02_pitch_outcome_charts.R` | `three_oh_pas.parquet` | `pie_1_took_vs_swung.png`, `pie_2_took_results.png`, `pie_3_swung_results.png` |

Step 1 takes about 2 minutes on an empty cache and a few seconds after that.

## The dataset

`three_oh_pas.parquet`: one row per plate appearance that reached a 3-0 count.
69,453 rows, 54 columns.

- `swung_3_0`: 0 = the batter took the 3-0 pitch, 1 = the batter swung at it.
- `pitch_3_0`: Retrosheet's code for the 3-0 pitch. `pitches` is the plate
  appearance's full pitch string, and `pitches_clean` is the same with
  non-pitch markers removed.
- Game: `season`, `date`, `gid`, `pn` (play number in the game), `inning`,
  `top_bot`, `score_v`, `score_h`.
- Game state, from the shared helpers in `R/game_state.R`, before (`_pre`) and
  after (`_post`) the plate appearance's final play: `outs_pre`/`outs_post`;
  runner IDs `br1_pre` to `br3_post`; `on1_pre` to `on3_post` (runner on
  first/second/third); `bases_pre`/`bases_post` (for example `"1_3"`); and
  `state_pre`/`state_post` (bases and outs, for example `"1_3 2"`, or
  `"3 outs"`).
- Runs: `runs` (scored on the play), `runs_roi` (scored from the start of the
  play to the end of the half-inning, including the play), `inning_runs`, and
  `inning_complete` (`FALSE` for walk-off and shortened half-innings: 433 rows).
- Players: `batteam`, `pitteam`, `batter`, `batter_name`, `pitcher`,
  `pitcher_name`, `bathand`, `pithand`.
- Result of the plate appearance: `event`, `ab`, `single`, `double`, `triple`,
  `hr`, `walk`, `k`, `hbp`, `sh`, `sf`, `rbi`.

### Definitions

- **Reached 3-0:** with non-pitch markers removed (pickoff throws, runners
  going, mid-at-bat plays, "no pitch"), the first three pitches were all balls.
  The fourth pitch is the 3-0 pitch.
- **Swung:** swinging strike, foul, foul tip, ball in play, and the bunt and
  pitchout variants.
- **Took:** ball, called strike, hit by pitch.
- **Plate appearances, not official at-bats,** so walks count.
- **Game state is at the start of the plate appearance's final play.** If a
  runner stole or advanced on a wild pitch earlier in the plate appearance,
  `state_pre` is after that movement, and runs scored on it aren't in
  `runs_roi`.
- **Left out:** intentional walks, and 37 plate appearances with no batter
  decision at 3-0 (18 automatic balls or strikes from pitch-clock violations,
  19 that ended before a 3-0 pitch was thrown).

## Findings so far

- Batters took 89.8% of 3-0 pitches (62,363) and swung at 10.2% (7,090). The
  swing rate stayed between 9.7% and 11.1% from 2016 to 2024, then dropped to
  8.3% in 2025.
- **When they took it:** 63.0% called strikes, 36.9% balls, 0.1% hit by pitch.
- **When they swung:** 43.1% put in play (345 home runs), 42.1% fouls
  (including foul tips and foul bunts), 14.8% swinging strikes.
- 60.2% of 3-0 plate appearances ended in a walk.

## Next

Run expectancy: build the base-out run expectancy matrix from complete
innings, then measure the runs each 3-0 decision gained or lost. Comparing
take versus swing fairly will need the count in the state (run expectancy at
3-0 versus 3-1 versus a walk), which the pitch strings provide.
