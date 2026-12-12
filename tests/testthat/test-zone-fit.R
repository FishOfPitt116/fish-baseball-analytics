# Made-up pitches with every column the zone model reads. The chance of a pitch
# in the zone rises with the pitcher's zone rate, falls with the batter's chase
# rate, is higher at 3-0 and lower at 0-2, and has a pitcher-specific shift that
# the characteristics don't explain (pitcher "hi" +1, "lo" -1).
fit_toy <- function(n = 6000, seed = 1, seasons = 2018:2020) {
  set.seed(seed)
  count_pre <- sample(c("0-0", "1-0", "0-2", "3-0", "3-1"), n, TRUE)
  pitcher <- sample(c("hi", "lo", "p3", "p4", "p5", "rare"), n, TRUE, prob = c(0.25, 0.25, 0.2, 0.15, 0.1, 0.05))
  d <- tibble::tibble(
    season = sample(seasons, n, TRUE),
    pitcher = pitcher,
    batter = sample(paste0("b", 1:8), n, TRUE),
    count_pre = count_pre,
    balls = as.integer(substr(count_pre, 1, 1)),
    strikes = as.integer(substr(count_pre, 3, 3)),
    bases_pre = sample(c("___", "1__", "_2_", "123"), n, TRUE),
    outs_pre = sample(0:2, n, TRUE),
    score_margin = sample(-3:3, n, TRUE),
    inning = sample(1:9, n, TRUE),
    n_thruorder_pitcher = sample(c(1:3, NA), n, TRUE),
    pitcher_home = sample(c(TRUE, FALSE), n, TRUE),
    stand = sample(c("L", "R"), n, TRUE),
    p_throws = sample(c("L", "R"), n, TRUE)
  )
  for (nm in characteristic_names("pitcher")) d[[paste0("p_", nm)]] <- stats::runif(n, 0.3, 0.7)
  for (nm in characteristic_names("batter")) d[[paste0("b_", nm)]] <- stats::runif(n, 0.3, 0.7)
  d$p_has_history <- TRUE
  d$b_has_history <- TRUE
  shift <- c(hi = 1, lo = -1)[d$pitcher]
  shift[is.na(shift)] <- 0
  count_effect <- c("3-0" = 0.8, "0-2" = -0.9)[d$count_pre]
  count_effect[is.na(count_effect)] <- 0
  logit <- -0.1 + 6 * (d$p_zone_rate - 0.5) - 5 * (d$b_chase_rate - 0.5) + count_effect + shift
  d$in_strike_zone <- stats::runif(n) < stats::plogis(logit)
  d
}

zone_groups <- c("count", "situation", "hand", "pitcher", "batter")

test_that("zone_model_data joins each season's characteristics and drops pitches without them", {
  pitches <- tibble::tibble(
    season = c(2017L, 2018L, 2018L), pitcher = c("a", "a", "b"), batter = c("x", "x", "x"),
    in_strike_zone = TRUE
  )
  pc <- tibble::tibble(pitcher = "a", season = 2018L, n_prior = 50, has_history = TRUE, zone_rate = 0.55, velocity = 93)
  bc <- tibble::tibble(batter = "x", season = c(2017L, 2018L), n_prior = c(0, 80), has_history = c(FALSE, TRUE), chase_rate = c(0.3, 0.32))
  d <- zone_model_data(pitches, pc, bc)
  # 2017 has no pitcher characteristics, and pitcher b has none in 2018.
  expect_equal(nrow(d), 1)
  expect_equal(d$p_zone_rate, 0.55)
  expect_equal(d$p_velocity, 93)
  expect_equal(d$b_chase_rate, 0.32)
  expect_true(d$p_has_history)
  expect_true(d$b_has_history)
})

test_that("zone_features builds only the groups asked for", {
  d <- fit_toy(200)
  f <- zone_features(d, c("count", "pitcher"))
  expect_true(all(c("count_3_0", "count_0_2", "p_zone_rate", "p_has_history") %in% colnames(f$x)))
  expect_false(any(grepl("^(b_|stand|outs)", colnames(f$x))))
  f2 <- zone_features(d, c("situation", "hand", "batter"))
  expect_true(all(c("outs_pre", "on1", "on2", "on3", "score_margin_c", "inning_c", "thru_order_c", "pitcher_home") %in% colnames(f2$x)))
  expect_true(all(c("stand_r", "throws_r", "b_chase_rate") %in% colnames(f2$x)))
  expect_false("count_3_0" %in% colnames(f2$x))
  expect_equal(nrow(f$x), 200)
})

