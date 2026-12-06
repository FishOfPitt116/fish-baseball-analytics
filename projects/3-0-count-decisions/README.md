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
| `03_run_expectancy.R` | Retrosheet plays (all of them, not just 3-0), `three_oh_pas.parquet` | `re_matrix_by_season.parquet`, `re_matrix_2016_2025.parquet`, `three_oh_re24.parquet`, `re_matrix_2016_2025.png` |
| `04_count_run_values.R` | Retrosheet plays (every pitch), `three_oh_pas.parquet` | `re_count_matrix_by_season.parquet`, `re_count_matrix_2016_2025.parquet`, `three_oh_pitch_values.parquet`, `re_by_count.png`, `three_oh_value_by_state.png` |

Step 1 takes about 2 minutes on an empty cache and a few seconds after that.
Step 3 takes about 30 seconds, step 4 about a minute.

## Run expectancy (step 3)

- **The matrix** (`re_matrix()` in `R/run_expectancy.R`) is the average runs
  scored from each of the 24 base-out states to the end of the half-inning,
  built from every regular-season play in complete half-innings, not just 3-0
  plate appearances. `re_matrix_by_season.parquet` has one matrix per season;
  `re_matrix_2016_2025.parquet` pools all ten.
- **`three_oh_re24.parquet`** is the step 1 dataset plus, from its own
  season's matrix: `re_pre` (expected runs before the plate appearance's final
  play), `re_post` (after it; 0 after the third out) and `re24`
  (`re_post - re_pre + runs`, the runs the plate appearance added).

## Count-aware run expectancy (step 4)

- **Every pitch** of 2016-2025 becomes a row (`expand_pitches()` in
  `R/count_state.R`), with the count before it and the bases and outs when it
  was thrown. A pitch thrown before a stolen base gets the state before the
  steal.
- **The matrix** (`re_count_matrix()`) is the average runs to the end of the
  half-inning for each of the 288 combinations of base-out state and count.
- **`three_oh_pitch_values.parquet`**: one row per 3-0 pitch (69,453), keyed
  by `gid` and `pa_pn` (the `pn` of the plate appearance's final play, which
  is `pn` in `three_oh_pas.parquet`). Columns:
  - `swung_3_0`, `pitch` (Retrosheet code), `pitch_result` (Ball, Called
    strike, Hit by pitch, Put in play, Foul, Swinging strike; from the shared
    `pitch_result()`), `pa_end` (the pitch ended the plate appearance),
    `event`.
  - `bases_pre`, `outs_pre`, `state_pre`: when the 3-0 pitch was thrown.
    `count_post` is `"3-1"` after a strike or foul.
  - `re_pre` (expected runs at 3-0), `re_post` (after the pitch: 3-1, or the
    next batter at 0-0 after a walk, hit by pitch or ball in play; 0 after the
    third out) and `run_value` (`re_post - re_pre`, plus any runs scored if the
    pitch ended the plate appearance). Each season uses its own matrix.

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

### Run expectancy, 2016-2025 (expected runs to the end of the inning)

| Bases | 0 outs | 1 out | 2 outs |
|---|---|---|---|
| Empty | 0.50 | 0.27 | 0.10 |
| 1st | 0.89 | 0.53 | 0.23 |
| 2nd | 1.12 | 0.69 | 0.32 |
| 3rd | 1.38 | 0.96 | 0.37 |
| 1st & 2nd | 1.50 | 0.94 | 0.45 |
| 1st & 3rd | 1.79 | 1.20 | 0.50 |
| 2nd & 3rd | 2.00 | 1.40 | 0.57 |
| Loaded | 2.33 | 1.59 | 0.77 |

Bases empty with nobody out ranged from 0.47 (2022) to 0.54 (2019).

### Run value of 3-0 plate appearances (complete innings)

| Decision | PAs | Avg. expected runs before | Avg. runs added (RE24) |
|---|---|---|---|
| Took | 61,966 | 0.49 | +0.205 |
| Swung | 7,054 | 0.55 | +0.151 |

Read with care: this values the **whole plate appearance** from the state
before its final play, not the 3-0 pitch alone, and batters choose when to
swing (often with runners on, against pitchers who must throw strikes), so the
two groups aren't alike.

### Expected runs by count (bases empty, nobody out, 2016-2025)

| Balls | 0 strikes | 1 strike | 2 strikes |
|---|---|---|---|
| 0 | 0.50 | 0.46 | 0.41 |
| 1 | 0.54 | 0.49 | 0.43 |
| 2 | 0.61 | 0.55 | 0.47 |
| 3 | 0.74 | 0.66 | 0.57 |

Getting to 3-0 is worth about 0.23 runs over 0-0 with the bases empty and
nobody out, which is the head start step 3's numbers included.

### Runs added by the 3-0 pitch itself (complete innings)

| Decision | Pitches | Avg. expected runs at 3-0 | Avg. runs added | Total |
|---|---|---|---|---|
| Took | 61,966 | 0.69 | +0.006 | +362 |
| Swung | 7,054 | 0.75 | -0.048 | -338 |

| Result | Pitches | Avg. runs added |
|---|---|---|
| Took, ball (walk) | 22,789 | +0.123 |
| Took, called strike | 39,114 | -0.063 |
| Swung, put in play | 3,044 | -0.032 |
| Swung, foul | 2,970 | -0.059 |
| Swung, swinging strike | 1,040 | -0.063 |

- **Taking roughly breaks even; swinging costs about 0.05 runs a pitch.** A
  take is a walk 37% of the time (+0.12) and 3-1 the rest (-0.06). A swing is
  3-1 at best (foul, miss), and the average ball in play is worth less than the
  3-0 count it gave up, even with 345 home runs.
- Swinging comes out behind in most base-out states, most of all with the
  bases loaded (about -0.24 to -0.29 per swing, since a take often forces in a
  run). It comes out ahead in a few spots, mostly with two outs, such as 2nd and 3rd
  (+0.19 vs. 0.00, but on only 98 swings).
- **Still not a fair comparison.** Batters pick which 3-0 pitches to swing at
  (likely the hittable ones) and which pitchers to swing against, and those
  choices aren't in this data.

## Next

- Selection: Retrosheet doesn't have pitch location or type, so it can't say
  whether the 3-0 pitches swung at were strikes. Statcast can (zone,
  pitch type, exit velocity), which would allow comparing swings and takes on
  similar pitches.
- Batter and pitcher quality: compare within batters (does the same hitter do
  better swinging or taking?) or adjust for the pitcher's walk rate.
