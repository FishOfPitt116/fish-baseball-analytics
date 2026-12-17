# 3-0 count decisions

**Question:** should a 3-0 count be an automatic take? How much does it help a
batter to take the 3-0 pitch versus swing at it, and when, if ever, is
swinging better?

**Data:** Statcast pitch-by-pitch, 2016-2025 regular season (location, pitch
type, speed, batted-ball data), with player names from the Chadwick Bureau
register. Retrosheet play-by-play is used only to check the Statcast results
(step 4). The findings are written up separately; this README is a map of the
code.

## Layout

```
projects/3-0-count-decisions/
├── 01_*.R ... 23_*.R   numbered steps, run in order (see Steps)
├── run_all.R           runs every step, then the figures
├── figures/            article figure scripts, numbered by the step whose data they draw
├── app/                the take-or-swing web page: HTML, JavaScript, tests, export_data.R, publish.sh
├── infra/              the page's AWS hosting (CloudFormation) and its tests
└── output/             everything the steps write (git-ignored; rerun to recreate)
```

## Steps

Run everything: `Rscript projects/3-0-count-decisions/run_all.R` (about an
hour and a half; most of it is the two swing models, steps 15 and 16). After a
change, rebuild from the first step you added or changed, reusing earlier
output: `Rscript projects/3-0-count-decisions/run_all.R 9` runs step 9 onward.

| Step | Reads | Writes to `output/` |
|---|---|---|
| `01_build_dataset.R` | Statcast pitches (every pitch, to add game state), player IDs | `three_oh_pitches.parquet` |
| `02_pitch_outcome_charts.R` | `three_oh_pitches.parquet` | `pie_1_took_vs_swung.png`, `pie_2_took_results.png`, `pie_3_swung_results.png` |
| `03_run_expectancy.R` | Statcast pitches (every pitch), `three_oh_pitches.parquet` | `re_count_matrix_by_season.parquet`, `re_count_matrix_2016_2025.parquet`, `three_oh_pitch_values.parquet`, `re_matrix_2016_2025.png`, `re_by_count.png`, `three_oh_value_by_state.png` |
| `04_retrosheet_check.R` | Retrosheet plays (every pitch), `three_oh_pitch_values.parquet`, `re_count_matrix_2016_2025.parquet` | `retrosheet_match.parquet` |
| `05_league_average_decision.R` | Statcast pitches (every pitch), `three_oh_pitch_values.parquet`, `re_count_matrix_2016_2025.parquet` | `league_decision.csv`, `league_sensitivity.csv`, `take_values_by_state.csv`, `swing_values_by_state.csv` |
| `06_build_all_pitches.R` | Statcast pitches (every pitch) | `all_pitches/season=<year>.parquet` (one file per season) |
| `07_player_characteristics.R` | `all_pitches/` | `pitcher_characteristics.parquet`, `batter_characteristics.parquet` |
| `08_zone_model_comparison.R` | `all_pitches/`, `pitcher_characteristics.parquet`, `batter_characteristics.parquet` | `zone_model_scores.csv`, `zone_model_test_predictions.parquet`, `zone_model_scores.png` |
| `09_count_interaction_test.R` | `all_pitches/`, `pitcher_characteristics.parquet`, `batter_characteristics.parquet` | `count_interaction_scores.csv`, `count_interaction_differences.csv` |
| `10_compact_model.R` | `all_pitches/`, `pitcher_characteristics.parquet`, `batter_characteristics.parquet`, `zone_model_test_predictions.parquet` | `compact_model_order.csv`, `compact_model_sizes.csv`, `compact_model_scores.csv`, `compact_model_effects.csv` |
| `11_zone_importance.R` | `all_pitches/`, `pitcher_characteristics.parquet`, `batter_characteristics.parquet` | `zone_importance_groups.csv`, `zone_importance_without.csv`, `zone_importance_inputs.csv`, `zone_importance_effects.csv` |
| `12_final_zone_model.R` | `all_pitches/`, `pitcher_characteristics.parquet`, `batter_characteristics.parquet`, player IDs | `zone_model_final.rds`, `zone_chances_2025.parquet`, `zone_model_rolling_scores.csv`, `zone_model_rolling_calibration.csv` |
| `13_swing_dataset.R` | Statcast pitches (every pitch), `re_count_matrix_2016_2025.parquet` | `swing_data.parquet`, `swing_result_values.csv` |
| `14_swing_traits.R` | `all_pitches/` | `batter_swing_traits.parquet`, `pitcher_swing_traits.parquet` |
| `15_direct_swing_model.R` | `swing_data.parquet`, `swing_result_values.csv`, `batter_swing_traits.parquet`, `pitcher_swing_traits.parquet` | `swing_direct_predictions.parquet`, `swing_direct_choices.csv` |
| `16_outcome_swing_model.R` | as step 15 | `swing_outcome_predictions.parquet`, `swing_outcome_choices.csv` |
| `17_swing_model_choice.R` | as step 15, and steps 15 and 16's files | `swing_model_scores.csv`, `swing_result_scores.csv`, `swing_model_final.rds` |
| `18_chase_rate.R` | `all_pitches/` | `batter_chase_rates.parquet`, `chase_rate_scores.csv` |
| `19_chase_model.R` | `all_pitches/`, `batter_characteristics.parquet`, `pitcher_characteristics.parquet`, `batter_chase_rates.parquet` | `chase_model_scores.csv`, `chase_model_final.rds`, `batter_chase_estimates.parquet` and `.csv` |
| `20_green_light.R` | steps 5, 6, 12, 13, 18 and 19's files | `green_light_states.csv`, `decision_by_batter_state.parquet`, `decision_by_batter.csv`, `decision_summary_by_state.csv`, `decision_checks.csv`, `decision_matchups_2025.parquet` |
| `21_hitter_quality.R` | `all_pitches/`, `swing_result_values.csv`, `batter_swing_traits.parquet` | `swings_all_counts.parquet`, `hitter_quality.parquet` |
| `22_swing_adjustment.R` | `swings_all_counts.parquet`, `hitter_quality.parquet`, `swing_result_values.csv` | `swing_adjustment_predictions.parquet`, `swing_adjustment_permuted.csv` |
| `23_swing_adjustment_tests.R` | `swing_adjustment_predictions.parquet`, `swing_result_values.csv` | `swing_adjustment_tenths.csv`, `swing_adjustment_scores.csv`, `swing_adjustment_checks.csv` |

