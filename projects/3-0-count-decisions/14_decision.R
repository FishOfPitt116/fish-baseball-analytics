# 3-0 count decisions, step 14: automatic take against green light.
#
#   green light = p * S + (1 - p) * [q * C + (1 - q) * value_if_ball]
#   difference  = green light - take   (positive favors the green light)
# with p and the take values from step 12 and S, q, C from step 13.
#
#   1. The league as a whole, with an interval from resampling batters.
#   2. Each base-out state, with the chase rate at which the two break even.
#   3. How the league answer changes with more chasing and weaker swings.
#   4. Step 11's 2025 matchups, bases empty and nobody out.
#
# Run from anywhere in the repo, after steps 12 and 13:
#   Rscript projects/3-0-count-decisions/14_decision.R
# Writes to output/ (git-ignored; rerun to recreate).

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
suppressMessages(library(tidyverse))

out_dir <- rprojroot::find_package_root_file("projects", "3-0-count-decisions", "output")
need <- c("take_values_by_state.csv", "take_values_2025.parquet", "swing_values_by_state.csv", "swing_pitches.parquet")
missing <- need[!file.exists(file.path(out_dir, need))]
if (length(missing) > 0) {
  stop("Missing ", paste(missing, collapse = ", "), " in output/. Run steps 12 and 13 first.", call. = FALSE)
}

set.seed(116)
n_boot <- 2000

take <- read_csv(file.path(out_dir, "take_values_by_state.csv"), show_col_types = FALSE)
swing <- read_csv(file.path(out_dir, "swing_values_by_state.csv"), show_col_types = FALSE)
pitches <- arrow::read_parquet(file.path(out_dir, "swing_pitches.parquet"))

states <- inner_join(take, select(swing, state, pitches, zone_swings, chases, gain, cost, S, q, C), by = "state")
stopifnot(nrow(states) == 24)

# 1. The league ----------------------------------------------------------------------

# Averages over states, weighted by how often each comes up at 3-0.
league <- states |>
  summarise(across(c(p, value_if_strike, value_if_ball), \(x) weighted.mean(x, pitches)))
rates <- function(rows) {
  c(
    gain = mean(rows$gain, na.rm = TRUE), cost = mean(rows$cost, na.rm = TRUE),
    q = sum(rows$swung & !rows$strike) / sum(!rows$strike)
  )
}
observed <- rates(pitches)
decide <- function(gain, cost, q) {
  compare_decisions(
    league$p, league$value_if_strike, league$value_if_ball,
    swing_value = league$value_if_strike + gain, chase_rate = q, chase_value = league$value_if_ball + cost
  )
}
overall <- decide(observed[["gain"]], observed[["cost"]], observed[["q"]])

by_batter <- split(seq_len(nrow(pitches)), pitches$batter)
boot <- replicate(n_boot, {
  rows <- unlist(by_batter[sample.int(length(by_batter), replace = TRUE)], use.names = FALSE)
  r <- rates(pitches[rows, c("gain", "cost", "swung", "strike")])
  decide(r[["gain"]], r[["cost"]], r[["q"]])$difference
})
overall <- overall |> mutate(low = quantile(boot, 0.025), high = quantile(boot, 0.975))
cat("League average (runs from the 3-0 count, difference = green light - take):\n")
print(as.data.frame(mutate(overall, across(everything(), \(x) round(x, 4)))), row.names = FALSE)

# The chase rate at which the two come out even.
break_even_q <- function(p, gain, cost) if_else(gain > 0 & cost < 0, p * gain / ((1 - p) * -cost), 0)
cat("Break-even chase rate:", sprintf("%.1f%%", 100 * break_even_q(league$p, observed[["gain"]], observed[["cost"]])),
    "(observed", sprintf("%.1f%%)", 100 * observed[["q"]]), "\n")

# 2. Each base-out state --------------------------------------------------------------

