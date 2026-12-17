# Made-up swings: hitters with better contact and power produce more hits.
quality_toy <- function(n = 4000, seed = 1) {
  set.seed(seed)
  d <- tibble::tibble(
    count_pre = sample(c("3-0", "2-0", "0-0"), n, TRUE),
    b_contact_rate = stats::runif(n, 0.6, 0.9),
    b_contact_quality = stats::runif(n, 0.25, 0.4),
    b_home_run_rate = stats::runif(n, 0, 0.1),
    b_hard_hit_rate = stats::runif(n, 0.3, 0.5),
    b_was_pitcher = as.numeric(stats::runif(n) < 0.1)
  )
  strength <- scale(d$b_contact_quality + d$b_home_run_rate)[, 1] - 1.5 * d$b_was_pitcher
  hit <- stats::runif(n) < stats::plogis(-1 + 0.8 * strength)
  d$result <- factor(ifelse(hit, "single", "out"), levels = swing_results)
  d
}
toy_values <- c(foul_or_miss = -0.07, out = -0.45, single = 0.15, extra_base = 0.4, home_run = 0.77)

test_that("a better hitter scores higher", {
  d <- quality_toy()
  m <- fit_hitter_quality(d, toy_values)
  weak <- tibble::tibble(b_contact_rate = 0.65, b_contact_quality = 0.26, b_home_run_rate = 0.01, b_hard_hit_rate = 0.32, b_was_pitcher = 0)
  strong <- tibble::tibble(b_contact_rate = 0.85, b_contact_quality = 0.39, b_home_run_rate = 0.09, b_hard_hit_rate = 0.48, b_was_pitcher = 0)
  expect_gt(hitter_quality(m, strong), hitter_quality(m, weak))
})

test_that("a hitter who used to be a pitcher scores lower, with the same traits", {
  d <- quality_toy()
  m <- fit_hitter_quality(d, toy_values)
  same <- tibble::tibble(b_contact_rate = 0.75, b_contact_quality = 0.33, b_home_run_rate = 0.05, b_hard_hit_rate = 0.4)
  expect_lt(hitter_quality(m, dplyr::mutate(same, b_was_pitcher = 1)), hitter_quality(m, dplyr::mutate(same, b_was_pitcher = 0)))
})

test_that("one score per row, and it is in runs, between the worst and best result", {
  d <- quality_toy()
  m <- fit_hitter_quality(d, toy_values)
  s <- hitter_quality(m, d)
  expect_length(s, nrow(d))
  expect_false(anyNA(s))
  expect_true(all(s > min(toy_values) & s < max(toy_values)))
})

test_that("missing traits are refused rather than scored", {
  d <- quality_toy()
  m <- fit_hitter_quality(d, toy_values)
  d$b_contact_rate[1] <- NA
  expect_error(hitter_quality(m, d), "missing")
})

test_that("a result with no value is refused", {
  d <- quality_toy()
  expect_error(fit_hitter_quality(d, toy_values[-1]), "values")
})
