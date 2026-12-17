# Made-up swings: a quality score q drives how often swings are hits, every count
# has its own base rate, and 3-0 swingers are mostly good hitters.
adjust_toy <- function(n = 20000, seed = 2) {
  set.seed(seed)
  count <- sample(c("3-0", "2-0", "0-0", "3-2"), n, TRUE, c(0.1, 0.3, 0.4, 0.2))
  q <- stats::rnorm(n, ifelse(count == "3-0", 0.5, 0))
  base <- c("3-0" = -1.2, "2-0" = -1.0, "0-0" = -0.6, "3-2" = -1.5)[count]
  hit <- stats::runif(n) < stats::plogis(base + 0.6 * q)
  hr <- hit & stats::runif(n) < stats::plogis(-2.5 + 0.8 * q)
  result <- ifelse(hr, "home_run", ifelse(hit, "single", ifelse(stats::runif(n) < 0.6, "foul_or_miss", "out")))
  list(
    swings = tibble::tibble(count_pre = count, result = factor(result, levels = swing_results)),
    quality = q
  )
}
toy_prices <- tibble::tibble(
  state = rep(c("___ 0", "1__ 1"), each = 5), result = rep(swing_results, 2),
  value = c(-0.07, -0.45, 0.15, 0.4, 0.77, -0.04, -0.3, 0.11, 0.35, 0.7)
)

test_that("the average 3-0 swinger gets no adjustment", {
  d <- adjust_toy()
  m <- fit_swing_adjustment(d$swings, d$quality)
  at_center <- predict_swing_adjustment(m, m$center)
  league <- as.numeric(table(d$swings$result[d$swings$count_pre == "3-0"])[swing_results]) / sum(d$swings$count_pre == "3-0")
  expect_equal(as.numeric(at_center[1, ]), league, tolerance = 1e-6)
})

test_that("chances sum to one, in the five results' order", {
  d <- adjust_toy()
  m <- fit_swing_adjustment(d$swings, d$quality)
  p <- predict_swing_adjustment(m, c(-3, 0, 3))
  expect_equal(colnames(p), swing_results)
  expect_equal(unname(rowSums(p)), rep(1, 3), tolerance = 1e-9)
})

test_that("weaker hitters swing worse in every state, stronger ones better", {
  d <- adjust_toy()
  m <- fit_swing_adjustment(d$swings, d$quality)
  p <- predict_swing_adjustment(m, c(-2, 0, 2))
  for (state in c("___ 0", "1__ 1")) {
    s <- adjusted_S(p, rep(state, 3), toy_prices)
    expect_true(s[1] < s[2] && s[2] < s[3])
  }
})

test_that("other counts' base rates don't change the 3-0 baseline", {
  d <- adjust_toy()
  m1 <- fit_swing_adjustment(d$swings, d$quality)
  other <- d$swings$count_pre != "3-0"
  shifted <- d$swings
  shifted$result[other] <- sample(shifted$result[other])  # break the quality link and base rates elsewhere
  m2 <- fit_swing_adjustment(shifted, d$quality)
  a <- predict_swing_adjustment(m1, m1$center)
  b <- predict_swing_adjustment(m2, m2$center)
  expect_equal(unname(a[1, ]), unname(b[1, ]), tolerance = 0.02)
})

test_that("the effect of quality is learned from the other counts when 3-0 has few swings", {
  d <- adjust_toy(n = 40000)
  keep <- d$swings$count_pre != "3-0" | seq_len(nrow(d$swings)) %% 20 == 0
  m <- fit_swing_adjustment(d$swings[keep, ], d$quality[keep])
  p <- predict_swing_adjustment(m, c(-2, 2))
  expect_gt(p[2, "home_run"], p[1, "home_run"])
  expect_lt(p[2, "out"] + p[2, "foul_or_miss"], p[1, "out"] + p[1, "foul_or_miss"])
})

test_that("a model with no 3-0 swings is refused", {
  d <- adjust_toy()
  keep <- d$swings$count_pre != "3-0"
  expect_error(fit_swing_adjustment(d$swings[keep, ], d$quality[keep]), "3-0")
})
