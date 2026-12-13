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
