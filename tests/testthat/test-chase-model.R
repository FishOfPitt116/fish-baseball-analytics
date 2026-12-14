# Made-up balls: batters with a higher chase ratio swing more, more on 3-1 than
# on 2-0, and 0-2 balls behave the opposite way.
chase_balls <- function(n = 4000, seed = 1) {
  set.seed(seed)
  d <- tibble::tibble(
    season = sample(2017:2020, n, TRUE), batter = sample(1:50, n, TRUE), pitcher = sample(1:20, n, TRUE),
    count_pre = sample(c("2-0", "3-1", "0-2"), n, TRUE), stand = "R", p_throws = sample(c("L", "R"), n, TRUE),
    outs_pre = sample(0:2, n, TRUE), bases_pre = sample(c("___", "1__"), n, TRUE), inning = sample(1:9, n, TRUE),
    score_margin = 0L, n_thruorder_pitcher = 1L, pitcher_home = TRUE
  )
  d$ratio <- c(0.5, 1, 1.5)[d$batter %% 3 + 1]
  for (nm in chase_trait_columns) d[[nm]] <- stats::runif(n, 0.2, 0.4)
  base <- c("2-0" = 0.2, "3-1" = 0.3, "0-2" = 0.3)[d$count_pre]
  rate <- base * ifelse(d$count_pre == "0-2", 2 - d$ratio, d$ratio)
  d$swing <- stats::runif(n) < rate
  d
}

test_that("2-0 and 3-1 count in full and other counts by their group", {
  w <- chase_weights(c("2-0", "3-1", "1-0", "3-2", "0-2", "3-0"), c(earlier = 0.1, full = 0.3, other = 1))
  expect_equal(w, c(1, 1, 0.1, 0.3, 1, 0))
})

test_that("the chase model ranks batters and reads off each count's level", {
  d <- chase_balls()
  fit <- fit_chase_model(d, c(earlier = 0, full = 0, other = 0), lambda = 0.001)
  two <- d[c(1, 1), ]
  two$ratio <- c(0.5, 1.5)
  at20 <- predict_chase_model(fit, two, "2-0")[, 1]
  at31 <- predict_chase_model(fit, two, "3-1")[, 1]
  expect_gt(at20[2], at20[1] + 0.1)
  expect_true(all(at31 > at20))
  # The pitch's own count doesn't matter when reading off a chosen one.
  other <- two
  other$count_pre <- "0-2"
  expect_equal(predict_chase_model(fit, other, "2-0")[, 1], at20)
})

test_that("search_chase_weights leaves out counts that behave differently", {
  d <- chase_balls(8000)
  grid <- expand.grid(earlier = 0, full = 0, other = c(0, 1))
  r <- search_chase_weights(d, grid, cores = 1, lambdas = c(0.01, 0.001))
  expect_equal(r$other, 0)
  expect_true(r$lambda %in% c(0.01, 0.001))
})

test_that("chase_model_data joins traits and treats an unknown batter as average", {
  balls <- tibble::tibble(season = 2021L, batter = c(1L, 2L), pitcher = 9L)
  ratios <- tibble::tibble(batter = 1L, season = 2021L, ratio = 1.4)
  traits <- function(role, ids, names_) {
    d <- tibble::tibble(!!role := ids, season = 2021L)
    for (nm in names_) d[[nm]] <- seq_along(ids) / 10
    d
  }
  d <- chase_model_data(
    balls, ratios, traits("batter", 1:2, sub("^b_", "", grep("^b_", chase_trait_columns, value = TRUE))),
    traits("pitcher", 9L, sub("^p_", "", grep("^p_", chase_trait_columns, value = TRUE)))
  )
  expect_equal(d$ratio, c(1.4, 1))
  expect_equal(d$b_chase_rate, c(0.1, 0.2))
  expect_true(all(chase_trait_columns %in% names(d)))
})
