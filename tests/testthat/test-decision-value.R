test_that("compare_decisions values both choices and their difference", {
  x <- compare_decisions(
    p = 0.6, value_if_strike = -0.07, value_if_ball = 0.16,
    swing_value = -0.04, chase_rate = 0.25, chase_value = -0.08
  )
  take <- 0.6 * -0.07 + 0.4 * 0.16
  green <- 0.6 * -0.04 + 0.4 * (0.25 * -0.08 + 0.75 * 0.16)
  expect_equal(x$take, take)
  expect_equal(x$green_light, green)
  expect_equal(x$difference, green - take)
})

test_that("without chasing, a ball is worth the same either way", {
  x <- compare_decisions(c(0.5, 0.7), -0.07, 0.16, -0.04, chase_rate = 0, chase_value = -0.5)
  expect_equal(x$difference, c(0.5, 0.7) * 0.03)
})

test_that("price_results_by_state averages result values by how often each happens", {
  prices <- tibble::tibble(
    state = rep(c("___ 0", "___ 1"), each = length(swing_results)),
    result = rep(swing_results, 2),
    value = c(-0.1, -0.5, 0.2, 0.4, 0.8, -0.05, -0.3, 0.1, 0.2, NA)
  )
  result <- factor(c("foul_or_miss", "foul_or_miss", "out", "home_run"), levels = swing_results)
  x <- price_results_by_state(result, prices)
  expect_equal(x$value[x$state == "___ 0"], 0.5 * -0.1 + 0.25 * -0.5 + 0.25 * 0.8)
  # A result that never happened in a state counts as a strike there.
  expect_equal(x$value[x$state == "___ 1"], 0.5 * -0.05 + 0.25 * -0.3 + 0.25 * -0.05)
})

test_that("break_even_chase is the chase rate where the two choices come out even", {
  q <- break_even_chase(p = 0.6, gain = 0.02, cost = -0.2)
  x <- compare_decisions(0.6, -0.07, 0.16, -0.07 + 0.02, q, 0.16 - 0.2)
  expect_equal(x$difference, 0)
  # Nothing to gain on strikes: never. Chasing that costs nothing: always.
  expect_equal(break_even_chase(0.6, c(-0.01, 0.02), c(-0.2, 0.01)), c(0, 1))
})
