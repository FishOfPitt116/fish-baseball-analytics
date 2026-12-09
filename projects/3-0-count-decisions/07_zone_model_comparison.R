# 3-0 count decisions, step 7: which zone model predicts best?
#
# The chance a 3-0 pitch is in the strike zone is the shared first stage of the
# auto-take and green-light questions. This step fits several kinds of model to
# it and scores them on 3-0 pitches the models haven't seen:
#
#   Train 2017-2022 (2016 has no earlier seasons for the characteristics),
#   validation 2023 (early stopping, penalties, picking depth and the winner),
#   test 2024-2025 (scored once, at the end).
#
# Models: boosted trees (xgboost), a mixed model with random effects for each
# pitcher and batter (mgcv::bam, empirical Bayes), a penalized regression
# (glmnet) and a plain logistic regression on a short list of inputs.
# Two training sets: every count (with the count as an input, read off at 3-0)
# or 3-0 pitches only. Two tracks: the pitcher's and batter's characteristics
# only, or also each player's identity.
# Baselines to beat: the overall 3-0 zone rate, and the count alone.
#
# Run from anywhere in the repo, after steps 5 and 6:
#   Rscript projects/3-0-count-decisions/07_zone_model_comparison.R
# Writes to output/ (git-ignored; rerun to recreate).

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
suppressMessages(library(tidyverse))

out_dir <- rprojroot::find_package_root_file("projects", "3-0-count-decisions", "output")
need <- c("all_pitches", "pitcher_characteristics.parquet", "batter_characteristics.parquet")
missing <- need[!file.exists(file.path(out_dir, need))]
if (length(missing) > 0) {
  stop("Missing ", paste(missing, collapse = ", "), " in output/. Run steps 05 and 06 first.", call. = FALSE)
}

set.seed(116)
nthreads <- 8
train_seasons <- 2017:2022
valid_season <- 2023
test_seasons <- 2024:2025
shortlist_size <- 10

# Data -------------------------------------------------------------------------

