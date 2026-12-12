# Made-up pitches where only p_strong (a lot, upward) and b_down (a little,
# downward) change the chance of a pitch in the zone.
importance_toy <- function(n, seed) {
  set.seed(seed)
  d <- tibble::tibble(batter = sample(paste0("b", 1:100), n, TRUE),
                      p_strong = stats::rnorm(n), p_noise = stats::rnorm(n), b_down = stats::rnorm(n))
  d$in_strike_zone <- stats::runif(n) < stats::plogis(0.3 + 0.9 * d$p_strong - 0.4 * d$b_down)
  d
}
toy_predict <- function(data) stats::plogis(0.3 + 0.9 * data$p_strong - 0.4 * data$b_down)

test_that("permutation_importance ranks groups by how much shuffling them hurts", {
  d <- importance_toy(5000, 1)
  imp <- permutation_importance(d, toy_predict, list(noise = "p_noise", down = "b_down", strong = "p_strong"),
                                cluster = d$batter, n_repeat = 5, seed = 1, n_boot = 200)
  expect_equal(imp$group, c("strong", "down", "noise"))
  expect_gt(imp$low[1], imp$high[2])
  expect_gt(imp$low[2], 0)
  expect_equal(imp$estimate[3], 0)
})

test_that("permutation_importance shuffles a group's columns together", {
  d <- importance_toy(2000, 1)
  d$a <- d$p_strong
  d$b <- d$p_strong
  # A model that needs the two columns to agree row by row.
  seen <- TRUE
  predict_pair <- function(data) {
    seen <<- seen && all(data$a == data$b)
    toy_predict(data)
  }
  permutation_importance(d, predict_pair, list(pair = c("a", "b")), cluster = d$batter, n_repeat = 2, seed = 1, n_boot = 10)
  expect_true(seen)
})

test_that("trait_range_effect gives the change from a low to a high value of each trait", {
  d <- importance_toy(5000, 1)
  e <- trait_range_effect(d, toy_predict, c("p_strong", "b_down", "p_noise"))
  expect_equal(e$feature, c("p_strong", "b_down", "p_noise"))
  expect_equal(e$low_value[1], unname(stats::quantile(d$p_strong, 0.1)))
  expect_equal(e$high_value[1], unname(stats::quantile(d$p_strong, 0.9)))
  expect_gt(e$points[1], 30)
  expect_lt(e$points[2], -10)
  expect_equal(e$points[3], 0)
})