# Each state's interval: resample batters and redo step 13's averaging, state by
# state, with its lean toward the league (the same 100 pitches).
prior_pitches <- 100
state_index <- factor(pitches$state_pre, levels = states$state)
parts <- cbind(
  zone_swings = pitches$swung & pitches$strike, chases = pitches$swung & !pitches$strike, balls = !pitches$strike,
  gain = replace(pitches$gain, is.na(pitches$gain), 0), cost = replace(pitches$cost, is.na(pitches$cost), 0)
)
state_differences <- function(rows) {
  sums <- rowsum(parts[rows, ], state_index[rows])[states$state, ]
  league_sums <- colSums(sums)
  gain <- (sums[, "gain"] + prior_pitches * league_sums[["gain"]] / league_sums[["zone_swings"]]) /
    (sums[, "zone_swings"] + prior_pitches)
  cost <- (sums[, "cost"] + prior_pitches * league_sums[["cost"]] / league_sums[["chases"]]) /
    (sums[, "chases"] + prior_pitches)
  q <- (sums[, "chases"] + prior_pitches * league_sums[["chases"]] / league_sums[["balls"]]) /
    (sums[, "balls"] + prior_pitches)
  states$p * gain + (1 - states$p) * q * cost
}
state_boot <- replicate(n_boot, {
  state_differences(unlist(by_batter[sample.int(length(by_batter), replace = TRUE)], use.names = FALSE))
})

by_state <- bind_cols(
  select(states, state, pitches, zone_swings, chases, p, q),
  compare_decisions(states$p, states$value_if_strike, states$value_if_ball, states$S, states$q, states$C),
  tibble(
    low = apply(state_boot, 1, quantile, 0.025), high = apply(state_boot, 1, quantile, 0.975),
    break_even_q = break_even_q(states$p, states$gain, states$cost)
  )
)
# The quick version above must agree with step 13's values.
stopifnot(all.equal(unname(state_differences(seq_len(nrow(pitches)))), by_state$difference, tolerance = 1e-6))
write_csv(by_state, file.path(out_dir, "decision_by_state.csv"))
cat("\nBy base-out state:\n")
print(mutate(by_state, across(where(is.double), \(x) round(x, 3))), n = 24, width = Inf)

# 3. More chasing, weaker swings ------------------------------------------------------

sensitivity <- expand_grid(chase_rate = c(0, observed[["q"]], 0.1, 0.2, 0.3), gain_kept = c(1, 0.5, 0)) |>
  mutate(difference = decide(gain_kept * observed[["gain"]], observed[["cost"]], chase_rate)$difference)
write_csv(sensitivity, file.path(out_dir, "decision_sensitivity.csv"))
cat("\nLeague difference by chase rate, keeping all, half or none of the observed gain on strikes:\n")
sensitivity |>
  mutate(chase_rate = sprintf("%.1f%%", 100 * chase_rate), difference = round(difference, 4)) |>
  pivot_wider(names_from = gain_kept, values_from = difference, names_prefix = "gain_x") |>
  print()

# 4. The 2025 matchups ----------------------------------------------------------------

empty <- filter(states, state == "___ 0")
matchups <- arrow::read_parquet(file.path(out_dir, "take_values_2025.parquet")) |>
  select(pitcher, batter, pitcher_name, batter_name, p, value_if_strike, value_if_ball)
matchups <- bind_cols(
  select(matchups, pitcher, batter, pitcher_name, batter_name, p),
  compare_decisions(matchups$p, matchups$value_if_strike, matchups$value_if_ball, empty$S, empty$q, empty$C)
)
arrow::write_parquet(matchups, file.path(out_dir, "decision_2025.parquet"))
cat("\n2025 matchups, bases empty, nobody out: green light ahead in",
    sprintf("%.1f%%", 100 * mean(matchups$difference > 0)), "\n")
cat("Difference (1st, 50th, 99th percentile):",
    sprintf("%+.4f", quantile(matchups$difference, c(0.01, 0.5, 0.99))), "\n")

message("Saved decision_by_state.csv, decision_sensitivity.csv and decision_2025.parquet to ", out_dir)
