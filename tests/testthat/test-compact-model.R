# Made-up pitches: the chance of a pitch in the zone rises with p_strong, a
# little with p_weak, and not at all with p_noise. p_copy nearly repeats
# p_strong, and p_fickle works one way in 2017 and the other way elsewhere.
compact_toy <- function(n = 6000, seed = 1) {
  set.seed(seed)
  d <- tibble::tibble(
    season = sample(2017:2019, n, TRUE), pitcher = sample(paste0("p", 1:200), n, TRUE),
    p_strong = stats::rnorm(n), p_weak = stats::rnorm(n), p_noise = stats::rnorm(n),
    p_fickle = stats::rnorm(n), b_x = stats::rnorm(n)
  )
  d$p_copy <- d$p_strong + stats::rnorm(n, sd = 0.3)
  logit <- 0.3 + 0.8 * d$p_strong + 0.3 * d$p_weak + ifelse(d$season == 2017, 0.25, -0.25) * d$p_fickle
  d$in_strike_zone <- stats::runif(n) < stats::plogis(logit)
  d
}
candidates <- c("p_noise", "p_fickle", "p_weak", "p_copy", "p_strong")

test_that("forward_select adds the forced inputs first, then the most useful", {
  s <- forward_select(compact_toy(), candidates, forced = "b_x", max_size = 3)
  expect_equal(s$feature, c("b_x", "p_strong", "p_weak"))
  expect_equal(s$size, 1:3)
  expect_true(all(diff(s$cv_log_loss) < 0))
})

test_that("forward_select scores each season with a model fit on the others", {
  d <- compact_toy()
  s <- forward_select(d, "p_fickle", forced = "b_x", max_size = 2)
  # Within all the seasons together p_fickle looks useful; on a season the model
  # hasn't seen it mostly points the wrong way.
  expect_gt(s$cv_log_loss[2], s$cv_log_loss[1])
})

test_that("forward_select stops when it runs out of candidates", {
  s <- forward_select(compact_toy(500), c("p_weak", "p_strong"), max_size = 5)
  expect_equal(sort(s$feature), c("p_strong", "p_weak"))
})

test_that("trait_effects gives each input's effect per standard deviation with an interval", {
  e <- trait_effects(compact_toy(), c("p_strong", "p_weak", "p_noise"), cluster = "pitcher", n_boot = 200, seed = 1)
  expect_equal(e$feature, c("p_strong", "p_weak", "p_noise"))
  expect_equal(e$estimate[1], 0.8, tolerance = 0.15)
  expect_gt(e$low[1], 0)
  expect_true(e$low[3] < 0 && e$high[3] > 0)
  # Percentage points of zone chance for one standard deviation more.
  expect_true(e$points[1] > 10 && e$points[1] < 25)
})
