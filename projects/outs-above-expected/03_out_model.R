# Step 3: the chance each ball in play becomes an out, three ways:
# - baseline: the out rate for its ball type and season;
# - coarse: only what minor-league play-by-play also records (this is the one that
#   has to pass);
# - rich: coarse plus Statcast's exit velocity, launch angle, projected distance and
#   fielder alignment, to show what the coarse model gives up.
# Every probability comes from a model that didn't see that ball's game (5 folds by
# game). Writes output/out_probability.parquet and output/out_model_metrics.csv.

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
library(tidyverse)

out_dir <- file.path(rprojroot::find_package_root_file(), "projects", "outs-above-expected", "output")
input <- file.path(out_dir, "balls_in_play.parquet")
if (!file.exists(input)) stop("Run step 1 (01_balls_in_play.R) first.", call. = FALSE)

key <- c("game_pk", "at_bat_number", "pitch_number")
balls <- arrow::read_parquet(input)
y <- as.numeric(balls$out)
nthread <- max(1L, parallel::detectCores())

# Indicator columns for a categorical input; a missing value is NA in every column,
# which xgboost treats as missing.
one_hot <- function(x, prefix) {
  lv <- sort(unique(x[!is.na(x)]))
  m <- sapply(lv, function(l) as.numeric(x == l))
  colnames(m) <- paste0(prefix, make.names(lv))
  m
}

# Where a grounder was picked up gives away the result (a single through the hole is
# picked up by an outfielder far away), so grounders get direction only.
air_distance <- ifelse(balls$bb_type == "ground_ball", NA_real_, balls$distance)

x_coarse <- cbind(
  spray_angle = balls$spray_angle,
  distance = air_distance,
  season = balls$season,
  stand_r = as.numeric(balls$stand == "R"),
  outs = balls$outs,
  on_1b = as.numeric(balls$on_1b), on_2b = as.numeric(balls$on_2b), on_3b = as.numeric(balls$on_3b),
  one_hot(balls$bb_type, "bb_"),
  one_hot(balls$hardness, "hard_"),
  one_hot(balls$park, "park_")
)
x_rich <- cbind(
  x_coarse,
  launch_speed = balls$launch_speed,
  launch_angle = balls$launch_angle,
  hit_distance_sc = balls$hit_distance_sc,
  one_hot(balls$if_fielding_alignment, "if_"),
  one_hot(balls$of_fielding_alignment, "of_")
)
cat("Inputs: coarse", ncol(x_coarse), "columns, rich", ncol(x_rich), "columns,", nrow(balls), "balls\n")

# Five folds by game, so a game's balls are never split between fitting and predicting.
set.seed(20261229)
games <- unique(balls$game_pk)
fold_of_game <- setNames(sample(rep_len(1:5, length(games))), games)
fold <- unname(fold_of_game[as.character(balls$game_pk)])

base_params <- list(
  objective = "binary:logistic", eval_metric = "logloss", eta = 0.1,
  subsample = 0.8, colsample_bytree = 0.8, nthread = nthread, tree_method = "hist"
)
candidates <- list(
  list(max_depth = 6, min_child_weight = 50),
  list(max_depth = 8, min_child_weight = 100),
  list(max_depth = 10, min_child_weight = 200)
)

# Light tuning on fold 1: fit on folds 2-5, stop early on fold 1, keep the best
# settings and number of rounds.
tune <- function(x, name) {
  train <- fold != 1
  dtrain <- xgboost::xgb.DMatrix(x[train, ], label = y[train])
  dvalid <- xgboost::xgb.DMatrix(x[!train, ], label = y[!train])
  res <- map(candidates, function(cand) {
    b <- xgboost::xgb.train(modifyList(base_params, cand), dtrain,
      nrounds = 3000, evals = list(valid = dvalid), early_stopping_rounds = 30, verbose = 0
    )
    es <- attributes(b)$early_stop
    tibble(model = name, max_depth = cand$max_depth, min_child_weight = cand$min_child_weight,
      rounds = as.integer(es$best_iteration), valid_log_loss = es$best_score)
  }) |> list_rbind()
  print(as.data.frame(res), row.names = FALSE)
  res[which.min(res$valid_log_loss), ]
}

