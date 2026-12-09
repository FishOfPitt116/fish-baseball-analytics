# 3-0 count decisions

**Question:** should a 3-0 count be an automatic take? How much does it help a
batter to take the 3-0 pitch versus swing at it, and when, if ever, is
swinging better?

**Data:** Statcast pitch-by-pitch, 2016-2025 regular season (location, pitch
type, speed, batted-ball data), with player names from the Chadwick Bureau
register. Retrosheet play-by-play is used only to check the Statcast results
(step 4), and its earlier results are kept below as a baseline.

## Steps

Run everything: `Rscript projects/3-0-count-decisions/run_all.R` (about 10
minutes; most of it is adding game state to every pitch of ten seasons).

| Step | Reads | Writes to `output/` |
|---|---|---|
| `01_build_dataset.R` | Statcast pitches (every pitch, to add game state), player IDs | `three_oh_pitches.parquet` |
| `02_pitch_outcome_charts.R` | `three_oh_pitches.parquet` | `pie_1_took_vs_swung.png`, `pie_2_took_results.png`, `pie_3_swung_results.png` |
| `03_run_expectancy.R` | Statcast pitches (every pitch), `three_oh_pitches.parquet` | `re_count_matrix_by_season.parquet`, `re_count_matrix_2016_2025.parquet`, `three_oh_pitch_values.parquet`, `re_matrix_2016_2025.png`, `re_by_count.png`, `three_oh_value_by_state.png` |
| `04_retrosheet_check.R` | Retrosheet plays (every pitch), `three_oh_pitch_values.parquet`, `re_count_matrix_2016_2025.parquet` | `retrosheet_match.parquet` |
| `05_build_all_pitches.R` | Statcast pitches (every pitch) | `all_pitches/season=<year>.parquet` (one file per season) |
| `06_player_characteristics.R` | `all_pitches/` | `pitcher_characteristics.parquet`, `batter_characteristics.parquet` |

Steps 1 and 3 take about 5 minutes each, step 4 about 2, step 5 about 4, step 6 under 1. Statcast comes from
the private release files (see the repo README); it's never committed.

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

## Next

The plan, agreed in discussion, replaces the "same pitches" comparison with a
model of where pitchers throw:

- **Stage A, shared:** `p = P(pitch is in the zone | batter, pitcher, game
  situation)`, fit on every pitch with the count as an input and read off at
  3-0. Check it on held-out 3-0 pitches against a 3-0-only model, and test each
  factor's importance there.
- **Auto-take:** the value of taking is `p * value_if_strike + (1 - p) *
  value_if_ball` (umpires assumed to call the zone, as automated ball-strike
  calling will).
- **Green light:** swing at strikes, take balls: `p * S + (1 - p) *
  value_if_ball`, where `S` is the value of swinging at a 3-0 strike, from a
  swing model by batter, pitcher and situation.
- **Limits to keep in mind:** pitchers may change where they throw if hitters
  swing more, and a green-light hitter would sometimes chase balls.