Steps 1 and 3 take about 5 minutes each, step 4 about 2, step 6 about 4, step 7 under 1, step 8 about 11. Statcast data is never committed.

**Reproducing it:** the steps read 2016-2025 Statcast through `statcast_pitches()`
(see the repo README). Without access to the author's private release files,
each season is downloaded from Savant directly, about 30-40 minutes a season, so
roughly 5 to 7 hours for the ten seasons before the steps themselves start.

## Figures

Charts made for writing about the project live in `figures/`, one script per
chart. The number on a script says which step's output it draws. `run_all.R`
runs them after the steps, or run one on its own:

```sh
Rscript projects/3-0-count-decisions/figures/01_swing_rate_by_season.R
```

`figures/theme.R` holds what the charts share (colors, theme, the key beside the
footnote). The charts from steps 2, 3 and 8 are still drawn inside those steps.

| Figure script | Reads | Writes to `output/figures/` |
|---|---|---|
| `01_swing_rate_by_season.R` | `three_oh_pitches.parquet` | `swing_rate_by_season.png` |
| `05_what_moves_the_verdict.R` | `league_sensitivity.csv` | `what_moves_the_verdict.png` |
| `20_swing_value_by_state.R` | `green_light_states.csv` | `swing_value_by_state.png` |
| `23_swing_value_by_hitter_tenth.R` | `swing_adjustment_tenths.csv` | `swing_value_by_hitter_tenth.png` |

## The web page

`app/` is a small static page showing the step 20 answer: pick a hitter, a
pitcher, the runners and the outs, and see whether to take or give the green
light. It fits no model. `app/export_data.R` turns the step results into the
page's data file and copies the page to `output/app/`.

```sh
Rscript projects/3-0-count-decisions/app/export_data.R              # results in output/
Rscript projects/3-0-count-decisions/app/export_data.R <folder>     # results elsewhere
python3 -m http.server -d projects/3-0-count-decisions/output/app   # then open http://localhost:8000
node --test projects/3-0-count-decisions/app/*.test.js             # the page's JavaScript
```

The export needs step 6's `all_pitches/`, step 12's model, step 20's files and
2025 Statcast. `app/formula.js` repeats the math in `R/decision_value.R`, and
both are tested against `app/formula_cases.json`.

### Hosting

