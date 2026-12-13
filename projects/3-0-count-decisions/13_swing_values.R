# 3-0 count decisions, step 13: league-average values of a 3-0 swing.
#
# From real 3-0 pitches only:
#   S  a swing at a pitch in the zone
#   q  how often a batter swings at a pitch outside it
#   C  what that chase is worth
# Each swing is measured against what taking the same pitch would have been
# worth in its base-out state ("gain" for a strike, "cost" for a ball), so
# states can be averaged together. A state with few swings leans toward the
# league average, (n * state + 100 * league) / (n + 100).
#
# These are swings batters chose to make, mostly without a green light, so S
# likely flatters and q is low. Step 14 varies both.
#
# Run from anywhere in the repo, after steps 3 and 12:
#   Rscript projects/3-0-count-decisions/13_swing_values.R
# Writes to output/ (git-ignored; rerun to recreate).

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
suppressMessages(library(tidyverse))

out_dir <- rprojroot::find_package_root_file("projects", "3-0-count-decisions", "output")
need <- c("re_count_matrix_2016_2025.parquet", "three_oh_pitch_values.parquet", "take_values_by_state.csv")
missing <- need[!file.exists(file.path(out_dir, need))]
if (length(missing) > 0) {
  stop("Missing ", paste(missing, collapse = ", "), " in output/. Run steps 03 and 12 first.", call. = FALSE)
}

prior_pitches <- 100
matrix <- arrow::read_parquet(file.path(out_dir, "re_count_matrix_2016_2025.parquet"))

# Values are recomputed with the ten-season table, as in step 12.
pitches <- arrow::read_parquet(file.path(out_dir, "three_oh_pitch_values.parquet")) |>
  filter(inning_complete) |>
  mutate(strike = in_strike_zone(plate_x, plate_z, sz_bot, sz_top), swung = swung_3_0 == 1) |>
  filter(!is.na(strike)) |>
  add_pitch_run_values(matrix) |>
  add_take_values(matrix) |>
  mutate(
    gain = if_else(swung & strike, run_value - value_if_strike, NA),
    cost = if_else(swung & !strike, run_value - value_if_ball, NA)
  ) |>
  select(game_pk, at_bat_number, batter, state_pre, strike, swung, run_value, pitch_result, gain, cost)
arrow::write_parquet(pitches, file.path(out_dir, "swing_pitches.parquet"))

totals <- function(rows, ...) {
  rows |>
    summarise(
      pitches = n(),
      zone_swings = sum(swung & strike),
      balls = sum(!strike),
      chases = sum(swung & !strike),
      gain_sum = sum(gain, na.rm = TRUE),
      cost_sum = sum(cost, na.rm = TRUE),
      .by = c(...)
    )
}
league <- totals(pitches) |>
  mutate(gain = gain_sum / zone_swings, cost = cost_sum / chases, q = chases / balls)

by_state <- tibble(state_pre = base_out_states) |>
  left_join(totals(pitches, state_pre), by = "state_pre") |>
  mutate(
    gain = (gain_sum + prior_pitches * league$gain) / (zone_swings + prior_pitches),
    cost = (cost_sum + prior_pitches * league$cost) / (chases + prior_pitches),
    q = (chases + prior_pitches * league$q) / (balls + prior_pitches)
  ) |>
  rename(state = state_pre)

take <- read_csv(file.path(out_dir, "take_values_by_state.csv"), show_col_types = FALSE)
values <- by_state |>
  left_join(select(take, state, value_if_strike, value_if_ball), by = "state") |>
  mutate(S = value_if_strike + gain, C = value_if_ball + cost) |>
  select(state, pitches, zone_swings, balls, chases, gain, cost, S, q, C)
write_csv(values, file.path(out_dir, "swing_values_by_state.csv"))

cat("3-0 pitches used:", league$pitches, "\n")
cat("Swings at pitches in the zone:", league$zone_swings, "- each worth", sprintf("%+.3f", league$gain),
    "runs more than taking it\n")
cat("Chases:", league$chases, "of", league$balls, "balls (q =", sprintf("%.1f%%", 100 * league$q), ") - each worth",
    sprintf("%+.3f", league$cost), "runs against taking it\n")
cat("\nWhat the swings produced:\n")
pitches |>
  filter(swung) |>
  summarise(pitches = n(), runs = round(mean(run_value), 3), .by = c(strike, pitch_result)) |>
  arrange(desc(strike), desc(pitches)) |>
  print()
cat("\nBy base-out state:\n")
print(mutate(values, across(c(gain, cost, S, q, C), \(x) round(x, 3))), n = 24, width = Inf)
message("Saved swing_pitches.parquet and swing_values_by_state.csv to ", out_dir)
