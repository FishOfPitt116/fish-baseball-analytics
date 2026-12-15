# 3-0 count decisions, step 10: a small zone model that can be explained.
#
# A plain logistic regression on 3-0 pitches: the batter's contact quality plus
# a few pitcher traits and parts of the game situation (step 9 showed other
# counts' pitches add nothing; step 11 that the situation matters).
#
#   - The order the other inputs are added in comes from the training seasons
#     only (2017-2022), leaving one season out at a time.
#   - The number of inputs (3, 5 or 7) is chosen on 2023.
#   - Only the chosen size is scored on 2024-2025, and compared pitch by pitch
#     with step 8's full 3-0 penalized regression.
#
# Each input's effect is per standard deviation on the training pitches, with
# intervals from resampling whole pitchers (the batter trait: whole batters).
#
# Run from anywhere in the repo, after steps 6, 7 and 8:
#   Rscript projects/3-0-count-decisions/10_compact_model.R
# Writes to output/ (git-ignored; rerun to recreate).

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
suppressMessages(library(tidyverse))

out_dir <- rprojroot::find_package_root_file("projects", "3-0-count-decisions", "output")
need <- c("all_pitches", "pitcher_characteristics.parquet", "batter_characteristics.parquet", "zone_model_test_predictions.parquet")
missing <- need[!file.exists(file.path(out_dir, need))]
if (length(missing) > 0) {
  stop("Missing ", paste(missing, collapse = ", "), " in output/. Run steps 06, 07 and 08 first.", call. = FALSE)
}

set.seed(116)
train_seasons <- 2017:2022
valid_season <- 2023
test_seasons <- 2024:2025
sizes <- c(3, 5, 7)

pitches <- arrow::open_dataset(file.path(out_dir, "all_pitches")) |>
  filter(season >= !!min(train_seasons), count_pre == "3-0") |>
  select(season, game_pk, at_bat_number, pitch_number, pitcher, batter, count_pre, in_strike_zone,
         bases_pre, outs_pre, score_margin, inning, n_thruorder_pitcher, pitcher_home) |>
  collect() |>
  arrange(game_pk, at_bat_number, pitch_number)
d <- zone_model_data(
  pitches,
  arrow::read_parquet(file.path(out_dir, "pitcher_characteristics.parquet")),
  arrow::read_parquet(file.path(out_dir, "batter_characteristics.parquet"))
) |>
  filter(!is.na(in_strike_zone))
# The situation as the numbers the model reads, unscaled, so they can be chosen
# one at a time.
no_scaling <- tibble(name = character(), mean = numeric(), sd = numeric())
situation <- as_tibble(zone_features(d, "situation", scaling = no_scaling)$x)
d[names(situation)] <- situation
train <- filter(d, season %in% train_seasons)
valid <- filter(d, season == valid_season)
test <- filter(d, season %in% test_seasons)
cat("3-0 pitches, train / validation / test:", nrow(train), "/", nrow(valid), "/", nrow(test), "\n")

# Choose ----------------------------------------------------------------------

order_added <- forward_select(
  train, candidates = c(paste0("p_", characteristic_names("pitcher")), names(situation)),
  forced = "b_contact_quality", max_size = max(sizes)
)
cat("\nThe order inputs were added in (log loss on left-out training seasons):\n")
print(mutate(order_added, cv_log_loss = round(cv_log_loss, 5)))

fit_size <- function(size) {
  fit_zone_model(train, "logistic", c("situation", "pitcher", "batter"), keep = order_added$feature[seq_len(size)])
}
by_size <- tibble(size = sizes) |>
  mutate(valid_log_loss = map_dbl(size, \(s) log_loss(valid$in_strike_zone, predict_zone(fit_size(s), valid))))
chosen <- by_size$size[which.min(by_size$valid_log_loss)]
cat("\nLog loss on 2023 by number of inputs:\n")
print(mutate(by_size, valid_log_loss = round(valid_log_loss, 5)))
cat("Chosen:", chosen, "inputs\n")

# Score the chosen model on the test seasons -----------------------------------

features <- order_added$feature[seq_len(chosen)]
p_test <- predict_zone(fit_size(chosen), test)
full_name <- "p_penalized.regression..3.0.only..characteristics"
full <- arrow::read_parquet(file.path(out_dir, "zone_model_test_predictions.parquet")) |>
  select(game_pk, at_bat_number, pitch_number, p_full = all_of(full_name))
matched <- test |>
  mutate(p_compact = p_test) |>
  inner_join(full, by = c("game_pk", "at_bat_number", "pitch_number"))
stopifnot(nrow(matched) == nrow(test))

loss <- pitch_log_loss(matched$in_strike_zone, matched$p_compact)
overall <- pitch_log_loss(matched$in_strike_zone, rep(mean(train$in_strike_zone), nrow(matched)))
versus <- function(other, label) {
  diff <- cluster_bootstrap_diff(other, loss, matched$batter, n_boot = 1000, seed = 1)
  tibble(compared_with = label, gain = diff$estimate, low = diff$low, high = diff$high)
}
comparison <- bind_rows(
  versus(overall, "overall 3-0 rate"),
  versus(pitch_log_loss(matched$in_strike_zone, matched$p_full), "full 3-0 penalized regression")
)
cat(sprintf("\nTest, %d inputs: log loss %.4f, AUC %.3f, calibration slope %.2f\n", chosen,
            mean(loss), auc(matched$in_strike_zone, matched$p_compact),
            calibration_fit(matched$in_strike_zone, matched$p_compact)$slope))
cat("Gain on the test pitches (positive: the compact model is better; resampling batters):\n")
print(mutate(comparison, across(c(gain, low, high), \(x) round(x, 5))))
quantiles <- quantile(matched$p_compact, c(0.01, 0.1, 0.5, 0.9, 0.99))
cat("\nPredicted chance in the zone (1st, 10th, 50th, 90th, 99th percentile):", sprintf("%.3f", quantiles), "\n")

# What each input does -------------------------------------------------------------

together <- bind_rows(
  trait_effects(train, features, cluster = "pitcher", n_boot = 500, seed = 2) |> mutate(resampled = "pitcher"),
  trait_effects(train, features, cluster = "batter", n_boot = 500, seed = 2) |> mutate(resampled = "batter")
) |>
  filter(resampled == if_else(startsWith(feature, "b_"), "batter", "pitcher"))
alone <- map(features, \(f) trait_effects(train, f, cluster = if (startsWith(f, "b_")) "batter" else "pitcher", n_boot = 500, seed = 2)) |>
  list_rbind()
spread <- tibble(
  feature = features,
  average = map_dbl(features, \(f) mean(train[[f]])),
  sd = map_dbl(features, \(f) sd(train[[f]]))
)
effects <- spread |>
  left_join(select(together, feature, points, points_low, points_high), by = "feature") |>
  left_join(select(alone, feature, alone = points, alone_low = points_low, alone_high = points_high), by = "feature") |>
  arrange(match(feature, features))
cat("\nPercentage points of zone chance for one standard deviation more of each input,\nwith the others held equal (points) and on its own (alone):\n")
print(mutate(effects, across(where(is.numeric), \(x) round(x, 3))), width = Inf)

write_csv(order_added, file.path(out_dir, "compact_model_order.csv"))
write_csv(by_size, file.path(out_dir, "compact_model_sizes.csv"))
write_csv(comparison, file.path(out_dir, "compact_model_scores.csv"))
write_csv(effects, file.path(out_dir, "compact_model_effects.csv"))
message("Saved compact_model_order.csv, _sizes.csv, _scores.csv and _effects.csv to ", out_dir)