`infra/site.yaml` is one CloudFormation stack (`fishball-3-0-site`, `us-east-1`): a
private S3 bucket behind CloudFront at a `*.cloudfront.net` address, and a role
GitHub Actions uses to publish. It is created once by hand in the AWS console; nothing
deploys it automatically. Its outputs give the site's address, the bucket, the
distribution and the role, whose ARN goes in the repo secret `AWS_DEPLOY_ROLE_ARN`.
If the CloudFront free flat-rate plan is switched on, pass its web ACL's ARN back to
the stack as `WebAclArn`.

- **The page's code updates itself.** A merge to `main` that touches `app/` runs
  `.github/workflows/publish-app.yml`: the tests, then `publish.sh pages`. It does
  nothing until the secret is set.
- **The data is uploaded by hand**, because it comes from the pipeline above, which
  GitHub can't run (it needs Statcast data and about 90 minutes). After the models
  change, run `export_data.R`, sign in (`aws sso login`), then
  `bash projects/3-0-count-decisions/app/publish.sh data`.
- Nothing in publishing deletes a file, and the bucket keeps old versions for 30 days.

**Who's listed.** A batter with no earlier seasons is treated as an average
hitter, which misleads for pitchers and for rookies who barely played. So the
hitter list keeps batters with history, plus rookies who saw at least 400
pitches in 2025 and threw fewer than they saw (`site_batters()` in
`app/build_data.R`). That leaves out about 62 of 673: 6 pitchers and about 56
rookies who barely played. Rookie regulars, such as Nick Kurtz, stay, marked
"no past seasons".

## Definitions

- **The 3-0 pitch** is the one thrown with Statcast's `balls` = 3 and `strikes`
  = 0 (the count before the pitch). **Swung:** swinging strike, foul, foul tip,
  ball in play, and the bunt and pitchout versions. **Took:** ball, called
  strike, hit by pitch, pitchout.
- **Left out of step 1:** intentional walks (from 2023 they're four automatic
  balls, so they pass through 3-0) and 3-0 pitches with no batter decision
  (automatic balls and strikes from pitch-clock violations).
- **In zone:** Statcast's `zone` 1-9, the rulebook zone for that batter, not the
  umpire's call. `in_strike_zone` (any part of the ball touches the zone) is
  from `in_strike_zone()`.
- **Game state** is when the pitch was thrown, so a runner who stole earlier in
  the plate appearance is already on the next base.
- **Run expectancy** (step 3): a count-aware matrix of the average runs to the
  end of the half-inning for each base-out state and count, from complete
  half-innings, one per season (`re_count_matrix()`). `re_pre` is the expected
  runs at 3-0, `re_post` after the pitch, `run_value = re_post - re_pre` plus
  any runs scored if the pitch ended the plate appearance.
- **The decision** (steps 5 and 20): `take = p * value_if_strike + (1 - p) *
  value_if_ball`; `green light = p * S + (1 - p) * [q * C + (1 - q) *
  value_if_ball]`; `difference = green light - take`, positive favoring the
  green light. `p` is the chance the pitch is in the zone, `S` the value of
  swinging at a strike, `q` the chase rate and `C` the value of a chase. In step
  20, `difference = p * gain + (1 - p) * q * cost`, where `gain` is swinging at
  a strike less taking it and `cost` is chasing less taking the ball.
- **Chase scenarios** for `q`: as the batter chases on 3-0 today, as on 2-0, or
  as on 3-1.
- **Steps 21 to 23:** `value_expected` is a ball in play's worth from its
  expected wOBA (exit velocity and launch angle) instead of what happened, a
  less noisy target; a foul or miss is worth the same either way. Pitchers
  batting are flagged: under 150 plate appearances in a season by someone who
  threw 100 or more pitches that season, so two-way players count as hitters.
  `b_was_pitcher` (a pitcher with no full season of plate appearances in the
  three seasons before) is also an input. Step 21 fits the hitter-quality score
  on every season, to describe its spread; step 22 refits it on earlier seasons
  only, for the test seasons 2018-2025, and checks that shuffling the scores
  among batter-seasons collapses the adjustment to about zero. Step 23's pass
  rule is written in its script.

## The dataset

`three_oh_pitches.parquet`: one row per 3-0 pitch, which is also one row per
plate appearance that reached 3-0.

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

`all_pitches/` (step 6): one row per regular-season pitch of 2016-2025, one
Parquet file per season. Read it with
`arrow::open_dataset("projects/3-0-count-decisions/output/all_pitches")`. The
columns are what's known before the pitch (batter, pitcher, handedness, count,
base-out state, inning, score) and what happened (swing or take, location, the
batted ball). Left out (`zone_model_exclusion()`): intentional-walk plate
appearances, automatic balls and strikes, pitchouts, and pitches with no
location.