cols <- c(
  "season", "game_pk", "at_bat_number", "pitch_number", "pitcher", "batter", "count_pre", "balls", "strikes",
  "bases_pre", "outs_pre", "score_margin", "inning", "n_thruorder_pitcher", "pitcher_home", "stand", "p_throws",
  "in_strike_zone"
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
cat("Training pitches (every count / 3-0 only):", nrow(train_all), "/", nrow(train_30), "\n")
cat("3-0 pitches, validation / test:", nrow(valid), "/", nrow(test), "\n")
rm(d)

all_groups <- c("count", "situation", "hand", "pitcher", "batter")
groups_30 <- setdiff(all_groups, "count")  # every pitch is 3-0, so the count is a constant

# Baselines ------------------------------------------------------------------------

league_rate <- mean(train_30$in_strike_zone)
cat("\nBaseline: the 3-0 zone rate in the training seasons is", round(league_rate, 4), "\n")

# Candidates ------------------------------------------------------------------------

scopes <- list(
  # A player needs this many training pitches to get an effect of their own; 3-0 pitches are rare.
  "every count" = list(train = train_all, groups = all_groups, min_pitches = 200),
  "3-0 only" = list(train = train_30, groups = groups_30, min_pitches = 10)
)

predictions <- list(valid = list(), test = list())
fits_info <- list()

evaluate <- function(label, model, scope, track, fit, seconds, ...) {
  predictions$valid[[label]] <<- predict_zone(fit, valid, ...)
  predictions$test[[label]] <<- predict_zone(fit, test, ...)
  fits_info[[label]] <<- tibble(candidate = label, model = model, trained_on = scope, track = track, seconds = round(seconds))
  cat(sprintf("  %-46s valid %.4f  (%3.0fs)\n", label, log_loss(valid$in_strike_zone, predictions$valid[[label]]), seconds))
  invisible(fit)
}
timed <- function(expr) {
  t0 <- Sys.time()
  value <- force(expr)
  list(value = value, seconds = as.numeric(difftime(Sys.time(), t0, units = "secs")))
}

predictions$valid[["Overall 3-0 rate"]] <- rep(league_rate, nrow(valid))
predictions$test[["Overall 3-0 rate"]] <- rep(league_rate, nrow(test))
fits_info[["Overall 3-0 rate"]] <- tibble(candidate = "Overall 3-0 rate", model = "baseline", trained_on = "3-0 only", track = "none", seconds = 0)

cat("\nFitting (validation log loss on 3-0 pitches, lower is better):\n")

r <- timed(fit_zone_model(train_all, "logistic", "count"))
evaluate("Count only", "baseline", "every count", "none", r$value, r$seconds, count = "3-0")

shortlists <- list()
for (scope_name in names(scopes)) {
  scope <- scopes[[scope_name]]
  count_arg <- if (scope_name == "every count") list(count = "3-0") else list()

  # Boosted trees, trying two depths and keeping the better on validation.
  for (track in c("characteristics", "characteristics + identity")) {
    use_id <- track != "characteristics"
    best <- NULL
    for (depth in c(4, 6)) {
      r <- timed(fit_zone_model(scope$train, "xgboost", scope$groups, id = use_id, valid = valid, min_pitches = scope$min_pitches, nthreads = nthreads, params = list(max_depth = depth)))
      ll <- log_loss(valid$in_strike_zone, predict_zone(r$value, valid))
      if (is.null(best) || ll < best$ll) best <- list(fit = r$value, ll = ll, seconds = r$seconds, depth = depth)
    }
    do.call(evaluate, c(list(sprintf("xgboost, %s, %s", scope_name, track), "xgboost", scope_name, track, best$fit, best$seconds), count_arg))
    if (!use_id) shortlists[[scope_name]] <- top_features(best$fit, shortlist_size)
  }

  for (track in c("characteristics", "characteristics + identity")) {
    use_id <- track != "characteristics"
    r <- timed(fit_zone_model(scope$train, "bam", scope$groups, id = use_id, min_pitches = scope$min_pitches, nthreads = nthreads))
    do.call(evaluate, c(list(sprintf("empirical Bayes, %s, %s", scope_name, track), "empirical Bayes", scope_name, track, r$value, r$seconds), count_arg))
    r <- timed(fit_zone_model(scope$train, "glmnet", scope$groups, id = use_id, valid = valid, min_pitches = scope$min_pitches, nthreads = nthreads))
    do.call(evaluate, c(list(sprintf("penalized regression, %s, %s", scope_name, track), "penalized regression", scope_name, track, r$value, r$seconds), count_arg))
  }

  # Players may act differently at 3-0 than elsewhere: a 3-0-only effect for each.
  if (scope_name == "every count") {
    r <- timed(fit_zone_model(scope$train, "bam", scope$groups, id = TRUE, deviation_3_0 = TRUE, min_pitches = scope$min_pitches, nthreads = nthreads))
    do.call(evaluate, c(list("empirical Bayes + 3-0 effect, every count, characteristics + identity", "empirical Bayes", scope_name, "characteristics + identity", r$value, r$seconds), count_arg))
  }

  # The short list of inputs picked by the trees, trained on training seasons only.
  keep <- shortlists[[scope_name]]
  r <- timed(fit_zone_model(scope$train, "logistic", scope$groups, keep = keep))
  do.call(evaluate, c(list(sprintf("logistic, top %d inputs, %s, characteristics", shortlist_size, scope_name), "logistic", scope_name, "characteristics", r$value, r$seconds), count_arg))
  r <- timed(fit_zone_model(scope$train, "glmnet", scope$groups, keep = keep, valid = valid, nthreads = nthreads))
  do.call(evaluate, c(list(sprintf("penalized regression, top %d inputs, %s, characteristics", shortlist_size, scope_name), "penalized regression", scope_name, "characteristics", r$value, r$seconds), count_arg))
}

cat("\nThe short lists picked by the trees (training seasons only):\n")
iwalk(shortlists, \(x, scope) cat(" ", scope, ":", paste(x, collapse = ", "), "\n"))

# Scores ------------------------------------------------------------------------------

score <- function(actual, p) {
  cal <- calibration_fit(actual, p)
  tibble(log_loss = log_loss(actual, p), auc = auc(actual, p), calibration_intercept = cal$intercept, calibration_slope = cal$slope)
}
candidates <- names(predictions$test)
baseline_loss <- pitch_log_loss(test$in_strike_zone, predictions$test[["Overall 3-0 rate"]])

scores <- map(candidates, function(label) {
  p_valid <- predictions$valid[[label]]
  p_test <- predictions$test[[label]]
  loss <- pitch_log_loss(test$in_strike_zone, p_test)
  vs_baseline <- cluster_bootstrap_diff(baseline_loss, loss, test$batter, n_boot = 1000, seed = 1)
  bind_cols(
    tibble(candidate = label),
    rename_with(score(valid$in_strike_zone, p_valid), \(x) paste0("valid_", x)),
    rename_with(score(test$in_strike_zone, p_test), \(x) paste0("test_", x)),
    tibble(test_gain_vs_overall_rate = vs_baseline$estimate, gain_low = vs_baseline$low, gain_high = vs_baseline$high)
  )
}) |>
  list_rbind() |>
  left_join(list_rbind(fits_info), by = "candidate") |>
  relocate(model, trained_on, track, .after = candidate) |>
  arrange(valid_log_loss)

winner <- scores$candidate[1]
cat("\nBest on validation:", winner, "\n")
loss_winner <- pitch_log_loss(test$in_strike_zone, predictions$test[[winner]])
scores$test_loss_minus_winner <- map_dbl(scores$candidate, \(label) {
  mean(pitch_log_loss(test$in_strike_zone, predictions$test[[label]]) - loss_winner)
})

write_csv(scores, file.path(out_dir, "zone_model_scores.csv"))
arrow::write_parquet(
  bind_cols(
    select(test, season, game_pk, at_bat_number, pitch_number, pitcher, batter, in_strike_zone),
    as_tibble(predictions$test) |> rename_with(\(x) paste0("p_", make.names(x)))
  ),
  file.path(out_dir, "zone_model_test_predictions.parquet")
)

cat("\nScores on 3-0 pitches, best on validation first. Gain = log loss improvement over the overall 3-0 rate on the test pitches (95% interval, resampling batters; positive is better):\n")
scores |>
  transmute(
    candidate, valid = round(valid_log_loss, 4), test = round(test_log_loss, 4), test_auc = round(test_auc, 3),
    slope = round(test_calibration_slope, 2),
    gain = sprintf("%+.4f (%+.4f, %+.4f)", test_gain_vs_overall_rate, gain_low, gain_high)
  ) |>
  print(n = Inf, width = Inf)

# Charts -----------------------------------------------------------------------------------

plot_data <- scores |>
  filter(candidate != "Overall 3-0 rate") |>
  mutate(candidate = fct_reorder(candidate, test_gain_vs_overall_rate))
chart <- ggplot(plot_data, aes(test_gain_vs_overall_rate, candidate)) +
  geom_vline(xintercept = 0, colour = "#8f8f8f") +
  geom_errorbar(aes(xmin = gain_low, xmax = gain_high), width = 0.25, colour = "#4c78a8", orientation = "y") +
  geom_point(colour = "#4c78a8", size = 2.6) +
  labs(
    title = "Do the zone models beat the overall 3-0 rate?",
    x = "Log loss improvement over a constant guess (higher is better)", y = NULL,
    caption = "3-0 pitches, 2024-2025 (test seasons). Bars are 95% intervals, resampling batters."
  ) +
  theme_minimal(base_size = 11) +
  theme(
    plot.title.position = "plot", plot.title = element_text(face = "bold", colour = "#191919"),
    plot.caption = element_text(colour = "#5c5c5c", hjust = 0), plot.caption.position = "plot",
    panel.grid.minor = element_blank(), plot.background = element_rect(fill = "white", colour = NA),
    plot.margin = margin(16, 16, 16, 16)
  )
ggsave(file.path(out_dir, "zone_model_scores.png"), chart, width = 10, height = 6.5, dpi = 150, bg = "white")

calib <- calibration_table(test$in_strike_zone, predictions$test[[winner]], bins = 10)
cat("\nCalibration of the validation winner on the test pitches (deciles of predicted chance):\n")
print(mutate(calib, across(c(predicted, actual), \(x) round(x, 3))))

message("Saved zone_model_scores.csv, zone_model_test_predictions.parquet and zone_model_scores.png to ", out_dir)
