test_that("log_loss scores predictions, and a certain wrong one is heavily penalised", {
  expect_equal(log_loss(c(TRUE, FALSE), c(0.5, 0.5)), log(2))
  expect_lt(log_loss(c(TRUE, FALSE), c(0.9, 0.1)), log_loss(c(TRUE, FALSE), c(0.6, 0.4)))
  expect_gt(log_loss(TRUE, 1e-12), 10)
})

test_that("calibration_table compares predicted and actual by bin", {
  set.seed(3)
  p <- stats::runif(5000)
  actual <- stats::runif(5000) < p
  tab <- calibration_table(actual, p, bins = 5)
  expect_equal(nrow(tab), 5)
  expect_equal(sum(tab$n), 5000)
  expect_lt(max(abs(tab$predicted - tab$actual)), 0.05)
})

test_that("auc is the chance a random positive outranks a random negative", {
  expect_equal(auc(c(TRUE, TRUE, FALSE, FALSE), c(0.9, 0.8, 0.2, 0.1)), 1)
  expect_equal(auc(c(TRUE, TRUE, FALSE, FALSE), c(0.1, 0.2, 0.8, 0.9)), 0)
  # Ties count half.
  expect_equal(auc(c(TRUE, FALSE), c(0.5, 0.5)), 0.5)
  # 3 of the 4 positive-negative pairs are ranked correctly.
  expect_equal(auc(c(TRUE, TRUE, FALSE, FALSE), c(0.9, 0.4, 0.5, 0.1)), 0.75)
})

test_that("auc is NA when only one outcome is present", {
  expect_true(is.na(auc(c(TRUE, TRUE), c(0.2, 0.8))))
})

test_that("calibration_fit gives a slope and intercept of the actual outcomes on the predicted log-odds", {
  set.seed(4)
  p <- stats::runif(20000, 0.05, 0.95)
  actual <- stats::runif(20000) < p
  fit <- calibration_fit(actual, p)
  expect_lt(abs(fit$slope - 1), 0.08)
  expect_lt(abs(fit$intercept), 0.08)
  # Over-confident predictions (too far from 50%) give a slope under 1.
  over <- stats::plogis(2 * stats::qlogis(p))
  expect_lt(calibration_fit(actual, over)$slope, 0.7)
})

# Two models scored on the same pitches: model b is better for batter "x" only.
paired_toy <- function() {
  tibble::tibble(
    batter = rep(c("x", "y", "z", "w"), each = 50),
    loss_a = 0.7,
    loss_b = c(rep(0.6, 50), rep(0.7, 150))
  )
}

test_that("cluster_bootstrap_diff resamples whole clusters, and reports the mean difference", {
  x <- paired_toy()
  res <- cluster_bootstrap_diff(x$loss_a, x$loss_b, x$batter, n_boot = 500, seed = 1)
  expect_equal(res$estimate, 0.025)
  expect_lte(res$low, res$estimate)
  expect_gte(res$high, res$estimate)
  # One batter out of four drives the whole gap, so the interval is wide, and
  # reaches zero in resamples that miss that batter.
  expect_lte(res$low, 0.001)
})

test_that("cluster_bootstrap_diff is tight when every cluster agrees", {
  x <- tibble::tibble(batter = rep(letters[1:8], each = 20), loss_a = 0.70, loss_b = 0.69)
  res <- cluster_bootstrap_diff(x$loss_a, x$loss_b, x$batter, n_boot = 300, seed = 2)
  expect_equal(res$estimate, 0.01)
  expect_equal(res$low, 0.01)
  expect_equal(res$high, 0.01)
})

test_that("cluster_bootstrap_diff is repeatable with a seed", {
  x <- paired_toy()
  a <- cluster_bootstrap_diff(x$loss_a, x$loss_b, x$batter, n_boot = 200, seed = 3)
  b <- cluster_bootstrap_diff(x$loss_a, x$loss_b, x$batter, n_boot = 200, seed = 3)
  expect_equal(a, b)
})

test_that("pitch_log_loss gives each pitch's own loss", {
  expect_equal(pitch_log_loss(c(TRUE, FALSE), c(0.8, 0.8)), c(-log(0.8), -log(0.2)))
  expect_equal(mean(pitch_log_loss(c(TRUE, FALSE), c(0.5, 0.5))), log_loss(c(TRUE, FALSE), c(0.5, 0.5)))
})

test_that("the bootstrap slope recovers a known slope, with a sensible interval", {
  set.seed(3)
  cluster <- rep(1:200, each = 20)
  x <- stats::rnorm(4000)
  y <- 0.5 * x + stats::rnorm(4000) + rep(stats::rnorm(200, 0, 0.3), each = 20)
  s <- cluster_bootstrap_slope(x, y, cluster, n_boot = 300, seed = 1)
  expect_equal(s$estimate, 0.5, tolerance = 0.1)
  expect_true(s$low < s$estimate && s$estimate < s$high)
  expect_lt(s$high - s$low, 0.15)
  expect_equal(s$n_clusters, 200)
})

test_that("with no relationship the slope interval covers zero", {
  set.seed(4)
  cluster <- rep(1:100, each = 10)
  s <- cluster_bootstrap_slope(stats::rnorm(1000), stats::rnorm(1000), cluster, n_boot = 300, seed = 1)
  expect_true(s$low < 0 && s$high > 0)
})

test_that("auc works when positives times negatives passes R's integer limit", {
  actual <- rep(c(TRUE, FALSE), each = 50000)
  expect_equal(auc(actual, c(rep(0.9, 50000), rep(0.1, 50000))), 1)
})
