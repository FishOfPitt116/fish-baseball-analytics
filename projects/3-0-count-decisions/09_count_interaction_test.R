# 3-0 count decisions, step 9: do other counts' pitches help, once trait
# effects may differ by count?
#
# Step 8 found the linear models did much worse fit on every count than on 3-0
# pitches alone, but those gave each trait one effect for every count. Here the
# pooled model may give the pitcher's and batter's traits and handedness a
# different effect at 3-0, or one that changes with the balls and strikes.
# Every candidate is the same penalized regression (glmnet), with the same
# splits as step 8: train 2017-2022, penalty chosen on 2023, test 2024-2025.
# The test seasons were already used by step 8, so this is a second look at them.
#
# Run from anywhere in the repo, after steps 6 and 7:
#   Rscript projects/3-0-count-decisions/09_count_interaction_test.R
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
# By default glmnet stops its path of penalties early, and the pooled models then
# picked the last penalty tried. Run the whole path instead.
invisible(glmnet::glmnet.control(fdev = 0, devmax = 1))
train_seasons <- 2017:2022
valid_season <- 2023
test_seasons <- 2024:2025

cols <- c(
  "season", "pitcher", "batter", "count_pre", "balls", "strikes", "bases_pre", "outs_pre", "score_margin",
  "inning", "n_thruorder_pitcher", "pitcher_home", "stand", "p_throws", "in_strike_zone"
)
pitches <- arrow::open_dataset(file.path(out_dir, "all_pitches")) |>
  filter(season >= !!min(train_seasons)) |>
  select(all_of(cols)) |>
  collect()
d <- zone_model_data(
  pitches,
  arrow::read_parquet(file.path(out_dir, "pitcher_characteristics.parquet")),
  arrow::read_parquet(file.path(out_dir, "batter_characteristics.parquet"))
)
rm(pitches)
train_all <- filter(d, season %in% train_seasons)
train_30 <- filter(train_all, count_pre == "3-0")
valid <- filter(d, season == valid_season, count_pre == "3-0")
test <- filter(d, season %in% test_seasons, count_pre == "3-0")
rm(d)

all_groups <- c("count", "situation", "hand", "pitcher", "batter")
candidates <- list(
  "3-0 pitches only" = list(train = train_30, groups = setdiff(all_groups, "count"), kind = "none"),
  "every count, one effect per trait" = list(train = train_all, groups = all_groups, kind = "none"),
  "every count, separate 3-0 effects" = list(train = train_all, groups = all_groups, kind = "3-0"),
  "every count, effects by balls and strikes" = list(train = train_all, groups = all_groups, kind = "balls_strikes")
)

rate <- mean(train_30$in_strike_zone)
baseline <- pitch_log_loss(test$in_strike_zone, rep(rate, nrow(test)))

losses <- list()
scores <- list()
for (label in names(candidates)) {
  c_ <- candidates[[label]]
  fit <- fit_zone_model(c_$train, "glmnet", c_$groups, valid = valid, count_interactions = c_$kind)
  p_valid <- predict_zone(fit, valid)
  p_test <- predict_zone(fit, test)
  losses[[label]] <- pitch_log_loss(test$in_strike_zone, p_test)
  gain <- cluster_bootstrap_diff(baseline, losses[[label]], test$batter, n_boot = 1000, seed = 1)
  scores[[label]] <- tibble(
    candidate = label, valid_log_loss = log_loss(valid$in_strike_zone, p_valid),
    test_log_loss = log_loss(test$in_strike_zone, p_test), test_auc = auc(test$in_strike_zone, p_test),
    test_calibration_slope = calibration_fit(test$in_strike_zone, p_test)$slope,
    gain_vs_overall_rate = gain$estimate, gain_low = gain$low, gain_high = gain$high,
    lambda = fit$lambda, smallest_lambda_tried = min(fit$glmnet$lambda)
  )
  if (c_$kind == "3-0") {
    b <- as.matrix(stats::coef(fit$glmnet, s = fit$lambda))[, 1]
    extra <- b[grep(":3_0$", names(b))]
    extra <- extra[order(-abs(extra))]
    cat("\nLargest extra 3-0 effects (added to the shared effect, per standard deviation of the input):\n")
    for (nm in head(names(extra), 8)) {
      trait <- sub(":3_0$", "", nm)
      cat(sprintf("  %-28s shared %+.3f   extra at 3-0 %+.3f\n", trait, b[[trait]], extra[[nm]]))
    }
  }
  rm(fit)
  invisible(gc())
}
scores <- list_rbind(scores)

# Paired differences on the test pitches: positive means the first is better.
pairs <- expand_grid(model = names(candidates)[3:4], against = names(candidates)[1:2])
differences <- pmap(pairs, function(model, against) {
  diff <- cluster_bootstrap_diff(losses[[against]], losses[[model]], test$batter, n_boot = 1000, seed = 1)
  tibble(model = model, against = against, gain = diff$estimate, low = diff$low, high = diff$high)
}) |>
  list_rbind()

write_csv(scores, file.path(out_dir, "count_interaction_scores.csv"))
write_csv(differences, file.path(out_dir, "count_interaction_differences.csv"))
cat("\nScores on 3-0 pitches (gain is over the overall 3-0 rate, test seasons):\n")
print(mutate(scores, across(where(is.numeric), \(x) signif(x, 4))), width = Inf)
cat("\nDifferences on the test pitches (positive: the first is better):\n")
print(mutate(differences, across(where(is.numeric), \(x) round(x, 5))), width = Inf)
message("Saved count_interaction_scores.csv and count_interaction_differences.csv to ", out_dir)
