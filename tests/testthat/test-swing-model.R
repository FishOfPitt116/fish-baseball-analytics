test_that("swing_result labels what a swing produced", {
  description <- c(
    "foul", "foul_tip", "swinging_strike", "swinging_strike_blocked", "hit_into_play",
    "hit_into_play", "hit_into_play", "hit_into_play", "hit_into_play", "hit_into_play",
    "hit_into_play"
  )
  events <- c(
    NA, "strikeout", "strikeout", NA, "single", "double", "triple", "home_run",
    "grounded_into_double_play", "sac_fly", "field_error"
  )
  expect_equal(
    as.character(swing_result(description, events)),
    c(rep("foul_or_miss", 4), "single", "extra_base", "extra_base", "home_run", "out", "out", "out")
  )
  expect_equal(levels(swing_result("foul", NA)), swing_results)
})

test_that("takes, bunts, pitchouts and interference are not swing results", {
  x <- swing_result(
    c("ball", "called_strike", "foul_bunt", "missed_bunt", "bunt_foul_tip", "hit_into_play", "swinging_pitchout", "hit_into_play"),
    c(NA, NA, NA, NA, NA, "sac_bunt", NA, "catcher_interf")
  )
  expect_true(all(is.na(x)))
})

# Made-up run expectancy: 3-0 is worth 0.7 and 3-1 0.6 with bases empty, nobody
# out; a new batter with a runner on first is worth 0.9, and empty 0.5 (0 out)
# or 0.3 (1 out).
price_matrix <- function() {
  grid <- tidyr::expand_grid(state = base_out_states, count = count_states)
  grid$re <- 0.5
  set <- function(state, count, value) grid$re[grid$state == state & grid$count == count] <<- value
  set("___ 0", "3-0", 0.7)
  set("___ 0", "3-1", 0.6)
  set("___ 0", "0-0", 0.5)
  set("___ 1", "0-0", 0.3)
  set("1__ 0", "0-0", 0.9)
  grid
}

test_that("price_swing_results prices each result from what balls in play produced", {
  in_play <- tibble::tibble(
    state_pre = "___ 0", result = c("single", "out", "out", "home_run", "single"),
    state_post = c("1__ 0", "___ 1", "___ 1", "___ 0", "1__ 0"),
    runs = c(0, 0, 0, 1, 0),
    inning_complete = c(TRUE, TRUE, TRUE, TRUE, FALSE)
  )
  p <- price_swing_results(in_play, price_matrix())
  expect_equal(nrow(p), 24 * length(swing_results))
  at <- function(result) p[p$state == "___ 0" & p$result == result, ]
  expect_equal(at("single")$value, 0.9 - 0.7)
  expect_equal(at("single")$pitches, 1L)  # the incomplete inning is left out
  expect_equal(at("out")$value, 0.3 - 0.7)
  expect_equal(at("home_run")$value, 0.5 + 1 - 0.7)
  # A foul or miss is a strike: the count goes to 3-1.
  expect_equal(at("foul_or_miss")$value, 0.6 - 0.7)
  expect_true(is.na(at("extra_base")$value))
})

test_that("a ball in play that ends the inning leaves no more expected runs", {
  in_play <- tibble::tibble(
    state_pre = "___ 2", result = "out", state_post = "3 outs", runs = 0, inning_complete = TRUE
  )
  p <- price_swing_results(in_play, price_matrix())
  expect_equal(p$value[p$state == "___ 2" & p$result == "out"], 0 - 0.5)
})
