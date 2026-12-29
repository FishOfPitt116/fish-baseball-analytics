# Outs above expected (OAE)

**Question:** can a fielding rating built only from what minor-league play-by-play
records match Baseball Savant's Outs Above Average (OAA)? Those inputs are where the
ball went, its type, a rough soft/medium/hard label, the park, the season, outs and
runners.

This project tests that on MLB 2016–2025, where the real OAA exists. If the rating
passes, it gets applied to minor-league data to study which minor-league defenders
succeed in the majors. If it fails, no minor-league data gets downloaded.

## Status: stopped

**The coarse rating failed the pass rule** (step 5): it matched OAA well enough only in center field. In the infield even the rich model fell short, so the weak link is how blame for a ball is assigned, not the minor-league inputs. The project stops here; no minor-league data was downloaded.

If it's picked up again, the next step would be one rework of the infield credit method, for example splitting credit for outs by zone as well as hits. Develop it on 2016–2021, and judge it once, under the same rule, on 2022–2025. A narrower alternative is an outfield-only rating: center passes, and left and right are within 0.05.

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
- **Who is responsible** (`R/fielder_zones.R`):
  - **Zones** (`zone_id()`): 5-degree spray bins from −45 to +45. Grounders are zoned by spray only, since where a grounder was picked up says little about who should have had it. Other balls also go in 30-foot distance rings, to 450 feet.
  - **An out** belongs to the fielder who first touched the ball (`hit_location`), share 1.
  - **An error, or a fielder's choice with no out,** belongs to the fielder who touched it, share 1.
  - **A hit** is split across positions by the share of outs each position makes in its zone (`zone_shares()`), by season, batter hand and ball type. A zone with fewer than 30 outs borrows from all seasons, then both hands, then its whole spray bin.
  - A player's **opportunities** at a position are the sum of his shares.
- **Chance of an out** (step 3), three models. Every ball's chance comes from a model fit without its game (5 folds split by game):
  - **baseline:** the out rate for its ball type and season;
  - **coarse** (the one that must pass): xgboost on the coarse inputs. **Grounders get direction but no distance,** because where a grounder was picked up gives the result away: a single through the hole is picked up by an outfielder far out;
  - **rich:** coarse plus exit velocity, launch angle, Statcast's projected distance and fielder alignment.
- **Outs above expected** (step 4): each opportunity earns `share × (out − chance of an out)`, summed per player, season and position (1B to RF). A fielder gains for outs the model thought unlikely and loses for hits in his zone it thought likely to be outs.
- **Yardstick:** `oaa_leaderboard()`, per player, season and position, centered within
  position and season before comparing. OAA is measured against league-wide expected
  outs, so center fielders as a group sit far above zero and left fielders below.

## Pass rule (written before any comparison with OAA was run; don't change it)

> The coarse OAE passes if, for players with ≥150 Savant opportunities at a position,
> its opportunity-weighted correlation with centered OAA, pooled over 2016–2025, is
> **at least 0.70 at each of 2B, 3B, SS, LF, CF and RF**, and it beats the naive
> baseline (outs per opportunity minus the position average) at every one of them.
> First base is reported but not part of the rule.

**Details the rule left open,** fixed in `05_oaa_check.R` before its results were seen:
- **centering:** a rating minus opportunities × its position's average per opportunity, within position and season;
- **naive baseline:** outs minus opportunities × the position-season out rate;
- **weights:** Savant's opportunities;
- **intervals:** 90%, from 500 bootstrap draws of players.

## Steps

| Step | Reads | Writes |
|---|---|---|
| `01_balls_in_play.R` | `statcast_pitches()` 2016–2025 | `output/balls_in_play.parquet` |
| `02_fielder_zones.R` | step 1, `oaa_leaderboard()` (for a check) | `output/zone_shares.parquet`, `output/opportunities.parquet` (one row per ball and responsible position, with `share` and `fielder_id`) |
| `03_out_model.R` | step 1 | `output/out_probability.parquet` (`p_baseline`, `p_coarse`, `p_rich` per ball, out of fold), `output/out_model_metrics.csv` |
| `04_fielder_ratings.R` | steps 2 and 3, `player_ids()`, `oaa_leaderboard()` (for a check) | `output/oae_ratings.parquet`: per player, season and position, `opportunities`, `outs`, expected outs and `oae_baseline`, `oae_coarse`, `oae_rich` |
| `05_oaa_check.R` | steps 1–4, `oaa_leaderboard()` | `output/oaa_check.csv` (every correlation), `output/oaa_check_players.parquet` (ratings joined to OAA) |
| `06_oaa_check_charts.R` | step 5 | `output/oae_vs_oaa_scatter.png`, `output/correlation_by_position.png` |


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

**Step 2:**
- **How balls were assigned:** 69% are outs credited to one fielder, 1.4% are errors or no-out fielder's choices credited to the fielder who touched the ball, and 29% are hits split by zone.
- **Where the zone shares came from:** two-thirds of split hits use their own season's shares; the rest borrow from all seasons (24%), both hands (5%) or the whole spray bin (4%).
- **Zones are concentrated.** The zone's top position makes 96% of line-drive outs, 93% of fly-ball outs, 80% of grounder outs and 81% of popup outs. Popups are shared among infielders and the catcher, but they're near-certain outs and barely move a rating.
- **Grounder hits that an infielder touched without getting an out:** the zones make him the top position 71% of the time, and charge him 63% of the hit on average.
- **Our opportunities against Savant's:**
  - **infield:** 94–99% of Savant's at 2B, 3B and SS, and 83–91% at 1B;
  - **outfield:** 1.3–1.5 times Savant's. Savant appears to leave out outfield balls with no real chance either way; we count every ball. A ball that's a sure out or a sure hit adds almost nothing to a rating (outs minus expected outs is near zero), so this should matter little. Step 5 will show whether it does.

