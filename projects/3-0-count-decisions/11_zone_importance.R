# 3-0 count decisions, step 11: what does the full zone model rely on?
#
# The model is step 8's penalized regression on 3-0 pitches with the pitcher's
# and batter's characteristics, the situation and handedness. It is fit on
# 2017-2022 (penalty chosen on 2023) and examined on the 2024-2025 pitches:
#
#   - Shuffle a group of inputs, or one input, and see how much worse it predicts.
#   - Refit without each group and compare.
#   - Move each trait from its 10th to its 90th percentile and see how the
#     predicted chance changes.
#
# This describes the model. It isn't used to choose inputs: that would use the
# test pitches.
#
# Run from anywhere in the repo, after steps 6 and 7:
#   Rscript projects/3-0-count-decisions/11_zone_importance.R
# Writes to output/ (git-ignored; rerun to recreate).

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
suppressMessages(library(tidyverse))

out_dir <- rprojroot::find_package_root_file("projects", "3-0-count-decisions", "output")
need <- c("all_pitches", "pitcher_characteristics.parquet", "batter_characteristics.parquet")
missing <- need[!file.exists(file.path(out_dir, need))]
if (length(missing) > 0) {
  stop("Missing ", paste(missing, collapse = ", "), " in output/. Run steps 06 and 07 first.", call. = FALSE)
}

set.seed(116)
train_seasons <- 2017:2022
valid_season <- 2023
test_seasons <- 2024:2025

cols <- c(
  "season", "game_pk", "at_bat_number", "pitch_number", "pitcher", "batter", "count_pre", "bases_pre", "outs_pre",
  "score_margin", "inning", "n_thruorder_pitcher", "pitcher_home", "stand", "p_throws", "in_strike_zone"
)
pitches <- arrow::open_dataset(file.path(out_dir, "all_pitches")) |>
  filter(season >= !!min(train_seasons), count_pre == "3-0") |>
  select(all_of(cols)) |>
  collect() |>
  arrange(game_pk, at_bat_number, pitch_number)
d <- zone_model_data(
  pitches,
  arrow::read_parquet(file.path(out_dir, "pitcher_characteristics.parquet")),
  arrow::read_parquet(file.path(out_dir, "batter_characteristics.parquet"))
) |>
  filter(!is.na(in_strike_zone))
train <- filter(d, season %in% train_seasons)
valid <- filter(d, season == valid_season)
test <- filter(d, season %in% test_seasons)

model_groups <- c("situation", "hand", "pitcher", "batter")
fit <- fit_zone_model(train, "glmnet", model_groups, valid = valid)
predict_full <- function(data) predict_zone(fit, data)
full_loss <- pitch_log_loss(test$in_strike_zone, predict_full(test))
overall <- pitch_log_loss(test$in_strike_zone, rep(mean(train$in_strike_zone), nrow(test)))
cat("Full model, gain over the overall 3-0 rate on the test pitches:", sprintf("%+.4f", mean(overall - full_loss)), "\n")

traits <- c(paste0("p_", characteristic_names("pitcher")), paste0("b_", characteristic_names("batter")))
columns <- list(
  "pitcher traits" = c(paste0("p_", characteristic_names("pitcher")), "p_has_history"),
  "batter traits" = c(paste0("b_", characteristic_names("batter")), "b_has_history"),
  "handedness" = c("stand", "p_throws"),
  "game situation" = c("bases_pre", "outs_pre", "score_margin", "inning", "n_thruorder_pitcher", "pitcher_home")
)

by_group <- permutation_importance(test, predict_full, columns, cluster = test$batter, n_repeat = 30, seed = 1)
inputs <- c(traits, columns[["game situation"]], columns[["handedness"]])
by_input <- permutation_importance(test, predict_full, set_names(as.list(inputs), inputs), cluster = test$batter, n_repeat = 30, seed = 1)

# Refit without each group: what is lost if it was never there.
input_group <- c("pitcher traits" = "pitcher", "batter traits" = "batter", "handedness" = "hand", "game situation" = "situation")
without <- imap(input_group, \(group, label) {
  refit <- fit_zone_model(train, "glmnet", setdiff(model_groups, group), valid = valid)
  diff <- cluster_bootstrap_diff(pitch_log_loss(test$in_strike_zone, predict_zone(refit, test)), full_loss, test$batter, n_boot = 1000, seed = 1)
  tibble(group = label, estimate = diff$estimate, low = diff$low, high = diff$high)
}) |>
  list_rbind() |>
  arrange(desc(estimate))

effects <- trait_range_effect(test, predict_full, c(traits, "inning")) |>
  arrange(desc(abs(points)))

round_all <- function(x, digits) mutate(x, across(where(is.numeric), \(v) round(v, digits)))
cat("\nRise in log loss when a group is shuffled (test pitches, 95% interval resampling batters):\n")
print(round_all(by_group, 5))
cat("\nRise in log loss when the model is refit without a group:\n")
print(round_all(without, 5))
cat("\nRise in log loss when one input is shuffled (top 10):\n")
print(round_all(head(by_input, 10), 5))
cat("\nZone rate by runners on base (first, second, third), training seasons:\n")
print(train |> summarise(pitches = n(), zone_rate = round(mean(in_strike_zone), 3), .by = bases_pre) |> arrange(bases_pre))
cat("\nChange in predicted zone chance, in points, from a trait's 10th to 90th percentile (top 10):\n")
print(round_all(head(effects, 10), 3))

write_csv(by_group, file.path(out_dir, "zone_importance_groups.csv"))
write_csv(without, file.path(out_dir, "zone_importance_without.csv"))
write_csv(by_input, file.path(out_dir, "zone_importance_inputs.csv"))
write_csv(effects, file.path(out_dir, "zone_importance_effects.csv"))
message("Saved zone_importance_groups.csv, _without.csv, _inputs.csv and _effects.csv to ", out_dir)
