# 3-0 count decisions, step 12: what an automatic take is worth.
#
# A taken 3-0 pitch is a walk or a 3-1 count, so its value is
#   take = p * value_if_strike + (1 - p) * value_if_ball
# with p (the chance the pitch is in the zone) from step 11 and the two values
# in runs gained or lost from the 3-0 count. Umpires are assumed to call the
# zone. The values come from the ten-season run expectancy table: a single
# season has too few plate appearances in the rarer base-out states.
#
#   1. Take values for step 11's 2025 matchups (bases empty, nobody out).
#   2. All 24 base-out states, with p averaged over the 2025 3-0 matchups put
#      in each state.
#   3. A check against the 3-0 pitches batters really took, 2021-2025, each
#      season's p from a model fit only on the seasons before it.
#
# Run from anywhere in the repo, after steps 3, 5, 6 and 11:
#   Rscript projects/3-0-count-decisions/12_auto_take.R
# Writes to output/ (git-ignored; rerun to recreate).

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
suppressMessages(library(tidyverse))

out_dir <- rprojroot::find_package_root_file("projects", "3-0-count-decisions", "output")
need <- c(
  "re_count_matrix_2016_2025.parquet", "three_oh_pitch_values.parquet", "all_pitches",
  "pitcher_characteristics.parquet", "batter_characteristics.parquet",
  "zone_model_final.rds", "zone_chances_2025.parquet"
)
missing <- need[!file.exists(file.path(out_dir, need))]
if (length(missing) > 0) {
  stop("Missing ", paste(missing, collapse = ", "), " in output/. Run steps 03, 05, 06 and 11 first.", call. = FALSE)
}

set.seed(116)
# As in step 11: run glmnet's whole penalty path.
invisible(glmnet::glmnet.control(fdev = 0, devmax = 1))
first_season <- 2017
check_seasons <- 2021:2025
table_season <- 2025

matrix <- arrow::read_parquet(file.path(out_dir, "re_count_matrix_2016_2025.parquet"))
take_value <- function(p, value_if_strike, value_if_ball) p * value_if_strike + (1 - p) * value_if_ball

states <- tibble(state_pre = base_out_states) |>
  mutate(bases_pre = substr(state_pre, 1, 3), outs_pre = as.integer(substr(state_pre, 5, 5)), count_pre = "3-0") |>
  add_take_values(matrix)

# 1. The 2025 matchups ---------------------------------------------------------------

empty <- filter(states, state_pre == "___ 0")
matchups <- arrow::read_parquet(file.path(out_dir, "zone_chances_2025.parquet")) |>
  mutate(
    value_if_strike = empty$value_if_strike, value_if_ball = empty$value_if_ball,
    take = take_value(p, value_if_strike, value_if_ball)
  )
arrow::write_parquet(matchups, file.path(out_dir, "take_values_2025.parquet"))
cat("Bases empty, nobody out: a called strike is", round(empty$value_if_strike, 3), "runs, a walk",
    round(empty$value_if_ball, 3), "\n")
cat("Take value over the 2025 matchups (1st, 10th, 50th, 90th, 99th percentile):",
    sprintf("%+.4f", quantile(matchups$take, c(0.01, 0.1, 0.5, 0.9, 0.99))), "\n")

# 2. Every base-out state -------------------------------------------------------------

cols <- c(
  "season", "game_pk", "at_bat_number", "pitch_number", "pitcher", "batter", "count_pre", "bases_pre", "outs_pre",
  "score_margin", "inning", "n_thruorder_pitcher", "pitcher_home", "stand", "p_throws", "in_strike_zone"
)
pitches <- arrow::open_dataset(file.path(out_dir, "all_pitches")) |>
  filter(season >= first_season, count_pre == "3-0") |>
  select(all_of(cols)) |>
  collect() |>
  arrange(game_pk, at_bat_number, pitch_number)

model <- readRDS(file.path(out_dir, "zone_model_final.rds"))
real <- pitches |>
  filter(season == table_season) |>
  select(pitcher, batter, season, score_margin, inning, n_thruorder_pitcher, pitcher_home, stand, p_throws)
states$p <- map_dbl(seq_len(nrow(states)), function(i) {
  mean(zone_chance(model, mutate(real, bases_pre = states$bases_pre[i], outs_pre = states$outs_pre[i]))$p)
})
by_state <- states |>
  mutate(
    take = take_value(p, value_if_strike, value_if_ball),
    # Taking gains runs below this chance of a strike and loses them above it.
    # None where a called strike doesn't cost runs (only the rarest state).
    break_even_p = if_else(value_if_strike < 0, value_if_ball / (value_if_ball - value_if_strike), NA)
  ) |>
  select(state = state_pre, value_if_strike, value_if_ball, p, take, break_even_p)
write_csv(by_state, file.path(out_dir, "take_values_by_state.csv"))
cat("\nBy base-out state (runs from the 3-0 count):\n")
print(mutate(by_state, across(where(is.numeric), \(x) round(x, 3))), n = 24)

# 3. Against the pitches batters really took -------------------------------------------

pitcher_chars <- arrow::read_parquet(file.path(out_dir, "pitcher_characteristics.parquet"))
batter_chars <- arrow::read_parquet(file.path(out_dir, "batter_characteristics.parquet"))
d <- zone_model_data(pitches, pitcher_chars, batter_chars) |> filter(!is.na(in_strike_zone))
predictions <- rolling_zone_test(d, check_seasons, n_boot = 1)$predictions

taken <- arrow::read_parquet(file.path(out_dir, "three_oh_pitch_values.parquet")) |>
  filter(swung_3_0 == 0, inning_complete) |>
  inner_join(
    select(predictions, game_pk, at_bat_number, pitch_number, p, in_strike_zone),
    by = c("game_pk", "at_bat_number", "pitch_number")
  ) |>
  add_pitch_run_values(matrix) |>
  rename(actual = run_value) |>
  add_take_values(matrix) |>
  mutate(predicted = take_value(p, value_if_strike, value_if_ball))

compare <- function(rows, ...) {
  rows |>
    summarise(
      pitches = n(),
      model_p = mean(p),
      in_zone = mean(in_strike_zone),
      called_strike = mean(pitch_result[pitch_result != "Hit by pitch"] == "Called strike"),
      predicted = mean(predicted),
      actual = mean(actual),
      .by = c(...)
    )
}
check <- bind_rows(
  taken |> compare(season) |> arrange(season) |> mutate(season = as.character(season)),
  taken |> compare() |> mutate(season = "all")
)
write_csv(check, file.path(out_dir, "take_check.csv"))
cat("\nAgainst taken 3-0 pitches (complete innings):\n")
print(mutate(check, across(where(is.double), \(x) round(x, 4))), width = Inf)

cat("\nBy base-out state, where at least 500 pitches were taken:\n")
taken |>
  compare(state_pre) |>
  filter(pitches >= 500) |>
  arrange(state_pre) |>
  mutate(across(where(is.double), \(x) round(x, 3))) |>
  print(n = 24, width = Inf)

message("Saved take_values_2025.parquet, take_values_by_state.csv and take_check.csv to ", out_dir)
