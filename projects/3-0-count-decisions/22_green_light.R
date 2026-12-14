# 3-0 count decisions, step 22: automatic take against green light, by batter.
#
#   difference = p * gain + (1 - p) * q * cost    (positive favors the green light)
#   p     chance the pitch is in the zone (step 11's model)
#   gain  swinging at a strike, less taking it
#   q     the batter's chase rate with a green light (steps 20 and 21)
#   cost  chasing a ball, less taking it
# S (and so gain) is step 19's choice: the league's 3-0 result rates, priced in
# each base-out state. C (and so cost) is priced the same way from 3-0 chases.
#
# q has three scenarios: as the batter chases on 3-0 today (step 20's ratio at
# the 3-0 level), as on 2-0, and as on 3-1 (step 21).
#
# Ranges resample batters' 3-0 swings, so they cover gain and cost, not q or p.
#
# Run from anywhere in the repo, after steps 11 to 13, 15, 20 and 21:
#   Rscript projects/3-0-count-decisions/22_green_light.R
# Writes to output/ (git-ignored; rerun to recreate).

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
suppressMessages(library(tidyverse))

out_dir <- rprojroot::find_package_root_file("projects", "3-0-count-decisions", "output")
need <- c(
  "swing_data.parquet", "swing_result_values.csv", "three_oh_pitch_values.parquet", "take_values_by_state.csv",
  "swing_values_by_state.csv", "batter_chase_rates.parquet", "batter_chase_estimates.parquet",
  "zone_model_final.rds", "zone_chances_2025.parquet", "all_pitches"
)
missing <- need[!file.exists(file.path(out_dir, need))]
if (length(missing) > 0) {
  stop("Missing ", paste(missing, collapse = ", "), " in output/. Run steps 05 to 21 first.", call. = FALSE)
}

set.seed(116)
n_boot <- 2000
table_season <- 2025
scenarios <- c("as_3_0", "as_2_0", "as_3_1")

read <- function(name) arrow::read_parquet(file.path(out_dir, name))
csv <- function(name) read_csv(file.path(out_dir, name), show_col_types = FALSE)
prices <- csv("swing_result_values.csv")
take <- csv("take_values_by_state.csv")
observed <- csv("swing_values_by_state.csv")  # step 13: the other way to value swings

# 1. What swinging gains and chasing costs, by state ---------------------------------

strikes <- read("swing_data.parquet") |>
  filter(count_pre == "3-0") |>
  select(batter, result)
chases <- read("three_oh_pitch_values.parquet") |>
  filter(swung_3_0 == 1, !in_strike_zone(plate_x, plate_z, sz_bot, sz_top)) |>
  mutate(result = swing_result(description, pa_event)) |>
  filter(!is.na(result)) |>
  select(batter, result)

swing_terms <- function(strike_results, chase_results) {
  s <- price_results_by_state(strike_results, prices)
  c_ <- price_results_by_state(chase_results, prices)
  at <- match(take$state, s$state)
  list(gain = s$value[at] - take$value_if_strike, cost = c_$value[match(take$state, c_$state)] - take$value_if_ball)
}
terms <- swing_terms(strikes$result, chases$result)

# Resample batters, strikes and chases together.
players <- unique(c(strikes$batter, chases$batter))
strike_rows <- split(seq_len(nrow(strikes)), factor(strikes$batter, levels = players))
chase_rows <- split(seq_len(nrow(chases)), factor(chases$batter, levels = players))
boot <- replicate(n_boot, {
  drawn <- sample.int(length(players), replace = TRUE)
  swing_terms(
    strikes$result[unlist(strike_rows[drawn], use.names = FALSE)],
    chases$result[unlist(chase_rows[drawn], use.names = FALSE)]
  )
}, simplify = FALSE)
gain_boot <- vapply(boot, `[[`, numeric(24), "gain")
cost_boot <- vapply(boot, `[[`, numeric(24), "cost")

states <- tibble(
  state = take$state, value_if_strike = take$value_if_strike, value_if_ball = take$value_if_ball,
  gain = terms$gain, gain_low = apply(gain_boot, 1, quantile, 0.025), gain_high = apply(gain_boot, 1, quantile, 0.975),
  cost = terms$cost, frequency = observed$pitches[match(take$state, observed$state)]
)
write_csv(states, file.path(out_dir, "green_light_states.csv"))
cat("3-0 swings at strikes:", nrow(strikes), " chases:", nrow(chases), "\n")
cat("\nBy base-out state: what a swing at a strike gains over taking it, and what a chase costs:\n")
print(mutate(states, across(where(is.double), \(x) round(x, 3))), n = 24, width = Inf)

