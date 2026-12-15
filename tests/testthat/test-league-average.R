test_that("player spread finds no difference between identical players", {
  value <- rep(c(1, 0), 200)
  player <- rep(c("a", "b", "c", "d"), each = 100)
  out <- player_spread(value, player, min_n = 50)
  expect_equal(out$sd, 0)
  expect_equal(out$mean, 0.5)
  expect_equal(out$players, 4L)
})

test_that("player spread takes the luck of small samples out", {
  # Two players at 20% and 40% of 100 pitches each.
  value <- c(rep(c(1, 0), c(20, 80)), rep(c(1, 0), c(40, 60)))
  player <- rep(c("a", "b"), each = 100)
  out <- player_spread(value, player, min_n = 50)
  within <- (20 * 80 / 100 + 40 * 60 / 100) / 198
  expect_equal(out$sd, sqrt(var(c(0.2, 0.4)) - within / 100))
  expect_lt(out$sd, sd(c(0.2, 0.4)))
})

test_that("players with too few pitches don't count toward the spread", {
  value <- c(rep(c(1, 0), c(20, 80)), rep(c(1, 0), c(40, 60)), 1, 1)
  player <- c(rep(c("a", "b"), each = 100), "c", "c")
  out <- player_spread(value, player, min_n = 50)
  expect_equal(out$players, 2L)
})

test_that("each player's value spreads as much as players really differ", {
  value <- c(rep(c(1, 0), c(20, 80)), rep(c(1, 0), c(30, 70)), rep(c(1, 0), c(45, 55)))
  player <- rep(c("a", "b", "c"), each = 100)
  out <- player_values(value, player, min_n = 50)
  spread <- player_spread(value, player, min_n = 50)
  expect_length(out, 3)
  expect_equal(sd(out), spread$sd)
  expect_equal(mean(out), spread$mean)
  expect_equal(order(out), 1:3)
})

test_that("identical players all get the league average", {
  value <- rep(c(1, 0), 200)
  player <- rep(c("a", "b", "c", "d"), each = 100)
  expect_equal(unname(player_values(value, player, min_n = 50)), rep(0.5, 4))
})

test_that("a small sample is pulled toward the league more than a large one", {
  # a and b both average 80%, a over far fewer pitches; c and d average 20%.
  value <- c(rep(c(1, 0), c(48, 12)), rep(c(1, 0), c(800, 200)), rep(c(1, 0), c(40, 160)), rep(c(1, 0), c(60, 240)))
  player <- rep(c("a", "b", "c", "d"), c(60, 1000, 200, 300))
  out <- player_values(value, player, min_n = 50)
  expect_lt(out[["a"]], out[["b"]])
})
