# 3-0 count decisions

**Question:** should a 3-0 count be an automatic take? How much does it help a
batter to take the 3-0 pitch versus swing at it, and when, if ever, is
swinging better?

**Data:** Statcast pitch-by-pitch, 2016-2025 regular season (location, pitch
type, speed, batted-ball data), with player names from the Chadwick Bureau
register. Retrosheet play-by-play is used only to check the Statcast results
(step 4), and its earlier results are kept below as a baseline.

## Steps

Run everything: `Rscript projects/3-0-count-decisions/run_all.R` (about 17
minutes; most of it is adding game state to every pitch of ten seasons and
fitting the zone models). After a change, rebuild from the first step you added
or changed, reusing the earlier output: `Rscript
projects/3-0-count-decisions/run_all.R 9` runs step 9 onward.

| Step | Reads | Writes to `output/` |
|---|---|---|
| `01_build_dataset.R` | Statcast pitches (every pitch, to add game state), player IDs | `three_oh_pitches.parquet` |
| `02_pitch_outcome_charts.R` | `three_oh_pitches.parquet` | `pie_1_took_vs_swung.png`, `pie_2_took_results.png`, `pie_3_swung_results.png` |
| `03_run_expectancy.R` | Statcast pitches (every pitch), `three_oh_pitches.parquet` | `re_count_matrix_by_season.parquet`, `re_count_matrix_2016_2025.parquet`, `three_oh_pitch_values.parquet`, `re_matrix_2016_2025.png`, `re_by_count.png`, `three_oh_value_by_state.png` |
| `04_retrosheet_check.R` | Retrosheet plays (every pitch), `three_oh_pitch_values.parquet`, `re_count_matrix_2016_2025.parquet` | `retrosheet_match.parquet` |
| `05_build_all_pitches.R` | Statcast pitches (every pitch) | `all_pitches/season=<year>.parquet` (one file per season) |
| `06_player_characteristics.R` | `all_pitches/` | `pitcher_characteristics.parquet`, `batter_characteristics.parquet` |
| `07_zone_model_comparison.R` | `all_pitches/`, `pitcher_characteristics.parquet`, `batter_characteristics.parquet` | `zone_model_scores.csv`, `zone_model_test_predictions.parquet`, `zone_model_scores.png` |
| `08_count_interaction_test.R` | `all_pitches/`, `pitcher_characteristics.parquet`, `batter_characteristics.parquet` | `count_interaction_scores.csv`, `count_interaction_differences.csv` |
| `09_compact_model.R` | `all_pitches/`, `pitcher_characteristics.parquet`, `batter_characteristics.parquet`, `zone_model_test_predictions.parquet` | `compact_model_order.csv`, `compact_model_sizes.csv`, `compact_model_scores.csv`, `compact_model_effects.csv` |
| `10_zone_importance.R` | `all_pitches/`, `pitcher_characteristics.parquet`, `batter_characteristics.parquet` | `zone_importance_groups.csv`, `zone_importance_without.csv`, `zone_importance_inputs.csv`, `zone_importance_effects.csv` |
| `11_final_zone_model.R` | `all_pitches/`, `pitcher_characteristics.parquet`, `batter_characteristics.parquet`, player IDs | `zone_model_final.rds`, `zone_chances_2025.parquet`, `zone_model_rolling_scores.csv`, `zone_model_rolling_calibration.csv` |
| `12_auto_take.R` | `re_count_matrix_2016_2025.parquet`, `three_oh_pitch_values.parquet`, `all_pitches/`, `pitcher_characteristics.parquet`, `batter_characteristics.parquet`, `zone_model_final.rds`, `zone_chances_2025.parquet` | `take_values_2025.parquet`, `take_values_by_state.csv`, `take_check.csv` |
| `13_swing_values.R` | `re_count_matrix_2016_2025.parquet`, `three_oh_pitch_values.parquet`, `take_values_by_state.csv` | `swing_pitches.parquet`, `swing_values_by_state.csv` |
| `14_decision.R` | `take_values_by_state.csv`, `take_values_2025.parquet`, `swing_values_by_state.csv`, `swing_pitches.parquet` | `decision_by_state.csv`, `decision_sensitivity.csv`, `decision_2025.parquet` |
| `15_swing_dataset.R` | Statcast pitches (every pitch), `re_count_matrix_2016_2025.parquet` | `swing_data.parquet`, `swing_result_values.csv` |
| `16_swing_traits.R` | `all_pitches/` | `batter_swing_traits.parquet`, `pitcher_swing_traits.parquet` |
| `17_direct_swing_model.R` | `swing_data.parquet`, `swing_result_values.csv`, `batter_swing_traits.parquet`, `pitcher_swing_traits.parquet` | `swing_direct_predictions.parquet`, `swing_direct_choices.csv` |
| `18_outcome_swing_model.R` | as step 17 | `swing_outcome_predictions.parquet`, `swing_outcome_choices.csv` |
| `19_swing_model_choice.R` | as step 17, and steps 17 and 18's files | `swing_model_scores.csv`, `swing_result_scores.csv`, `swing_model_final.rds` |
| `20_chase_rate.R` | `all_pitches/` | `batter_chase_rates.parquet`, `chase_rate_scores.csv` |
| `21_chase_model.R` | `all_pitches/`, `batter_characteristics.parquet`, `pitcher_characteristics.parquet`, `batter_chase_rates.parquet` | `chase_model_scores.csv`, `chase_model_final.rds`, `batter_chase_estimates.parquet` and `.csv` |
| `22_green_light.R` | steps 5, 11-13, 15, 20 and 21's files | `green_light_states.csv`, `decision_by_batter_state.parquet`, `decision_by_batter.csv`, `decision_summary_by_state.csv`, `decision_checks.csv`, `decision_matchups_2025.parquet` |