test_that("zone_features one-hots the count with 0-0 as the reference", {
  d <- fit_toy(300)
  x <- zone_features(d, "count")$x
  expect_false("count_0_0" %in% colnames(x))
  expect_equal(as.numeric(x[, "count_3_0"]), as.numeric(d$count_pre == "3-0"))
  expect_equal(unname(rowSums(x)), as.numeric(d$count_pre != "0-0"))
})

test_that("zone_features standardises with the training data's means, and reuses them on new data", {
  train <- fit_toy(500, seed = 1)
  f <- zone_features(train, c("pitcher", "situation"))
  expect_equal(unname(colMeans(f$x[, "p_zone_rate", drop = FALSE])), 0, tolerance = 1e-8)
  expect_equal(stats::sd(f$x[, "p_zone_rate"]), 1, tolerance = 1e-8)
  # 0/1 columns are left alone.
  expect_true(all(f$x[, "on1"] %in% c(0, 1)))
  # New data with a different spread is scaled by the TRAINING numbers.
  new <- train[1:50, ]
  new$p_zone_rate <- 0.9
  g <- zone_features(new, c("pitcher", "situation"), scaling = f$scaling)
  mu <- mean(train$p_zone_rate)
  sdv <- stats::sd(train$p_zone_rate)
  expect_equal(unname(g$x[1, "p_zone_rate"]), (0.9 - mu) / sdv, tolerance = 1e-8)
})

test_that("zone_features clips extremes and fills a missing value with the mean", {
  d <- fit_toy(100)
  d$score_margin[1] <- 30
  d$inning[2] <- 14
  d$n_thruorder_pitcher[3] <- NA
  d$p_walk_rate[4] <- NA
  f <- zone_features(d, c("situation", "pitcher"))
  expect_false(anyNA(f$x))
  # A margin of 30 is treated as 5, and an inning of 14 as 10: the same as the clipped values.
  d2 <- d
  d2$score_margin[1] <- 5
  d2$inning[2] <- 10
  expect_equal(zone_features(d2, "situation")$x, zone_features(d, "situation")$x)
  # A missing characteristic becomes the training mean, which is 0 once standardised.
  expect_equal(unname(f$x[4, "p_walk_rate"]), 0, tolerance = 1e-8)
})

models <- c("xgboost", "bam", "glmnet", "logistic")

test_that("every model type learns the pitcher's zone rate and the count", {
  train <- fit_toy(6000, seed = 1)
  test <- fit_toy(2000, seed = 2)
  valid <- fit_toy(1500, seed = 3)
  for (m in models) {
    fit <- fit_zone_model(train, m, zone_groups, valid = valid, nthreads = 2)
    p <- predict_zone(fit, test)
    info <- paste("model:", m)
    expect_length(p, nrow(test))
    expect_false(anyNA(p), info = info)
    expect_true(all(p > 0 & p < 1), info = info)
    # A better pitcher means more strikes.
    hi <- test; hi$p_zone_rate <- 0.65
    lo <- test; lo$p_zone_rate <- 0.35
    expect_gt(mean(predict_zone(fit, hi)), mean(predict_zone(fit, lo)) + 0.1, label = info)
    # Plugging in a count changes the prediction the right way.
    expect_gt(mean(predict_zone(fit, test, count = "3-0")), mean(predict_zone(fit, test, count = "0-2")) + 0.1, label = info)
    # And it beats a constant on data it hasn't seen.
    base <- mean(train$in_strike_zone)
    expect_lt(log_loss(test$in_strike_zone, p), log_loss(test$in_strike_zone, rep(base, nrow(test))), label = info)
  }
})

test_that("predict_zone with a count equals predicting on data whose count was set", {
  train <- fit_toy(4000, seed = 1)
  test <- fit_toy(500, seed = 2)
  fit <- fit_zone_model(train, "logistic", zone_groups)
  set <- test
  set$count_pre <- "3-0"
  set$balls <- 3L
  set$strikes <- 0L
  expect_equal(predict_zone(fit, test, count = "3-0"), predict_zone(fit, set))
})

