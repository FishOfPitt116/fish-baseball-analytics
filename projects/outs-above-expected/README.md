# Outs above expected (OAE)

**Question:** can a fielding rating built only from what minor-league play-by-play
records match Baseball Savant's Outs Above Average (OAA)? Those inputs are where the
ball went, its type, a rough soft/medium/hard label, the park, the season, outs and
runners.

This project tests that on MLB 2016–2025, where the real OAA exists. If the rating
passes, it gets applied to minor-league data to study which minor-league defenders
succeed in the majors. If it fails, no minor-league data gets downloaded.

## Data and definitions

- **Balls in play:** Statcast pitches with `type == "X"`, 2016–2025, from
  `statcast_pitches()`. Left out:
  - home runs (not fieldable);
  - bunts (`sac_bunt`, or "bunt" in the play description, since Statcast's `bb_type` has no bunt category);
  - balls with no hit coordinates. That's about 4.5% in 2016–2018, spread evenly over events, ball types and parks, and almost none from 2019.
- **Out:** `field_out`, `force_out`, `grounded_into_double_play`, `double_play`,
  `triple_play`, `sac_fly`, `sac_fly_double_play`, `fielders_choice_out`. Everything
  else is not an out, including errors (a missed out, as in OAA) and fielder's choices
  with no out recorded. The lists are `fielded_events` in `R/batted_ball.R`.
- **Coarse inputs** (the minors have these):
  - spray angle and distance from the hit coordinates (`spray_angle()`, `coord_distance()`);
  - `bb_type`;
  - a hardness label from exit speed (`hardness_label()`: under 85 mph soft, 95+ hard);
  - park, season, batter hand, outs and runners on.
- **Rich inputs** (Statcast only): exit velocity, launch angle, `hit_distance_sc`, and infield and outfield alignment.
- **Yardstick:** `oaa_leaderboard()`, per player, season and position, centered within
  position and season before comparing. OAA is measured against league-wide expected
  outs, so center fielders as a group sit far above zero and left fielders below.

## Pass rule (written before any comparison with OAA was run; don't change it)

> The coarse OAE passes if, for players with ≥150 Savant opportunities at a position,
> its opportunity-weighted correlation with centered OAA, pooled over 2016–2025, is
> **at least 0.70 at each of 2B, 3B, SS, LF, CF and RF**, and it beats the naive
> baseline (outs per opportunity minus the position average) at every one of them.
> First base is reported but not part of the rule.

## Steps

| Step | Reads | Writes |
|---|---|---|
| `01_balls_in_play.R` | `statcast_pitches()` 2016–2025 | `output/balls_in_play.parquet` |

Planned next:
- `02_fielder_zones.R`: who is responsible for each ball (zone shares).
- `03_out_model.R`: chance of an out, coarse, rich and baseline.
- `04_fielder_ratings.R`: OAE per player, season and position.
- `05_oaa_check.R`: the comparison and verdict.
- `06_oaa_check_charts.R`: the charts.

## Findings so far

**Step 1:** 1,086,327 balls in play kept, about 117,000 a full season (41,262 in 2020).

| Season | Line drive out rate | Ground ball | Fly ball | Popup |
|---|---|---|---|---|
| 2016 | 0.366 | 0.728 | 0.904 | 0.975 |
| 2019 | 0.382 | 0.732 | 0.871 | 0.975 |
| 2022 | 0.381 | 0.737 | 0.870 | 0.980 |
| 2025 | 0.383 | 0.730 | 0.882 | 0.985 |

- **The coordinate distance matches Statcast's on caught fly balls:** median +2 feet,
  middle half from −1 to +12, correlation 0.92.
- **Every out names the fielder who first touched the ball.** The 0.4% of balls with
  none are almost all doubles, likely ground-rule doubles.
- **The hard-hit share rises over time,** from 32% in 2016 to 39% in 2025, so the
  out model takes season as an input.
