# 3-0 count decisions, step 12: the final zone model.
#
# A penalized regression on 3-0 pitches with the pitcher's and batter's
# characteristics, the situation and handedness (step 9: other counts add
# nothing; step 8: the fancier models are no better).
#
#   1. Rolling test: for each season 2021-2025, fit on the seasons before it
#      (from 2017) and score it. These scores are the model's accuracy.
#   2. Fit on every season, 2017-2025, and save it for zone_chance().
#   3. A table of the chance for 2025 pitchers and batters, bases empty, nobody
#      out in the first inning.
#
# There is no 2026 data yet, so the final fit itself has no unseen season.
#
# Run from anywhere in the repo, after steps 6 and 7:
#   Rscript projects/3-0-count-decisions/12_final_zone_model.R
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
# Run glmnet's whole penalty path, so the chosen penalty isn't just where it stopped.
invisible(glmnet::glmnet.control(fdev = 0, devmax = 1))
first_season <- 2017
rolling_seasons <- 2021:2025
table_season <- 2025
table_min_pa <- 100

cols <- c(
  "season", "game_pk", "at_bat_number", "pitch_number", "pitcher", "batter", "count_pre", "bases_pre", "outs_pre",
  "score_margin", "inning", "n_thruorder_pitcher", "pitcher_home", "stand", "p_throws", "in_strike_zone"
)
pitcher_chars <- arrow::read_parquet(file.path(out_dir, "pitcher_characteristics.parquet"))
batter_chars <- arrow::read_parquet(file.path(out_dir, "batter_characteristics.parquet"))
all_pitches <- arrow::open_dataset(file.path(out_dir, "all_pitches"))
pitches <- all_pitches |>
  filter(season >= first_season, count_pre == "3-0") |>
  select(all_of(cols)) |>
  collect() |>
  arrange(game_pk, at_bat_number, pitch_number)
d <- zone_model_data(pitches, pitcher_chars, batter_chars) |> filter(!is.na(in_strike_zone))

# 1. Rolling test ----------------------------------------------------------------

rolling <- rolling_zone_test(d, rolling_seasons, n_boot = 1000, seed = 1)
cat("Each season scored by a model fit on the seasons before it (gain over their zone rate):\n")
print(mutate(rolling$scores, across(c(zone_rate, auc, gain, low, high), \(x) round(x, 4))))
pred <- rolling$predictions
calibration <- calibration_table(pred$in_strike_zone, pred$p, bins = 10)
cat("\nCalibration over 2021-2025 (deciles of predicted chance):\n")
print(mutate(calibration, across(c(predicted, actual), \(x) round(x, 3))))
cat("Calibration slope:", round(calibration_fit(pred$in_strike_zone, pred$p)$slope, 2), "\n")
cat("\nPitchers with and without earlier history:\n")
pred |>
  summarise(pitches = n(), predicted = round(mean(p), 3), actual = round(mean(in_strike_zone), 3), .by = pitcher_history) |>
  print()

# 2. Final fit -----------------------------------------------------------------------

model <- zone_final_model(d, pitcher_chars, batter_chars, n_boot = 200, seed = 2)
cat("\nFinal fit on", nrow(d), "pitches. Penalty", signif(model$fit$lambda, 3),
    "(smallest on the path:", signif(min(model$fit$glmnet$lambda), 3), ")\n")
saveRDS(model, file.path(out_dir, "zone_model_final.rds"))

# 3. The 2025 table --------------------------------------------------------------------

regulars <- function(role) {
  all_pitches |>
    filter(season == table_season, !is.na(events)) |>
    select(all_of(role)) |>
    collect() |>
    count(.data[[role]]) |>
    filter(n >= table_min_pa) |>
    pull(1) |>
    sort()
}
matchups <- expand_grid(pitcher = regulars("pitcher"), batter = regulars("batter")) |> mutate(season = table_season)
chances <- zone_chance(model, matchups)

people <- player_ids(cols = c("mlbam_id", "name_first", "name_last"))
name_of <- function(id) {
  at <- match(as.character(id), as.character(people$mlbam_id))
  ifelse(is.na(at), as.character(id), paste(people$name_first[at], people$name_last[at]))
}
chances <- chances |> mutate(pitcher_name = name_of(pitcher), batter_name = name_of(batter), .after = batter)
arrow::write_parquet(chances, file.path(out_dir, "zone_chances_2025.parquet"))

cat("\n2025 matchups in the table:", nrow(chances), "\n")
cat("Chance in the zone (1st, 10th, 50th, 90th, 99th percentile):",
    sprintf("%.3f", quantile(chances$p, c(0.01, 0.1, 0.5, 0.9, 0.99))), "\n")
cat("Typical width of the 95% interval:", round(median(chances$high - chances$low), 3), "\n")

by_player <- function(name, role) {
  chances |>
    summarise(chance = mean(p), low = mean(low), high = mean(high), .by = all_of(name)) |>
    arrange(desc(chance)) |>
    mutate(across(c(chance, low, high), \(x) round(x, 3)))
}
for (role in c("pitcher", "batter")) {
  ranked <- by_player(paste0(role, "_name"), role)
  cat("\nAverage chance by", role, "- highest and lowest five:\n")
  print(bind_rows(head(ranked, 5), tail(ranked, 5)), n = 10)
}

write_csv(rolling$scores, file.path(out_dir, "zone_model_rolling_scores.csv"))
write_csv(calibration, file.path(out_dir, "zone_model_rolling_calibration.csv"))
message("Saved zone_model_final.rds, zone_chances_2025.parquet and zone_model_rolling_*.csv to ", out_dir)
