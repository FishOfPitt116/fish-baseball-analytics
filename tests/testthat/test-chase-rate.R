# One batter's balls and chases by season and count group.
chase_toy <- tibble::tibble(
  batter = c("x", "x", "x", "y"), season = c(2020L, 2020L, 2021L, 2021L),
  group = c("hitter", "full", "hitter", "hitter"),
  balls = c(100, 100, 100, 50), chases = c(40, 60, 30, 10),
  expected = c(20, 50, 25, 10)  # what a league-average batter would have chased
)

test_that("chase_ratio is a batter's chases over the league's, from earlier seasons", {
  r <- chase_ratio(chase_toy, 2022, c(hitter = 1, full = 0), k = 0)
  expect_equal(r$ratio[r$batter == "x"], 70 / 45)
  expect_equal(r$ratio[r$batter == "y"], 1)
  # Only earlier seasons count.
  expect_equal(chase_ratio(chase_toy, 2021, c(hitter = 1, full = 0), k = 0)$ratio, 40 / 20)
})

test_that("other counts join with their weight, and few chances pull toward average", {
  r <- chase_ratio(chase_toy, 2022, c(hitter = 1, full = 0.5), k = 0)
  expect_equal(r$ratio[r$batter == "x"], (70 + 30) / (45 + 25))
  r <- chase_ratio(chase_toy, 2022, c(hitter = 1, full = 0), k = 45)
  expect_equal(r$ratio[r$batter == "x"], (70 + 45) / (45 + 45))
})