test_that("with identity effects, models pick up a pitcher shift the characteristics don't explain", {
  train <- fit_toy(8000, seed = 1)
  valid <- fit_toy(2000, seed = 3)
  newd <- fit_toy(1000, seed = 2)
  hi <- newd; hi$pitcher <- "hi"
  lo <- newd; lo$pitcher <- "lo"
  for (m in c("bam", "glmnet", "xgboost")) {
    with_id <- fit_zone_model(train, m, zone_groups, id = TRUE, valid = valid, nthreads = 2)
    without <- fit_zone_model(train, m, zone_groups, id = FALSE, valid = valid, nthreads = 2)
    gap_with <- mean(predict_zone(with_id, hi)) - mean(predict_zone(with_id, lo))
    gap_without <- mean(predict_zone(without, hi)) - mean(predict_zone(without, lo))
    expect_gt(gap_with, 0.25, label = paste(m, "with identity"))
    expect_gt(gap_with, gap_without + 0.1, label = paste(m, "vs. without"))
  }
})

test_that("pitchers and batters the model hasn't seen are predicted, as the average", {
  train <- fit_toy(5000, seed = 1)
  valid <- fit_toy(1500, seed = 3)
  newd <- fit_toy(300, seed = 2)
  newd$pitcher <- "never_seen"
  newd$batter[1:10] <- NA
  for (m in c("bam", "glmnet", "xgboost")) {
    fit <- fit_zone_model(train, m, zone_groups, id = TRUE, valid = valid, nthreads = 2)
    p <- predict_zone(fit, newd)
    expect_false(anyNA(p), label = m)
  }
})

test_that("pitchers with few pitches are pooled into an 'other' level", {
  train <- fit_toy(6000, seed = 1)
  fit <- fit_zone_model(train, "bam", zone_groups, id = TRUE, min_pitches = 500, nthreads = 2)
  expect_false("rare" %in% fit$known$pitcher)
  expect_true(all(c("hi", "lo") %in% fit$known$pitcher))
})

test_that("a deviation term lets a player act differently at 3-0 than elsewhere", {
  set.seed(5)
  train <- fit_toy(20000, seed = 4)
  # Pitcher p3 nibbles at 3-0 only.
  idx <- train$pitcher == "p3" & train$count_pre == "3-0"
  train$in_strike_zone[idx] <- stats::runif(sum(idx)) < 0.15
  at_30 <- fit_toy(1000, seed = 6)
  at_30$pitcher <- "p3"
  at_00 <- at_30
  ref <- at_30
  ref$pitcher <- "p4"
  with_dev <- fit_zone_model(train, "bam", zone_groups, id = TRUE, deviation_3_0 = TRUE, nthreads = 2)
  without <- fit_zone_model(train, "bam", zone_groups, id = TRUE, deviation_3_0 = FALSE, nthreads = 2)
  gap <- function(fit) mean(predict_zone(fit, at_30, count = "3-0")) - mean(predict_zone(fit, ref, count = "3-0"))
  expect_lt(gap(with_dev), gap(without) - 0.1)
})

test_that("the logistic model uses only the features it's told to keep, besides the count", {
  train <- fit_toy(3000, seed = 1)
  fit <- fit_zone_model(train, "logistic", zone_groups, keep = c("p_zone_rate", "b_chase_rate"))
  expect_equal(sort(setdiff(fit$features, grep("^count_", fit$features, value = TRUE))), c("b_chase_rate", "p_zone_rate"))
})

test_that("top_features ranks the features the model leans on", {
  train <- fit_toy(8000, seed = 1)
  valid <- fit_toy(2000, seed = 3)
  fit <- fit_zone_model(train, "xgboost", zone_groups, valid = valid, nthreads = 2)
  top <- top_features(fit, 3)
  expect_length(top, 3)
  expect_true("p_zone_rate" %in% top)
  expect_false(any(grepl("^count_", top)))
  expect_error(top_features(fit_zone_model(train, "logistic", zone_groups), 3), "xgboost")
})

test_that("xgboost uses its best round, not every round it trained", {
  train <- fit_toy(3000, seed = 1)
  valid <- fit_toy(1500, seed = 3)
  fit <- fit_zone_model(train, "xgboost", zone_groups, valid = valid, nthreads = 2, params = list(eta = 0.5, max_depth = 6), nrounds = 300)
  expect_lt(fit$best_round, 300)
  expect_gte(fit$best_round, 1)
})

test_that("season_loo_rate leaves a player's own season out", {
  d <- tibble::tibble(
    id = c(rep("a", 4), rep("b", 2)), season = c(1, 1, 2, 2, 1, 1),
    y = c(TRUE, TRUE, FALSE, FALSE, TRUE, FALSE)
  )
  r <- season_loo_rate(d$id, d$season, d$y, k = 0)
  # a's rows in season 1 see only season 2 (rate 0), and the reverse.
  expect_equal(r[1:2], c(0, 0))
  expect_equal(r[3:4], c(1, 1))
  # b has only one season, so there is nothing left once it is left out: the overall rate.
  expect_equal(r[5:6], rep(mean(d$y), 2))
})

