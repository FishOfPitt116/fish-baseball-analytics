# Made-up swings: batters with more power homer more; contact hitters miss less.
# "1-0" swings behave like 3-0 ones; "3-2" swings behave the opposite way.
swing_toy <- function(n_30 = 300, n_other = 1500, seed = 1) {
  set.seed(seed)
  make <- function(n, count, flip) {
    d <- tibble::tibble(
      season = sample(2017:2021, n, TRUE), batter = sample(paste0("b", 1:40), n, TRUE), count_pre = count,
      stand = "R", p_throws = sample(c("L", "R"), n, TRUE), outs_pre = sample(0:2, n, TRUE),
      bases_pre = sample(c("___", "1__"), n, TRUE), inning = sample(1:9, n, TRUE), score_margin = 0L,
      n_thruorder_pitcher = 1L, pitcher_home = TRUE, game_pk = seq_len(n), at_bat_number = 1L, pitch_number = 1L
    )
    d$b_contact_rate <- stats::runif(n, 0.6, 0.9)
    for (nm in c("b_contact_quality", "b_hard_hit_rate", "p_whiff_rate", "p_contact_quality", "p_home_run_rate", "p_hard_hit_rate")) {
      d[[nm]] <- stats::runif(n, 0.2, 0.4)
    }
    d$b_home_run_rate <- stats::runif(n, 0, 0.1)
    hr <- if (flip) 0.1 - d$b_home_run_rate else d$b_home_run_rate
    miss <- stats::runif(n) > d$b_contact_rate - 0.2
    homer <- stats::runif(n) < hr * 6
    other <- sample(c("out", "single", "extra_base"), n, TRUE, c(0.7, 0.2, 0.1))
    d$result <- factor(ifelse(miss, "foul_or_miss", ifelse(homer, "home_run", other)), levels = swing_results)
    d$value <- c(-0.07, -0.45, 0.15, 0.4, 0.77)[as.integer(d$result)]
    d$gain <- d$value - (-0.07)
    d
  }
  dplyr::bind_rows(make(n_30, "3-0", FALSE), make(n_other, "1-0", FALSE), make(n_other, "3-2", TRUE))
}

test_that("other counts are weighted by their group and 3-0 always counts in full", {
  w <- swing_weights(c("3-0", "3-1", "2-0", "2-1", "1-0", "0-0", "3-2", "0-1"), c(hitter = 0.3, earlier = 0.1, full = 0))
  expect_equal(w, c(1, 0.3, 0.3, 0.1, 0.1, 0.1, 0, 0))
})

test_that("swing inputs mark the count, so predictions can be read off at 3-0", {
  x <- swing_inputs(swing_toy(20, 20))
  expect_equal(nrow(x), 60)
  expect_equal(sum(x[, "count_1-0"]), 20)
  expect_true(all(c("b_home_run_rate", "p_whiff_rate", "same_hand", "on1", "outs") %in% colnames(x)))
})

test_that("the outcome model gives each result a chance that adds to one, and finds power", {
  d <- swing_toy()
  fit <- fit_swing_model(d, "outcome", c(hitter = 0, earlier = 1, full = 0), c(binary = 0.001, multi = 0.001))
  two <- d[c(1, 1), ]
  two$b_home_run_rate <- c(0.01, 0.09)
  p <- predict_swing_model(fit, two)
  expect_equal(colnames(p), swing_results)
  expect_equal(unname(rowSums(p)), c(1, 1))
  expect_gt(p[2, "home_run"], p[1, "home_run"] + 0.1)
  # The count only shifts the level: a 1-0 row is read off at 3-0.
  other <- two
  other$count_pre <- "1-0"
  expect_equal(predict_swing_model(fit, other), p)
})

test_that("the direct model predicts the gain over a foul or miss", {
  d <- swing_toy()
  fit <- fit_swing_model(d, "direct", c(hitter = 0, earlier = 1, full = 0), c(gain = 0.001))
  two <- d[c(1, 1), ]
  two$b_home_run_rate <- c(0.01, 0.09)
  g <- predict_swing_model(fit, two)
  expect_gt(g[2], g[1])
})

test_that("choose_swing_weights takes the least weight that is about as good as the best", {
  grid <- data.frame(hitter = c(0, 1, 1), earlier = c(0, 0, 1), full = 0)
  set.seed(3)
  base <- stats::runif(500)
  noise <- stats::rnorm(500, 0, 0.1)
  # The third is best, the second only slightly worse (within noise), the first far worse.
  losses <- cbind(base + 0.5, base + noise - mean(noise) + 0.001, base)
  expect_equal(choose_swing_weights(losses, grid), 2)
  losses[, 2] <- base + 0.2
  expect_equal(choose_swing_weights(losses, grid), 3)
})

test_that("rolling_swing_test helps itself to counts that agree and not to ones that don't", {
  d <- swing_toy()
  grid <- expand.grid(hitter = 0, earlier = c(0, 1), full = c(0, 1))
  # glmnet warns about the made-up data's rare results.
  withr::local_options(warn = -1)
  r <- rolling_swing_test(d, "outcome", 2021, grid, cores = 1)
  expect_setequal(r$predictions$version, c("3-0 only", "plus earlier", "plus full", "learned"))
  learned <- r$choices[r$choices$version == "learned", ]
  expect_equal(c(learned$earlier, learned$full), c(1, 0))
  test <- d[d$season == 2021 & d$count_pre == "3-0", ]
  expect_equal(nrow(r$predictions), 4 * nrow(test))
  # Changing the test season's results can't change what is predicted for it.
  changed <- d
  changed$result[changed$season == 2021] <- factor("out", levels = swing_results)
  expect_equal(rolling_swing_test(changed, "outcome", 2021, grid, cores = 1)$predictions[swing_results],
               r$predictions[swing_results])
})

test_that("swing_model_data adds each player's traits and the gain over a strike", {
  swings <- tibble::tibble(season = 2021L, batter = c(1L, 2L), pitcher = 9L, state_pre = "___ 0", value = c(0.77, -0.07))
  traits <- function(role, ids) {
    d <- tibble::tibble(!!role := ids, season = 2021L, n_prior = 100, has_history = TRUE)
    for (nm in names(swing_characteristics(role))) d[[nm]] <- seq_along(ids) / 10
    d
  }
  prices <- tibble::tibble(state = "___ 0", result = "foul_or_miss", value = -0.07)
  d <- swing_model_data(swings, traits("batter", 1L), traits("pitcher", 9L), prices)
  expect_equal(d$gain, c(0.84, 0))
  expect_equal(d$p_whiff_rate, c(0.1, 0.1))
  # A batter without traits gets the season's average.
  expect_equal(d$b_home_run_rate, c(0.1, 0.1))
  expect_true(all(swing_trait_columns %in% names(d)))
})