# Out-of-fold predictions with the chosen settings.
cross_fit <- function(x, best) {
  params <- modifyList(base_params, list(max_depth = best$max_depth, min_child_weight = best$min_child_weight))
  p <- numeric(nrow(x))
  booster <- NULL
  for (k in 1:5) {
    train <- fold != k
    booster <- xgboost::xgb.train(params, xgboost::xgb.DMatrix(x[train, ], label = y[train]),
      nrounds = best$rounds, verbose = 0)
    p[!train] <- predict(booster, xgboost::xgb.DMatrix(x[!train, ]))
  }
  list(p = p, booster = booster)
}

cat("\nTuning (fold 1 held out)\n")
best_coarse <- tune(x_coarse, "coarse")
best_rich <- tune(x_rich, "rich")
fit_coarse <- cross_fit(x_coarse, best_coarse)
fit_rich <- cross_fit(x_rich, best_rich)

# Baseline: each fold's out rate by ball type and season from the other folds.
p_base <- numeric(nrow(balls))
for (k in 1:5) {
  rates <- balls[fold != k, ] |> summarise(r = mean(out), .by = c(bb_type, season))
  test <- fold == k
  p_base[test] <- left_join(balls[test, c("bb_type", "season")], rates, by = c("bb_type", "season"))$r
}

probs <- tibble(balls[, key], fold = fold, p_baseline = p_base, p_coarse = fit_coarse$p, p_rich = fit_rich$p)
arrow::write_parquet(probs, file.path(out_dir, "out_probability.parquet"))

score <- function(actual, p) {
  cf <- calibration_fit(actual, p)
  tibble(n = length(actual), log_loss = log_loss(actual, p), brier = mean((p - actual)^2),
    auc = auc(actual, p), cal_intercept = cf$intercept, cal_slope = cf$slope)
}
models <- c(baseline = "p_baseline", coarse = "p_coarse", rich = "p_rich")
groups <- c(list(all = rep(TRUE, nrow(balls))), split(rep(TRUE, nrow(balls)), balls$bb_type) |> imap(~ balls$bb_type == .y))
metrics <- imap(groups, function(rows, g) {
  imap(models, function(col, m) mutate(score(balls$out[rows], probs[[col]][rows]), model = m, bb_type = g, .before = 1)) |> list_rbind()
}) |> list_rbind()
settings <- bind_rows(best_coarse, best_rich) |> select(model, max_depth, min_child_weight, rounds)
write_csv(left_join(metrics, settings, by = "model"), file.path(out_dir, "out_model_metrics.csv"))

cat("\nChosen settings\n")
print(as.data.frame(settings), row.names = FALSE)

cat("\nOut-of-fold scores (lower log loss and Brier are better; calibration slope 1 and intercept 0 are ideal)\n")
metrics |>
  mutate(across(c(log_loss, brier, auc, cal_intercept, cal_slope), ~ round(.x, 4))) |>
  as.data.frame() |>
  print(row.names = FALSE)

cat("\nCalibration of the coarse model, by tenth of predicted out chance\n")
calibration_table(balls$out, probs$p_coarse) |>
  mutate(across(c(predicted, actual), ~ round(.x, 3))) |>
  as.data.frame() |>
  print(row.names = FALSE)

cat("\nCoarse model's out chance by result, ground balls (should differ, but not give the answer away)\n")
tibble(events = balls$events, bb_type = balls$bb_type, p = probs$p_coarse) |>
  filter(bb_type == "ground_ball") |>
  summarise(n = n(), mean_p = round(mean(p), 3), .by = events) |>
  arrange(-n) |>
  as.data.frame() |>
  print(row.names = FALSE)

importance <- function(booster, name) {
  imp <- xgboost::xgb.importance(model = booster)
  cat("\nMost useful inputs,", name, "(share of gain, last fold's model)\n")
  print(as.data.frame(head(imp[, c("Feature", "Gain")], 12) |> mutate(Gain = round(Gain, 3))), row.names = FALSE)
}
importance(fit_coarse$booster, "coarse")
importance(fit_rich$booster, "rich")