test_that("season_loo_rate shrinks toward the overall rate", {
  d <- tibble::tibble(id = c("a", "a", "b"), season = c(1, 2, 1), y = c(TRUE, FALSE, TRUE))
  r0 <- season_loo_rate(d$id, d$season, d$y, k = 0)
  r10 <- season_loo_rate(d$id, d$season, d$y, k = 10)
  overall <- mean(d$y)
  expect_equal(r0[1], 0)
  expect_gt(r10[1], r0[1])
  expect_lt(r10[1], overall)
})

test_that("asking for identity effects when nobody has enough pitches is a clear error", {
  train <- fit_toy(1000, seed = 1)
  expect_error(
    fit_zone_model(train, "bam", zone_groups, id = TRUE, min_pitches = 5000),
    "min_pitches"
  )
  # The characteristics-only fit doesn't need any player to have a level.
  expect_no_error(fit_zone_model(train, "bam", zone_groups, id = FALSE, min_pitches = 5000))
})

# A pitcher's zone rate matters the opposite way at 3-0 from every other count.
flip_toy <- function(n, seed) {
  d <- fit_toy(n, seed)
  slope <- ifelse(d$count_pre == "3-0", -6, 6)
  d$in_strike_zone <- stats::runif(n) < stats::plogis(slope * (d$p_zone_rate - 0.5))
  d
}

# Predicted chance for a high-zone-rate pitcher minus a low one, at `count`.
zone_rate_effect <- function(fit, count) {
  d <- flip_toy(2, 9)
  d[, grep("^[pb]_", names(d))] <- 0.5
  d[2, ] <- d[1, ]
  d$p_zone_rate <- c(0.65, 0.35)
  diff(rev(predict_zone(fit, d, count = count)))
}

test_that("count interactions let a trait's effect differ at 3-0", {
  train <- flip_toy(20000, 1)
  valid <- flip_toy(4000, 2)
  for (model in c("glmnet", "logistic")) {
    shared <- fit_zone_model(train, model, zone_groups, valid = valid)
    expect_gt(zone_rate_effect(shared, "3-0"), 0)
    for (kind in c("3-0", "balls_strikes")) {
      fit <- fit_zone_model(train, model, zone_groups, valid = valid, count_interactions = kind)
      expect_lt(zone_rate_effect(fit, "3-0"), zone_rate_effect(shared, "3-0") - 0.1)
      expect_gt(zone_rate_effect(fit, "0-0"), 0)
    }
    fit <- fit_zone_model(train, model, zone_groups, valid = valid, count_interactions = "3-0")
    expect_lt(zone_rate_effect(fit, "3-0"), 0)
  }
})

test_that("count interactions are only for the regressions, with the count as an input", {
  train <- flip_toy(500, 1)
  expect_error(fit_zone_model(train, "xgboost", zone_groups, count_interactions = "3-0"), "glmnet or logistic")
  expect_error(fit_zone_model(train, "logistic", c("pitcher", "hand"), count_interactions = "3-0"), "count")
})

# Reading the pitch files doesn't keep a row order, and boosted trees sample
# rows, so the order must not change the model.
test_that("fit_zone_model gives the same model whatever order the pitches arrive in", {
  train <- fit_toy(3000, 1)
  train$game_pk <- rep(1:100, each = 30)
  train$at_bat_number <- rep(rep(1:10, each = 3), 100)
  train$pitch_number <- rep(1:3, 1000)
  test <- fit_toy(200, 2)
  shuffled <- train[sample(nrow(train)), ]
  predictions <- lapply(list(train, shuffled), function(d) {
    set.seed(7)
    predict_zone(fit_zone_model(d, "xgboost", zone_groups, nthreads = 2, nrounds = 20), test)
  })
  expect_identical(predictions[[1]], predictions[[2]])
})

test_that("predict_zone uses the trees up to the best round and no further", {
  train <- fit_toy(3000, 1)
  valid <- fit_toy(1000, 2)
  set.seed(7)
  fit <- fit_zone_model(train, "xgboost", zone_groups, valid = valid, nthreads = 2, params = list(eta = 0.3))
  logged <- attributes(fit$booster)$evaluation_log$valid_logloss
  expect_lt(fit$best_round, length(logged))
  expect_equal(log_loss(valid$in_strike_zone, predict_zone(fit, valid)), min(logged), tolerance = 1e-6)
})