Steps 1 and 3 take about 5 minutes each, step 4 about 2, step 5 about 4, step 6 under 1, step 7 about 11. Statcast comes from
the private release files (see the repo README); it's never committed.

## Figures

Charts made for writing about the project live in `figures/`, one script per
chart. The number on a script says which step's output it draws. `run_all.R`
runs them after the steps, or run one on its own:

```sh
Rscript projects/3-0-count-decisions/figures/01_swing_rate_by_season.R
```

`figures/theme.R` holds what the charts share (colors, theme, the key beside the
footnote). The charts from steps 2, 3 and 7 are still drawn inside those steps.

| Figure script | Reads | Writes to `output/figures/` |
|---|---|---|
| `01_swing_rate_by_season.R` | `three_oh_pitches.parquet` | `swing_rate_by_season.png` |

## The dataset

`three_oh_pitches.parquet`: one row per 3-0 pitch, which is also one row per
plate appearance that reached 3-0. 69,515 rows.

- `swung_3_0`: 0 = the batter took the 3-0 pitch, 1 = the batter swung at it.
  `description` is Statcast's pitch description, `pitch_result` the shared
  label (Ball, Called strike, Hit by pitch, Put in play, Foul, Swinging
  strike). `pa_end`: the 3-0 pitch ended the plate appearance. `pa_event`:
  how the plate appearance ended (`walk`, `single`, `field_out`, ...).
- Game: `season`, `game_date`, `game_pk`, `at_bat_number`, `pitch_number`,
  `home_team`, `away_team`, `inning`, `inning_topbot`, `batting_team`,
  `fielding_team`, `bat_score`, `fld_score`.
- Players: `batter`, `pitcher` (MLB IDs), `batter_name`, `pitcher_name`,
  `batter_retro_id`, `pitcher_retro_id`, `stand`, `p_throws`,
  `n_thruorder_pitcher` (times through the order).