**Step 3:** both models are well calibrated. Each tenth of predicted out chance matches the actual out rate within 0.4 points, and the calibration slopes are 0.98–1.03.

| Model | Log loss | Brier | AUC |
|---|---|---|---|
| Baseline (ball type and season) | 0.519 | 0.173 | 0.747 |
| Coarse | 0.387 | 0.124 | 0.879 |
| Rich | 0.274 | 0.085 | 0.937 |

AUC by ball type, coarse / rich: ground balls 0.756 / 0.835, line drives 0.886 / 0.978, fly balls 0.881 / 0.955, popups 0.885 / 0.921.

- **The rich model is much sharper on balls in the air.** Launch angle and Statcast's distance tell it how long the ball hung up, which the coarse model can't know. On line drives its log loss is less than half the coarse model's (0.18 against 0.40). If the coarse rating falls short in step 5, expect it in the outfield.
- **No input gives the result away.** On grounders, the coarse model gives singles a 59% chance of an out on average and outs 78%. On line drives, singles 23% and caught liners 65%. The results differ, but the model isn't reading the answer from the coordinates.
- **Most useful coarse inputs:** distance (30% of gain), line drive or not (30%), spray angle (18%), soft contact (6%). Park, outs and runners add little.

**Step 4:** 12,222 player-season-position ratings, 2,240 with 150+ opportunities, every player named.

- **Positions don't sum to zero, as with OAA, but the pattern differs:**
  - **Second base and shortstop sum to about +100 to +240 a season, and third and first base below zero.** Two parts of the method lean this way. An out goes wholly to the fielder who made it, so middle infielders who range into neighbors' zones collect full credit. And part of each hit up the middle is charged to the pitcher, who isn't rated.
  - **Step 5 centers each position and season before comparing,** so this doesn't affect the check. It does mean OAE can't compare players across positions yet.
- **The coarse rating spreads players about as widely as OAA in the infield** (standard deviation 8–9 outs at 2B, 3B and SS), but wider than the rich rating in the outfield (6–8 against 4.5–5.5).
- **2024 leaders look plausible, with some clear misses.** At shortstop, Tovar (+17 coarse, +15 Savant) and De La Cruz (+11, +14) agree, but Henderson is +16.5 against Savant's 0. In center, Doyle (+15, +14) and Jacob Young (+13, +20) agree, while Taveras is −17 coarse against Savant's +4. **The outfield misses are the bigger worry:** Judge is −16 coarse but −6 rich and −6 Savant, so the coarse model's lack of hang time inflates outfield ratings.

**Step 5: the coarse rating fails the pass rule.** It passes at 1 of the 6 judged positions, center field.

Weighted correlation with centered OAA, 2016–2025, players with 150+ opportunities (90% interval):

| Position | Players | Coarse | Rich | Naive |
|---|---|---|---|---|
| 1B (not judged) | 257 | 0.55 (0.45–0.62) | 0.63 | 0.52 |
| 2B | 341 | 0.49 (0.38–0.58) | 0.52 | 0.49 |
| 3B | 341 | 0.67 (0.58–0.73) | 0.69 | 0.66 |
| SS | 362 | 0.54 (0.46–0.60) | 0.54 | 0.43 |
| LF | 176 | 0.65 (0.58–0.72) | 0.71 | 0.54 |
| CF | 291 | **0.71** (0.65–0.77) | 0.81 | 0.49 |
| RF | 215 | 0.67 (0.55–0.74) | 0.76 | 0.59 |

- **The infield is the problem, and it isn't the inputs.** Even the rich model, with exit velocity, launch angle and alignment, reaches only 0.52–0.69 in the infield and barely beats the coarse one. The weak link is something both share: how responsibility is assigned (zones, and outs credited wholly to the fielder who made them). OAA knows where each fielder stood and how far he had to go; neither of our models does. At second base the coarse rating does no better than counting outs.
- **Shifts aren't the cause.** Leaving shifted plays out of 2016–2022 infield ratings changes the correlations by 0.02 at most.
- **The outfield is close, and the inputs are what's missing there.** Coarse 0.65–0.71 against rich 0.71–0.81: the lack of hang time costs about 0.06–0.10. Center field passes; left and right fall 0.03–0.05 short.
- **Year-to-year reference:** OAA agrees with itself from one season to the next at 0.46–0.59 (1B 0.32); the coarse rating at only 0.27–0.36. So it's also noisier. Same-season agreement with OAA can run higher than OAA's own year-to-year figure, because both ratings judge the same plays, so this isn't a ceiling.
- **By era:** coarse correlations are similar in 2016–2022 and 2023–2025, except shortstop, which drops from 0.56 to 0.47.

**Step 6:** two charts.
- `correlation_by_position.png`: the correlation with OAA by position for the coarse, rich and counting-outs ratings, against the 0.70 pass line.
- `oae_vs_oaa_scatter.png`: coarse OAE against OAA, one panel per position.
