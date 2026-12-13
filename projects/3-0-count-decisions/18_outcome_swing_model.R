# 3-0 count decisions, step 18: the outcome swing model.
#
# Predicts the chance of each result, then priced by base-out state,
# from batter and pitcher traits, the situation and the count. For each season
# 2021-2025: the weights for other counts and the penalty are chosen on 2017 up
# to the season before (leaving a season out, scored on its 3-0 swings), then
# that season's 3-0 swings are predicted. Takes a while: 64 weight combinations.
#
# Run from anywhere in the repo, after steps 15 and 16:
#   Rscript projects/3-0-count-decisions/18_outcome_swing_model.R
# Writes to output/ (git-ignored; rerun to recreate).

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
suppressMessages(library(tidyverse))

out_dir <- rprojroot::find_package_root_file("projects", "3-0-count-decisions", "output")
need <- c("swing_data.parquet", "swing_result_values.csv", "batter_swing_traits.parquet", "pitcher_swing_traits.parquet")
missing <- need[!file.exists(file.path(out_dir, need))]
if (length(missing) > 0) {
  stop("Missing ", paste(missing, collapse = ", "), " in output/. Run steps 15 and 16 first.", call. = FALSE)
}

swings <- arrow::read_parquet(file.path(out_dir, "swing_data.parquet")) |>
  filter(season >= 2017) |>
  arrange(game_pk, at_bat_number, pitch_number)
data <- swing_model_data(
  swings,
  arrow::read_parquet(file.path(out_dir, "batter_swing_traits.parquet")),
  arrow::read_parquet(file.path(out_dir, "pitcher_swing_traits.parquet")),
  read_csv(file.path(out_dir, "swing_result_values.csv"), show_col_types = FALSE)
)

grid <- expand.grid(hitter = c(0, 0.1, 0.3, 1), earlier = c(0, 0.1, 0.3, 1), full = c(0, 0.1, 0.3, 1))
cores <- max(1, parallel::detectCores() - 2)
test <- rolling_swing_test(data, "outcome", 2021:2025, grid, cores)
arrow::write_parquet(test$predictions, file.path(out_dir, "swing_outcome_predictions.parquet"))
write_csv(test$choices, file.path(out_dir, "swing_outcome_choices.csv"))

cat("Weights chosen for each test season (learned version), and each group alone:\n")
print(as.data.frame(mutate(test$choices, across(where(is.double), \(x) signif(x, 4)))), row.names = FALSE)
message("Saved swing_outcome_predictions.parquet and swing_outcome_choices.csv to ", out_dir)
