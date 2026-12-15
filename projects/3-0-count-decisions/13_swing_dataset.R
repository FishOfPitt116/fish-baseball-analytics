# 3-0 count decisions, step 13: swings to learn S from, and what results are worth.
#
# S is the value of swinging at a pitch in the zone. 3-0 swings are few, so
# this also keeps swings at strikes from counts that might stand in for them:
# 3-1, 2-0, 2-1, 1-0, 0-0 and 3-2. Only a swing's result carries over, priced
# as if it had happened on 3-0:
#   - a foul or miss moves the count to 3-1;
#   - anything put in play is worth the average of what balls in play of that
#     kind produced from that base-out state (all counts, ten-season table).
# Bunts and pitchouts are left out.
#
# Run from anywhere in the repo, after step 3:
#   Rscript projects/3-0-count-decisions/13_swing_dataset.R
# Writes to output/ (git-ignored; rerun to recreate).

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
suppressMessages(library(tidyverse))

out_dir <- rprojroot::find_package_root_file("projects", "3-0-count-decisions", "output")
matrix_file <- file.path(out_dir, "re_count_matrix_2016_2025.parquet")
if (!file.exists(matrix_file)) stop("Run step 03 first: ", matrix_file, " is missing.", call. = FALSE)
matrix <- arrow::read_parquet(matrix_file)

seasons <- 2016:2025
counts <- c("3-0", "3-1", "2-0", "2-1", "1-0", "0-0", "3-2")
pitch_cols <- c(
  "batter", "pitcher", "stand", "p_throws", "n_thruorder_pitcher", "fld_score",
  "plate_x", "plate_z", "sz_top", "sz_bot"
)

# One season at a time: game state needs every pitch of a half-inning.
per_season <- map(seasons, function(season) {
  pitches <- statcast_pitches(season, cols = union(pitch_cols, statcast_state_columns)) |>
    statcast_game_state()
  pitches$result <- swing_result(pitches$description, pitches$events)
  swings <- pitches |>
    filter(!is.na(result)) |>
    mutate(
      season = game_year,
      pitcher_home = inning_topbot == "Top",
      score_margin = bat_score - fld_score,
      strike = in_strike_zone(plate_x, plate_z, sz_bot, sz_top)
    ) |>
    select(
      season, game_pk, at_bat_number, pitch_number, batter, pitcher, stand, p_throws,
      count_pre, bases_pre, outs_pre, state_pre, state_post, runs, inning_complete,
      score_margin, inning, n_thruorder_pitcher, pitcher_home, strike, result
    )
  list(
    # Every ball in play, to price the results.
    in_play = filter(swings, result != "foul_or_miss") |> select(state_pre, state_post, runs, inning_complete, result),
    swings = filter(swings, count_pre %in% counts, strike %in% TRUE) |> select(-strike)
  )
})

prices <- price_swing_results(bind_rows(map(per_season, "in_play")), matrix)
write_csv(prices, file.path(out_dir, "swing_result_values.csv"))

# value: what the swing's result is worth on 3-0 in its state.
swings <- bind_rows(map(per_season, "swings")) |>
  mutate(result_name = as.character(result)) |>
  left_join(select(prices, state_pre = state, result_name = result, value), by = c("state_pre", "result_name")) |>
  select(-result_name, -state_post, -runs)
stopifnot(!anyNA(swings$value))
arrow::write_parquet(swings, file.path(out_dir, "swing_data.parquet"))

cat("Balls in play behind the prices:", sum(prices$pitches), "\n")
cat("\nRuns from 3-0 by result, bases empty and nobody out:\n")
prices |> filter(state == "___ 0") |> mutate(value = round(value, 3)) |> print()

cat("\nSwings at strikes kept, by count, and what they produced:\n")
swings |>
  summarise(
    swings = n(), runs = mean(value),
    foul_or_miss = mean(result == "foul_or_miss"), out = mean(result == "out"), single = mean(result == "single"),
    extra_base = mean(result == "extra_base"), home_run = mean(result == "home_run"),
    .by = count_pre
  ) |>
  arrange(match(count_pre, counts)) |>
  mutate(across(c(runs, foul_or_miss:home_run), \(x) round(x, 3))) |>
  print(width = Inf)
message("Saved swing_data.parquet and swing_result_values.csv to ", out_dir)