- The pitch: `pitch_type`, `pitch_name`, `release_speed`,
  `release_spin_rate`, `pfx_x`, `pfx_z` (movement), `plate_x`, `plate_z`
  (location), `sz_top`, `sz_bot` (the batter's strike zone), `zone`
  (Statcast's zone: 1-9 in the strike zone, 11-14 outside), `in_zone`.
  108 pitches have no location.
- Batted ball: `bb_type`, `launch_speed`, `launch_angle`, `hit_distance_sc`,
  `estimated_ba_using_speedangle`, `estimated_woba_using_speedangle`,
  `woba_value`, and Savant's own `delta_run_exp`.
- Game state when the pitch was thrown, from the shared
  `statcast_game_state()`: `on1_pre`/`on2_pre`/`on3_pre`, `bases_pre`
  (for example `"1_3"`), `outs_pre`, `state_pre` (for example `"1_3 2"`),
  `count_pre` (`"3-0"`), `count_post` (`"3-1"` after a strike or foul, `NA` if
  the pitch ended the plate appearance), `state_post` (the next batter's state
  if it ended the plate appearance, or `"3 outs"`), `runs` (scored on the
  pitch's play, if it ended the plate appearance), `runs_roi` (from the pitch
  to the end of the half-inning), `inning_runs`, `inning_complete` (`FALSE`
  for walk-off and shortened half-innings).

`three_oh_pitch_values.parquet` (step 3) is the same plus `re_pre`, `re_post`
and `run_value`.

### Definitions

- **The 3-0 pitch** is the one thrown with Statcast's `balls` = 3 and
  `strikes` = 0 (the count before the pitch).
- **Swung:** swinging strike, foul, foul tip, ball in play, and the bunt and
  pitchout versions. **Took:** ball, called strike, hit by pitch, pitchout.
- **Left out:** 6,167 intentional walks (from 2023 they're four automatic
  balls, so they pass through 3-0) and 18 3-0 pitches with no batter decision
  (automatic balls and strikes from pitch-clock violations).
- **In zone:** Statcast's `zone` 1-9, the rulebook zone for that batter, not
  the umpire's call.
- **Game state** is when the pitch was thrown, so a runner who stole earlier
  in the plate appearance is already on the next base.

## Run expectancy (step 3)

- **Every pitch** of 2016-2025 gets a base-out state and a count, and the
  **count-aware matrix** (`re_count_matrix()`) is the average runs to the end
  of the half-inning for each of the 288 combinations, from complete
  half-innings, one matrix per season. `re_count_matrix_2016_2025.parquet`
  pools the ten. Its 0-0 column is the usual 24-state base-out matrix (runs
  from the start of a plate appearance).
- **Each 3-0 pitch is valued on its own**, with its season's matrix:
  `re_pre` (expected runs at 3-0), `re_post` (after it: 3-1, or the next
  batter at 0-0 after a walk, hit by pitch or ball in play; 0 after the third
  out) and `run_value` (`re_post - re_pre`, plus any runs scored if the pitch
  ended the plate appearance).

## Check against Retrosheet (step 4)

Retrosheet's pitch strings are an independent record of the same pitches.
- **The 3-0 pitches match one by one:** 69,397 matched on date, batter,
  pitcher, inning and outs (99.8% of either source); 118 only in Statcast, 56
  only in Retrosheet. On the matched pitches, swing or take agrees on every
  one, and the result on all but 3.
- **The matrices agree:** across the 282 states seen at least 500 times, the
  largest difference is 0.008 runs and the average 0.0003. Bases empty and
  nobody out, they're identical to three decimals at every count.
- **The run values agree:** swung -0.0479 in both; took +0.0057 (Statcast)
  vs. +0.0058 (Retrosheet).

## Findings so far

- Batters took 89.8% of 3-0 pitches (62,420) and swung at 10.2% (7,095). The
  swing rate stayed between 9.7% and 11.1% from 2016 to 2024, then dropped to
  8.3% in 2025. About 62% of 3-0 pitches are in the strike zone.
- **When they took it:** 63.0% called strikes, 36.9% balls, 0.1% hit by pitch.
- **When they swung:** 43.1% put in play, 42.2% fouls (including foul tips and
  foul bunts), 14.8% swinging strikes.

### Expected runs at the start of a plate appearance, 2016-2025

| Bases | 0 outs | 1 out | 2 outs |
|---|---|---|---|
| Empty | 0.50 | 0.27 | 0.10 |
| 1st | 0.89 | 0.53 | 0.23 |
| 2nd | 1.11 | 0.69 | 0.33 |
| 3rd | 1.38 | 0.96 | 0.37 |
| 1st & 2nd | 1.49 | 0.94 | 0.45 |
| 1st & 3rd | 1.79 | 1.20 | 0.50 |
| 2nd & 3rd | 1.99 | 1.41 | 0.60 |
| Loaded | 2.33 | 1.59 | 0.77 |

Bases empty with nobody out ranged from 0.47 (2022) to 0.54 (2019).

### Expected runs by count (bases empty, nobody out, 2016-2025)

| Balls | 0 strikes | 1 strike | 2 strikes |
|---|---|---|---|
| 0 | 0.50 | 0.46 | 0.41 |
| 1 | 0.54 | 0.49 | 0.43 |
| 2 | 0.61 | 0.55 | 0.47 |
| 3 | 0.74 | 0.66 | 0.57 |

Getting to 3-0 is worth about 0.23 runs over 0-0 with the bases empty and
nobody out.

### Runs added by the 3-0 pitch (complete innings)

| Decision | Pitches | Avg. expected runs at 3-0 | Avg. runs added | Total |
|---|---|---|---|---|
| Took | 62,023 | 0.70 | +0.006 | +354 |
| Swung | 7,059 | 0.75 | -0.048 | -338 |

| Result | Pitches | Avg. runs added |
|---|---|---|
| Took, ball (walk) | 22,809 | +0.123 |
| Took, called strike | 39,150 | -0.063 |
| Swung, put in play | 3,044 | -0.032 |
| Swung, foul | 2,974 | -0.059 |
| Swung, swinging strike | 1,041 | -0.063 |

- **Taking roughly breaks even; swinging costs about 0.05 runs a pitch.** A
  take is a walk 37% of the time (+0.12) and 3-1 the rest (-0.06). A swing is
  3-1 at best (foul, miss), and the average ball in play is worth less than the
  3-0 count it gave up.
- Swinging comes out behind in most base-out states, most of all with the
  bases loaded (about -0.21 to -0.45 per swing relative to taking, since a take
  often forces in a run). It comes out ahead in a few spots, mostly with two
  outs, such as 2nd and 3rd (+0.19 vs. 0.00, but on only 98 swings).

### In the strike zone or not (complete innings)

| Pitch | Decision | Pitches | Avg. runs added |
|---|---|---|---|
| In zone | Took | 36,696 | -0.054 |
| In zone | Swung | 5,975 | -0.042 |
| Out of zone | Took | 25,327 | +0.093 |
| Out of zone | Swung | 1,084 | -0.078 |

- **On a 3-0 strike, swinging is slightly better than taking** (-0.042 vs.
  -0.054 a pitch). Taking a strike isn't free: most become called strikes, and
  3-1 is worth less than 3-0.
- **On a 3-0 ball, swinging is costly** (-0.078 vs. +0.093): it gives up a
  walk that was about to happen.
- So the overall edge for taking comes from balls: batters can't always tell
  in time, and swinging at a ball throws away a likely walk. This is a first
  look; batters still pick which strikes to swing at.

### Baseline: the Retrosheet version

Before the move to Statcast, the same steps ran on Retrosheet play-by-play
(2016-2025, 69,453 3-0 pitches, names from Lahman). Its results, which
Statcast reproduces (step 4):

- Took 89.8% / swung 10.2%; took +0.006 a pitch (61,966 pitches), swung
  -0.048 (7,054).
- By result: ball +0.123, called strike -0.063, put in play -0.032, foul
  -0.059, swinging strike -0.063.
- It also valued each **whole** 3-0 plate appearance from the start of its
  final play (RE24): took +0.205, swung +0.151. That measure counted the value
  of getting to 3-0 and of everything after the 3-0 pitch, so it was replaced
  by the per-pitch values above.

## Every pitch (step 5)

`all_pitches/`: one row per regular-season pitch of 2016-2025, 6,690,644 rows,
one Parquet file per season. Read it with
`arrow::open_dataset("projects/3-0-count-decisions/output/all_pitches")`.
It's for modelling where pitchers throw (in the zone or not) from what is
known before the pitch, with the count as one input, and later the swing
outcomes.

- **Before the pitch:** `batter`, `pitcher`, `stand`, `p_throws`,
  `n_thruorder_pitcher`, `balls`, `strikes`, `count_pre`, `outs_pre`,
  `bases_pre`, `state_pre`, `inning`, `inning_topbot`, `pitcher_home`,
  `bat_score`, `fld_score`, `score_margin` (batting team's lead).
- **What happened:** `swing` (TRUE swing, FALSE take), `description`, `events`,
  `pitch_type`, `release_speed`, `pfx_x`, `pfx_z`, `plate_x`, `plate_z`,
  `sz_top`, `sz_bot`, `zone`, `in_zone` (Statcast's zone 1-9), and the batted
  ball (`bb_type`, `launch_speed`, `launch_angle`,
  `estimated_woba_using_speedangle`, `woba_value`).
- **`in_strike_zone`:** any part of the ball touches the zone (the rulebook
  definition, and ABS's), from `in_strike_zone()`. It differs from `in_zone`
  on 0.09% of pitches (6,029).
- **Left out** (`zone_model_exclusion()`): 26,374 pitches in intentional-walk
  plate appearances, 12,008 with no location, 2,179 automatic balls and
  strikes, 690 pitchouts. The 3-0 pitches are 69,407, the 69,515 of step 1
  less the 108 with no location.
- **Share of pitches in the strike zone, by count:** 0-0 52.9%, 1-0 54.2%,
  2-0 58.0%, **3-0 61.9%**, 3-1 61.1%, 3-2 57.8%, 0-2 32.4%, 1-2 37.7%.

## Player characteristics (step 6)

Traits of each pitcher and batter, to say why players differ, not only who they
are. A season's values come only from the player's **earlier** seasons (the
previous three), shrunk toward the league average of those seasons,
`(sum + 100 * league) / (n + 100)`, so they never include the pitch being
predicted. The first season (2016) gets no rows, and a player with no history
gets the league average and `has_history = FALSE`. Both files have one row per
player and season (`pitcher` or `batter`, `season`, `n_prior`, `has_history`).

- **Pitchers:** `zone_rate` (overall, in hitter's counts, when ahead, with three
  balls), `first_pitch_zone`, `velocity`, `fastball_share`, `heart_share`
  (Statcast zone 5), `walk_rate`, `strikeout_rate`.
- **Batters:** `chase_rate`, `zone_swing_rate`, `zone_contact_rate`,
  `swing_rate_hitters`, `swing_rate_three_balls`, `zone_height`,
  `contact_quality`, `walk_rate`, `strikeout_rate`.
- **Coverage:** 7,489 pitcher-seasons and 7,238 batter-seasons; 76% and 78% have
  history. Of the 3-0 pitches since 2017, 87% have a pitcher with history and
  93% a batter.
- **Stability** (earlier seasons vs. the same season, players with 300+
  qualifying pitches): batters' chase rate 0.82, zone contact 0.79, zone swing
  0.78, zone height 0.79; pitchers' velocity 0.90, fastball share 0.82, zone
  rate 0.57, zone rate when ahead 0.66, in hitter's counts 0.49, heart share
  0.40. Zone rate with three balls is only measurable for 17 pitchers, so it
  will carry little weight.

## Zone model comparison (step 7)

How well can the chance a 3-0 pitch is in the strike zone (any part of the ball
touches it) be predicted from the pitcher, the batter and the situation? This is
the shared first stage of the auto-take and green-light questions. Every model
below is fit on the same pitches and scored on 3-0 pitches it hasn't seen.

- **Splits:** train 2017-2022 (2016 has no earlier seasons for the
  characteristics), validation 2023 (early stopping, penalties, tree depth),
  test 2024-2025 (13,978 3-0 pitches, scored once).
- **Models:** boosted trees (xgboost, depth 4 or 6 picked on validation), a
  mixed model with random effects per pitcher and batter (`mgcv::bam`, empirical
  Bayes), a penalized regression (glmnet) and a plain logistic regression on
  the 10 inputs the trees rely on most (picked on the training seasons only).
- **Two training sets:** every count (the count as 11 0/1 inputs, read off at
  3-0) or 3-0 pitches only (40,530). **Two tracks:** the pitcher's and batter's
  characteristics only, or also each player's identity (a shrunk effect, or the
  player's overall rate with the pitch's own season left out). A player needs
  200 training pitches (10 in the 3-0-only set) to get an effect of their own.
- **Baselines:** the overall 3-0 zone rate (61.5% in the training seasons) and
  the count alone, which score the same.
- **Gain** is log loss improvement over the overall 3-0 rate on the test
  pitches, with a 95% interval from resampling batters (positive is better).
  `zone_model_scores.png` plots it.

| Model | Trained on | Inputs | Gain | AUC | Calibration slope |
|---|---|---|---|---|---|
| xgboost | every count | characteristics + identity | +0.0032 (+0.0019, +0.0045) | 0.545 | 1.06 |
| xgboost | every count | characteristics | +0.0025 (+0.0014, +0.0036) | 0.543 | 1.14 |
| Penalized regression | 3-0 only | characteristics | +0.0025 (+0.0012, +0.0037) | 0.542 | 0.92 |
| Penalized regression | 3-0 only | characteristics + identity | +0.0024 (+0.0010, +0.0037) | 0.539 | 0.78 |
| xgboost | 3-0 only | characteristics + identity | +0.0024 (+0.0012, +0.0036) | 0.539 | 0.91 |
| xgboost | 3-0 only | characteristics | +0.0022 (+0.0013, +0.0030) | 0.541 | 1.23 |
| Empirical Bayes | 3-0 only | characteristics | +0.0022 (+0.0008, +0.0036) | 0.540 | 0.79 |
| Logistic, top 10 inputs | 3-0 only | characteristics | +0.0016 (+0.0007, +0.0024) | 0.534 | 1.09 |
| Empirical Bayes | every count | characteristics | +0.0007 (-0.0000, +0.0016) | 0.516 | 0.62 |
| Penalized regression | every count | characteristics | +0.0003 (-0.0005, +0.0011) | 0.516 | 0.63 |
| Logistic, top 10 inputs | every count | characteristics | +0.0005 (-0.0002, +0.0013) | 0.513 | 0.56 |
| Empirical Bayes | every count | characteristics + identity | -0.0027 (-0.0043, -0.0010) | 0.506 | 0.11 |
| Empirical Bayes + 3-0 effect | every count | characteristics + identity | -0.0034 (-0.0055, -0.0015) | 0.515 | 0.21 |
| Count only | every count | the count | +0.0000 | 0.500 | |

(The full 19 rows are in `zone_model_scores.csv`.)

- **A weak but real signal.** The best models gain about 0.0025 log loss (0.4%)
  with an AUC of 0.54; the intervals exclude zero. Across deciles of the
  validation winner's prediction, the chance runs from about 54% to 69%, against
  61.5% overall. Where the pitch goes is mostly unpredictable from what is known
  before it is thrown.
- **The top models are tied.** Seven candidates are within 0.001 of each other,
  inside their intervals. The best on validation (penalized regression, 3-0
  only, with identity) is not the best on test (xgboost, every count, with
  identity), so picking a single winner means little.
- **Pooling every count doesn't help.** xgboost does as well either way, and
  the linear models do much worse on every count (about +0.0005 vs. +0.0022).
  Their calibration slopes are 0.56-0.63, so the traits' effects are weaker at
  3-0 than in other counts and one shared effect per trait is too strong. Step 8
  tests this with effects that vary by count.
- **Player identity adds little or nothing.** It leaves the 3-0 only models
  about where they were and hurts the every-count mixed models. It only raises
  one of them, the every-count xgboost.
- **Inputs the trees rely on most** (by gain, training seasons only; the ranking,
  not an effect size). Every count: the pitcher's zone rate when ahead, zone
  rate, walk rate, first-pitch zone rate and zone rate in hitter's counts,
  the batter's contact quality and chase rate, throwing hand, outs, runner on
  second. 3-0 only: the pitcher's walk rate, zone rate with three balls, share
  thrown over the middle, velocity and strikeout rate, and the batter's walk
  rate, zone contact rate, chase rate, zone swing rate and contact quality.
  This ranking scores one column at a time, so it can understate an input spread
  over several columns, such as the situation (see step 10).

Caveats: intervals resample batters, not pitchers. The validation scores are a
little flattering, since validation chose early stopping and penalties. The test
seasons have been looked at by later steps too. The same pitches and seed give
the same models (the fit sorts the pitches, since reading them keeps no order);
a different seed can move an xgboost gain by around 0.001.

## Do other counts help, with effects that change by count? (step 8)

Step 7's linear models did much worse on every count than on 3-0 pitches alone,
but gave each trait one effect for every count. Step 8 refits the penalized
regression letting the pitcher's and batter's traits and handedness have a
different effect by count. Same splits as step 7, so this is a second look at
the 2024-2025 test pitches.

| Model (penalized regression) | Gain over the 3-0 rate | AUC |
|---|---|---|
| 3-0 pitches only | +0.0025 (+0.0012, +0.0037) | 0.542 |
| Every count, effects by balls and strikes | +0.0024 (+0.0010, +0.0037) | 0.541 |
| Every count, separate 3-0 effects | +0.0021 (+0.0011, +0.0030) | 0.540 |
| Every count, one effect per trait | +0.0007 (-0.0001, +0.0015) | 0.516 |

- **The shared effect was the problem.** Letting effects change with the count
  gains 0.0014-0.0017 over one effect per trait (both intervals exclude zero).
- **Other counts add nothing beyond that.** Against 3-0 only, the two flexible
  models score -0.0004 (-0.0010, +0.0002) and -0.0001 (-0.0010, +0.0008). The
  final zone model can train on 3-0 pitches only.
- **Pitcher traits act differently at 3-0.** For example, zone rate when ahead
  has a slightly positive shared effect and a negative one at 3-0. The traits are
  correlated, so no single number should be read on its own.
- This step runs glmnet's whole penalty path. Step 7 used the default, which
  stops early, so its every-count penalized regression reads +0.0003 rather than
  +0.0007. Its conclusions don't change.

## A small model (step 9)

A plain logistic regression on 3-0 pitches: the batter's contact quality plus a
few pitcher traits and parts of the situation, added one at a time in the order
that best predicts left-out training seasons. Seven inputs scored best on 2023
(five was within 0.0002).

| Input (one standard deviation more) | Zone chance, others held equal | On its own |
|---|---|---|
| Runner on second (yes vs. no is about 2.4 of these) | -1.7 points (-2.1, -1.2) | -2.0 |
| Pitcher's walk rate (1.7 points) | -1.5 points (-2.1, -0.9) | -2.2 |
| Inning (2.6 innings later) | -1.4 points (-1.8, -0.9) | -1.6 |
| Batter's contact quality (.030 of expected wOBA) | -1.0 points (-1.4, -0.5) | -0.9 |
| Runner on third | -1.0 points (-1.5, -0.5) | -1.4 |
| Pitcher's zone rate with three balls (2.8 points) | +0.9 points (+0.3, +1.4) | +1.9 |
| Outs (0.8 more) | -0.7 points (-1.2, -0.2) | -1.1 |

- **On the test pitches** it gains +0.0022 (+0.0010, +0.0034) over the overall
  3-0 rate (AUC 0.541, calibration slope 0.86).
- **It keeps nearly all of the full model's accuracy:** the difference is 0.0003
  (-0.0004 to +0.0007 either way).
- **The chances are narrow:** 56% to 66% from the 10th to the 90th percentile.
- An earlier three-input version left the situation out and kept only about 60%
  of the full model's gain. The situation was added after step 10, which had
  looked at the test seasons, so their score here is a little less independent.
- These are associations, not causes.

## What the zone model relies on (step 10)

Step 7's penalized regression on 3-0 pitches (pitcher and batter
characteristics, situation, handedness), examined on the 2024-2025 pitches.
This describes the model; it wasn't used to choose inputs.

| Group | Rise in log loss when shuffled | Rise when refit without it |
|---|---|---|
| Pitcher traits | 0.0023 (0.0015, 0.0031) | 0.0016 (0.0009, 0.0024) |
| Game situation | 0.0021 (0.0012, 0.0030) | 0.0007 (-0.0001, 0.0017) |
| Batter traits | 0.0003 (0.0000, 0.0007) | 0.0001 (-0.0002, 0.0004) |
| Handedness | 0.0002 (-0.0001, 0.0004) | 0.0001 (-0.0002, 0.0003) |

| Input, from its 10th to 90th percentile | Change in zone chance |
|---|---|
| Inning (1st to 8th) | -3.5 points |
| Pitcher's walk rate (6% to 10%) | -3.3 points |
| Pitcher's zone rate with three balls (55% to 63%) | +2.5 points |
| Batter's contact quality (.291 to .356) | -2.2 points |
| Pitcher's first-pitch zone rate (49% to 57%) | +1.6 points |
| Batter's chase rate (22% to 34%) | -1.5 points |

- **Pitcher traits matter most, and the situation matters too.** The inning and
  the runners on base are the two inputs that hurt most when shuffled. With
  first base open and a runner on second or third, the 2017-2022 zone rate was
  54-57%, against 63% with the bases empty.
- **The situation result is less firm:** refitting without it loses less, with
  an interval that includes zero.
- **Batter traits add little as a group,** though contact quality and chase rate
  move the chance in the expected direction.
- Correlated traits (the pitcher's several zone rates) share credit, so a single
  trait's size or sign shouldn't be read on its own.

## The final zone model (step 11)

A penalized regression on 3-0 pitches with the pitcher's and batter's
characteristics, the situation and handedness.

**How accurate it is:** each season scored by a model fit only on the seasons
before it (from 2017). There is no 2026 data yet.

| Season scored | 3-0 pitches | Gain over the flat rate | AUC |
|---|---|---|---|
| 2021 | 7,711 | +0.0025 (+0.0009, +0.0041) | 0.540 |
| 2022 | 7,195 | +0.0038 (+0.0022, +0.0054) | 0.557 |
| 2023 | 7,320 | +0.0036 (+0.0018, +0.0056) | 0.550 |
| 2024 | 6,835 | +0.0016 (-0.0002, +0.0034) | 0.538 |
| 2025 | 7,143 | +0.0032 (+0.0016, +0.0048) | 0.547 |
| All | 36,204 | +0.0029 (+0.0021, +0.0038) | 0.547 |

- **It beats the flat rate in every season,** though 2024's interval reaches zero.
- **The chances are trustworthy:** across deciles, predicted 54%-67% against
  55%-69% actual (calibration slope 1.06). Pitchers with no earlier history are
  calibrated too.

**The final fit** uses all 61,828 3-0 pitches from 2017-2025 and is saved to
`output/zone_model_final.rds`. For any matchup:

```r
model <- readRDS("projects/3-0-count-decisions/output/zone_model_final.rds")
zone_chance(model, data.frame(pitcher = "669923", batter = "592450", season = 2025,
                              bases_pre = "_2_", inning = 7))
```

`pitcher` and `batter` are MLB IDs (`player_ids()` maps them to names). The
season's characteristics come from the three seasons before it. The interval is
the model's uncertainty (refits on resampled pitchers), not the spread of one
pitch.

**2025 table** (`zone_chances_2025.parquet`): every pitcher against every batter
with at least 100 plate appearances in 2025, **bases empty, nobody out, first
inning, pitcher at home**. That situation draws more strikes than average, so the
middle of the table is 67%, not the 63% of all 2025 3-0 pitches. The chance
runs from 64% to 70% over the middle 80% of matchups, with intervals about 3
points wide.

## What an automatic take is worth (step 12)

`take = p * value_if_strike + (1 - p) * value_if_ball`, in runs gained or lost
from the 3-0 count. `p` is step 11's chance the pitch is in the zone; a ball is
a walk (with any run it forces in) and a strike is 3-1. Umpires are assumed to
call the zone. The two values come from the ten-season run expectancy table,
since one season has too few plate appearances in the rarer base-out states.

- **Bases empty, nobody out:** a called strike is -0.074 runs and a walk
  +0.159, so taking breaks even when 68% of pitches are strikes.
- **2025 matchups in that situation:** -0.004 to +0.011 runs over the middle
  80%, median +0.004. Taking is close to break-even for almost everyone.
- **By situation:** most of the 24 states are within 0.04 of zero. Taking loses
  the most with runners on 2nd and 3rd and nobody out, or 1st and 2nd and two
  outs (-0.06). It gains the most with the bases loaded and nobody out (+0.25)
  and a runner on 3rd with nobody out (+0.20), both rare; in the latter the
  table even has 3-1 worth more than 3-0, which is noise.

**Against the pitches batters really took** (2021-2025, complete innings, each
season's `p` from a model fit on the seasons before it):

| Pitches taken | Model's `p` | In the zone | Called strike | Predicted runs | Actual runs |
|---|---|---|---|---|---|
| 32,405 | 61.2% | 59.6% | 62.9% | +0.0102 | +0.0068 |

- **The predictions are close,** 0.003 runs high, and close state by state.
- **Umpires call more strikes than the zone holds:** 3.3 points more on these
  pitches, worth about 0.008 runs. So with human umpires a take is worth less
  than the zone alone implies; automated calls would remove the gap.
- **Taken pitches are a selected group.** Batters swing mostly at strikes, so
  fewer taken pitches are in the zone (59.6%) than the model expects of all
  3-0 pitches. Under an automatic take every pitch counts, so `p` is the right
  chance for the policy.

## Green light against automatic take (steps 13 and 14)

`green light = p * S + (1 - p) * [q * C + (1 - q) * value_if_ball]`. A first
pass with league averages, from real 3-0 pitches only (complete innings): `S`
(swinging at a pitch in the zone), `q` (chasing one outside it) and `C` (what
the chase is worth). Averages are by base-out state, leaning toward the league
where a state has few swings.

- **A swing at a strike** was worth 0.017 runs more than taking it (5,979
  swings), all from balls in play: a foul or miss goes to 3-1, like a strike.
- **A chase** was worth 0.190 runs less than taking the ball (1,070 chases, 4.1%
  of balls).
- **League average:** the green light is ahead by 0.0078 runs a 3-0 pitch (95%
  interval 0.0008 to 0.015). The two break even at a 15% chase rate.
- **It depends on chasing and on how good the swings stay:**

| Chase rate | All of the gain on strikes | Half | None |
|---|---|---|---|
| 0% | +0.0107 | +0.0054 | 0 |
| 4.1% (observed) | +0.0078 | +0.0024 | -0.0029 |
| 10% | +0.0036 | -0.0018 | -0.0072 |
| 20% | -0.0036 | -0.0090 | -0.0143 |
| 30% | -0.0108 | -0.0161 | -0.0215 |

- **By situation it is mostly unclear.** Only 3 of 24 states have an interval
  clear of zero, all favoring the green light: bases empty with two outs
  (+0.012), runner on 3rd with one out (+0.035) and 2nd and 3rd with two outs
  (+0.058). With 24 states, one could be chance.
- **Bases empty, nobody out** leans toward taking (-0.009, interval -0.021 to
  +0.004), so every 2025 matchup in that situation does too. With league-average
  swings, matchups differ only through `p`.

**Read with care:** these are swings batters chose to make, usually at pitches
they liked. A green light for everyone would likely gain less on strikes and
chase more, and either one shrinks or reverses the edge.

## Data for the swing model (steps 15 and 16)

The next pass makes `S` depend on who is hitting and pitching. 3-0 swings are
few, so swings at strikes from other counts are kept too, to be weighted by how
much they help predict 3-0 swings.

- **Only the result carries over** (foul or miss, out, single, extra-base hit,
  home run), priced on 3-0: a foul or miss goes to 3-1; a ball in play is worth
  what balls in play of that kind produced from the same base-out state
  (1.16 million of them, any count). Bases empty, nobody out: out -0.455, foul
  or miss -0.074, single +0.156, extra-base hit +0.397, home run +0.768.
- **3-0 swings are different.** Of 5,997 at strikes, 5.4% were home runs,
  against 2.4% to 3.5% in the other six counts (about 1.08 million swings).
  Who swings explains only a little: the 3-0 swingers had homered on 6.0% of
  balls in play in earlier seasons, against about 5.0% in other counts. The
  count itself probably matters too, such as hitters waiting for one pitch.
- **Batter traits carry over well** from earlier seasons (contact rate 0.80,
  hard hit rate 0.73, expected wOBA 0.67, home run rate 0.59). Pitchers' whiff
  rate does too (0.64), but what they allow on contact barely does (home runs
  0.19, expected wOBA 0.18).

## Does who's swinging change `S`? (steps 17 to 19)

Two models of the runs a 3-0 swing at a strike gains over a foul or miss: a
**direct** regression, and an **outcome** model (ball in play or not, then which
result, priced by base-out state). Each uses batter and pitcher traits, the
situation and the count, with other counts weighted as much as helps. For each
season 2021-2025 everything is chosen on earlier seasons; 3,081 3-0 swings are
scored. Step 18 takes most of an hour.

| Model | Improvement in squared error over the league average |
|---|---|
| League result rates, priced by state | +0.0015 (-0.0003, +0.0033) |
| Direct, 3-0 only | +0.0003 (-0.0000, +0.0006) |
| Direct, learned weights | +0.0002 (-0.0004, +0.0009) |
| Outcome, 3-0 only | +0.0015 (-0.0003, +0.0033) |
| Outcome, learned weights | +0.0010 (-0.0006, +0.0027) |

- **No model is clearly better than the league average,** so `S` stays a
  league value.
- **The players add nothing measurable.** The outcome models do no better than
  league rates priced by state, and their result chances don't either (log loss
  gain +0.0018, -0.0027 to +0.0064, with learned weights). Predicted home run
  chance runs only from 5.3% to 5.7% across fifths of swings.
- **Other counts didn't help:** the learned weights were small or changed from
  season to season, and never clearly beat 3-0 alone.
- **This is a limit of the data, not proof hitters are alike.** 3,081 swings,
  from hitters already selected to swing, can only reveal large differences.

## How often would a batter chase? (step 20)

`q`, the chance a green-lit batter swings at a pitch outside the zone, can't be
measured on 3-0, where most batters are told to take. Instead each batter's
chasing is measured against the league's in the same count, and the level is
set separately. The count weights are the ones that best predict a batter's
chase rate the next season on 2-0 and 3-1 (78,269 balls, 2021-2025).

| What it used | Log loss gain per ball over the league average |
|---|---|
| 2-0 and 3-1 only | 0.0063 |
| plus 0-0, 1-0, 2-1 | 0.0071 |
| plus 3-2 | 0.0064 |
| plus 0-1, 0-2, 1-1, 1-2, 2-2 | 0.0061 |
| learned weights | 0.0071 |

- **Chosen weights:** 2-0 and 3-1 count in full; 0-0, 1-0, 2-1 and 3-2 count 0.1
  each. Only the earlier counts clearly help.
- **Batters chase far less on 3-0:** 4.1% of balls, against 21.7% on 2-0 and 3-1.
- **The ordering holds on 3-0:** the fifth of batters who chase least elsewhere
  chased 2.4% of 3-0 balls, the fifth who chase most 6.5%. Who gets to swing on
  3-0 may be part of that.
- **2025 batters, swinging as on 2-0 and 3-1:** median 22%, and only 4% are
  below the 15% chase rate where step 14's league averages break even.

The data can rank batters but can't say how much a green-lit batter would hold
back, so the final answer should cover chase rates from about 4% to 22%.

## A chase rate for every batter (step 21)

The chance of swinging at a pitch outside the zone if a 3-0 green light looks
like batting at 2-0 or 3-1: a penalized logistic regression on the batter's
chase ratio (step 20) and other traits, the pitcher's traits, the situation and
the count. Scored on the 78,269 balls on 2-0 and 3-1 of 2021-2025, each season
by a model fit on earlier ones.

| Version | Log loss | Gain over step 20 |
|---|---|---|
| League rate by count | 0.532 | -0.0074 |
| Step 20's ratio times the league rate | 0.525 | 0 |
| Model, 2-0 and 3-1 only | 0.522 | +0.0021 (+0.0016, +0.0025) |

- **The model clearly beats the simpler ratio,** and its chances match what
  happened: 0.143 to 0.319 predicted by fifth, 0.141 to 0.315 actual.
- **Other counts didn't help:** every test season chose a weight of zero.
- **Every 2025 batter has a rate** (673; 115 without history get close to the
  league's), at 2-0 and at 3-1, averaged over the same 500 3-0 pitchers and
  situations. Median 20.7% at 2-0 and 27.0% at 3-1.
- **Few would be under 15%,** step 14's league break-even: 56 batters at 2-0
  and 5 at 3-1. Juan Soto is lowest (9%), Salvador Pérez highest (41%), at 2-0.

## The answer: automatic take or green light (step 22)

`difference = p * gain + (1 - p) * q * cost`, for every 2025 batter in all 24
base-out states. `gain` (swinging at a strike, less taking it) and `cost`
(chasing, less taking the ball) are the league's 3-0 swing results priced in
each state. `q` is each batter's chase rate if they chase as they do on 3-0
today (median 4%), as on 2-0 (21%) or as on 3-1 (27%).

**The situation decides it, much more than the batter.** Chasing as on 2-0:

| Outs | Green light ahead for (nearly) everyone | Automatic take |
|---|---|---|
| 0 | 2nd and 3rd | every other state |
| 1 | 2nd; 3rd; 2nd and 3rd | the rest |
| 2 | every state but loaded | loaded |

- **Why:** with two outs a walk adds little and an out costs little, so a hit is
  worth swinging for. With nobody out or a walk that forces runners along, the
  walk is worth too much.
- **Bases empty, nobody out** (the most common spot) is a take even with no
  chasing: a swing at a strike is worth 0.020 runs less than taking it (-0.027
  to -0.013). So every 2025 matchup in that spot is a take.
- **The batter rarely changes the call.** Chasing as on 2-0, batters disagree
  only with 1st and 3rd and one out, 2nd and 3rd and nobody out, and (barely)
  2nd and one out. The assumed chase rate changes it in more states: bases
  empty or a runner on 1st with one out, and loaded with two outs.

**Runs per 3-0 pitch against always taking, league average:**

| Chase rate | Green light every time | Green light only in the states where it's ahead |
|---|---|---|
| 0% | +0.0086 | +0.0135 |
| 4.1% | +0.0053 | +0.0119 |
| 10% | +0.0006 | +0.0109 |
| 20% | -0.0074 | +0.0093 |
| 27% | -0.0130 | +0.0083 |

- **A blanket green light** breaks even at about a 10% chase rate. Chasing as on
  2-0 or 3-1, it loses.
- **Picking the situations** stays ahead at any of these chase rates. If swings
  at strikes are really 0.02 runs worse than observed, it still gains 0.006 (at
  10% chasing).
- **The "picked" column flatters a little:** the states are chosen with the same
  numbers that score them.

**Limits:** these are expected runs, so score and inning don't count, though late
in a close game they would. Swing results are the league's, from swings batters
chose to make. Pitchers might throw differently to a lineup that swings on 3-0.

## Next

The question has an answer (step 22). What would sharpen it: win probability in
place of runs, so score and inning count; some way to learn how much a
green-lit batter holds back; and more seasons of 3-0 swings.