# 2. p for every batter in every state ------------------------------------------------

model <- readRDS(file.path(out_dir, "zone_model_final.rds"))
all_pitches <- arrow::open_dataset(file.path(out_dir, "all_pitches"))
situations <- all_pitches |>
  filter(season == table_season, count_pre == "3-0") |>
  select(game_pk, at_bat_number, pitch_number, pitcher, p_throws, score_margin, inning, n_thruorder_pitcher, pitcher_home) |>
  collect() |>
  arrange(game_pk, at_bat_number, pitch_number) |>
  slice_sample(n = 200) |>
  select(pitcher, p_throws, score_margin, inning, n_thruorder_pitcher, pitcher_home)

chase <- read("batter_chase_estimates.parquet")
ratios <- read("batter_chase_rates.parquet") |> filter(season == table_season)
league_3_0 <- with(ratios, median(q_observed_3_0 / ratio))  # the 3-0 level behind the ratios
batters <- chase |>
  transmute(
    batter, batter_name, has_history,
    as_3_0 = pmin(coalesce(ratios$ratio[match(batter, ratios$batter)], 1) * league_3_0, 1),
    as_2_0 = chase_2_0, as_3_1 = chase_3_1
  )

p_by_state <- map(seq_len(nrow(states)), function(i) {
  message("State ", i, " of 24...")
  map(split(batters$batter, ceiling(seq_len(nrow(batters)) / 100)), function(ids) {
    rows <- cross_join(tibble(batter = as.character(ids)), mutate(situations, pitcher = as.character(pitcher))) |>
      mutate(season = table_season, bases_pre = substr(states$state[i], 1, 3), outs_pre = as.integer(substr(states$state[i], 5, 5)))
    zone_chance(model, rows, level = NULL) |>
      summarise(p = mean(p), .by = batter)
  }) |>
    list_rbind() |>
    mutate(state = states$state[i])
}) |> list_rbind()

# 3. Every batter in every state ------------------------------------------------------

decisions <- p_by_state |>
  mutate(batter = as.integer(batter)) |>
  left_join(batters, by = "batter") |>
  pivot_longer(all_of(scenarios), names_to = "scenario", values_to = "q") |>
  left_join(select(states, state, value_if_strike, value_if_ball, gain, cost, frequency), by = "state")
decisions <- bind_cols(
  decisions,
  compare_decisions(
    decisions$p, decisions$value_if_strike, decisions$value_if_ball,
    swing_value = decisions$value_if_strike + decisions$gain, chase_rate = decisions$q,
    chase_value = decisions$value_if_ball + decisions$cost
  )
) |>
  mutate(break_even_q = break_even_chase(p, gain, cost))

# Ranges: the difference under each resampled gain and cost.
at <- match(decisions$state, states$state)
limits <- map(split(seq_len(nrow(decisions)), ceiling(seq_len(nrow(decisions)) / 5000)), function(rows) {
  d <- decisions$p[rows] * gain_boot[at[rows], ] + (1 - decisions$p[rows]) * decisions$q[rows] * cost_boot[at[rows], ]
  apply(d, 1, quantile, c(0.025, 0.975), names = FALSE) |> t()
}) |> do.call(what = rbind)
decisions <- mutate(decisions, low = limits[, 1], high = limits[, 2]) |>
  select(batter, batter_name, has_history, state, scenario, p, q, break_even_q, take, green_light, difference, low, high)
arrow::write_parquet(decisions, file.path(out_dir, "decision_by_batter_state.parquet"))

cat("\nShare of batters for whom the green light is ahead, by state and chase scenario:\n")
by_state <- decisions |>
  summarise(
    share = mean(difference > 0), clear = mean(low > 0), difference = mean(difference),
    .by = c(state, scenario)
  )
write_csv(by_state, file.path(out_dir, "decision_summary_by_state.csv"))
by_state |>
  select(state, scenario, share) |>
  pivot_wider(names_from = scenario, values_from = share) |>
  left_join(
    summarise(filter(decisions, scenario == "as_2_0"), break_even_q = median(break_even_q), .by = state),
    by = "state"
  ) |>
  mutate(across(where(is.double), \(x) round(x, 2))) |>
  print(n = 24)

# 4. One number per batter: states weighted by how often each comes up -----------------

# "Always" swings in every state; "picked" only where it comes out ahead.
per_batter <- decisions |>
  mutate(weight = states$frequency[match(state, states$state)]) |>
  summarise(
    q = first(q), break_even_q = weighted.mean(break_even_q, weight),
    always = weighted.mean(difference, weight), picked = weighted.mean(pmax(difference, 0), weight),
    states_ahead = sum(difference > 0),
    .by = c(batter, batter_name, has_history, scenario)
  )
write_csv(per_batter, file.path(out_dir, "decision_by_batter.csv"))
cat("\nPer 3-0 pitch, over all states:\n")
per_batter |>
  summarise(
    median_q = median(q), green_in_every_state = mean(always > 0), median_always = median(always),
    median_picked = median(picked), median_states_ahead = median(states_ahead), .by = scenario
  ) |>
  mutate(across(where(is.double), \(x) round(x, 4))) |>
  print(width = Inf)

cat("\nTen batters with most and least to gain by picking states, chasing as on 2-0:\n")
ranked <- per_batter |> filter(scenario == "as_2_0", has_history) |> arrange(desc(picked)) |> select(batter_name, q, always, picked, states_ahead)
print(as.data.frame(mutate(bind_rows(head(ranked, 10), tail(ranked, 10)), across(where(is.double), \(x) round(x, 4)))), row.names = FALSE)

# 5. How much the answer depends on what's assumed ------------------------------------

typical <- decisions |> filter(scenario == "as_2_0") |> summarise(p = mean(p), .by = state)
league_answer <- function(q, gain_shift = 0, cost_factor = 1, gain = states$gain, cost = states$cost) {
  p <- typical$p[match(states$state, typical$state)]
  d <- p * (gain - gain_shift) + (1 - p) * q * cost * cost_factor
  c(always = weighted.mean(d, states$frequency), picked = weighted.mean(pmax(d, 0), states$frequency), states_ahead = sum(d > 0))
}
levels <- c(0, round(league_3_0, 3), 0.10, 0.15, 0.20, 0.27)
checks <- bind_rows(
  map(levels, \(q) tibble(check = "chase rate", setting = q, !!!as.list(league_answer(q)))),
  map(c(0, 0.01, 0.02), \(x) tibble(check = "swings this much worse (at q = 0.10)", setting = x, !!!as.list(league_answer(0.10, gain_shift = x)))),
  map(c(0.75, 1, 1.25), \(x) tibble(check = "chase cost times (at q = 0.20)", setting = x, !!!as.list(league_answer(0.20, cost_factor = x)))),
  tibble(check = "step 13 state averages (at q = 0.10)", setting = NA, !!!as.list(league_answer(
    0.10, gain = observed$gain[match(states$state, observed$state)], cost = observed$cost[match(states$state, observed$state)]
  )))
)
write_csv(checks, file.path(out_dir, "decision_checks.csv"))
cat("\nLeague answer under other assumptions (runs per 3-0 pitch against always taking):\n")
print(as.data.frame(mutate(checks, across(c(always, picked), \(x) round(x, 4)))), row.names = FALSE)

# 6. Step 11's 2025 matchups, bases empty and nobody out ------------------------------

empty <- filter(states, state == "___ 0")
matchups <- read("zone_chances_2025.parquet") |>
  select(pitcher, batter, pitcher_name, batter_name, p) |>
  mutate(q = batters$as_2_0[match(as.integer(batter), batters$batter)]) |>
  filter(!is.na(q)) |>
  mutate(difference = p * empty$gain + (1 - p) * q * empty$cost)
arrow::write_parquet(matchups, file.path(out_dir, "decision_matchups_2025.parquet"))
cat("\n2025 matchups, bases empty, nobody out, chasing as on 2-0: green light ahead in",
    sprintf("%.1f%%", 100 * mean(matchups$difference > 0)), "of", nrow(matchups), "\n")
message("Saved green_light_states.csv, decision_*.csv and .parquet to ", out_dir)
