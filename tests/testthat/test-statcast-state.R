# A made-up game in Statcast's layout (no real Statcast data in this repo).
# Each plate appearance is a vector of descriptions; the count, runners, outs
# and score are given for its first pitch, and the count advances within it.
pa <- function(ab, half, desc, outs, on1 = NA, on2 = NA, on3 = NA, score, post_score = score,
               event = NA, inning = 1L, game = 1L, home_final = 0L, away_final = 0L) {
  n <- length(desc)
  balls <- strikes <- integer(n)
  for (i in seq_len(n)[-1]) {
    d <- desc[i - 1]
    balls[i] <- balls[i - 1] + (d %in% c("ball", "automatic_ball"))
    strikes[i] <- strikes[i - 1] + (d %in% c("called_strike", "swinging_strike") | (d == "foul" & strikes[i - 1] < 2))
  }
  tibble::tibble(
    game_pk = game, game_year = 2023L, inning = inning, inning_topbot = half,
    at_bat_number = ab, pitch_number = seq_len(n), balls = balls, strikes = strikes,
    outs_when_up = outs, on_1b = on1, on_2b = on2, on_3b = on3,
    bat_score = score, post_bat_score = c(rep(score, n - 1), post_score),
    post_home_score = home_final, post_away_score = away_final,
    description = desc, events = c(rep(NA, n - 1), event)
  )
}

# Top 1: single, two-run homer, strikeout, two outs (2 runs, complete).
# Bottom 1: walk, two-run homer, solo homer to win 3-2 (a walk-off, incomplete).
state_game <- function() {
  dplyr::bind_rows(
    pa(1L, "Top", c("ball", "called_strike", "hit_into_play"), 0L, score = 0L, event = "single"),
    pa(2L, "Top", c("ball", "ball", "hit_into_play"), 0L, on1 = 11, score = 0L, post_score = 2L, event = "home_run"),
    pa(3L, "Top", c("swinging_strike", "foul", "foul", "swinging_strike"), 0L, score = 2L, event = "strikeout"),
    pa(4L, "Top", "hit_into_play", 1L, score = 2L, event = "field_out"),
    pa(5L, "Top", "hit_into_play", 2L, score = 2L, event = "field_out"),
    pa(6L, "Bot", c("ball", "automatic_ball", "ball", "ball"), 0L, score = 0L, event = "walk"),
    pa(7L, "Bot", "hit_into_play", 0L, on1 = 16, score = 0L, post_score = 2L, event = "home_run"),
    pa(8L, "Bot", "hit_into_play", 0L, score = 2L, post_score = 3L, event = "home_run")
  ) |>
    dplyr::mutate(post_home_score = 3L, post_away_score = 2L)
}

test_that("statcast_game_state adds base-out state and counts", {
  x <- statcast_game_state(state_game()[rev(seq_len(18)), ]) # any row order
  expect_equal(x$at_bat_number, rep(1:8, c(3, 3, 4, 1, 1, 4, 1, 1)))
  ab2 <- x[x$at_bat_number == 2, ]
  expect_equal(unique(ab2$state_pre), "1__ 0")
  expect_equal(ab2$count_pre, c("0-0", "1-0", "2-0"))
  expect_equal(ab2$count_post, c("1-0", "2-0", NA))
  ab3 <- x[x$at_bat_number == 3, ]
  expect_equal(ab3$count_pre, c("0-0", "0-1", "0-2", "0-2"))
  expect_equal(sum(x$pa_end), 8)
})

test_that("runs, runs to the end of the inning, and the state after each plate appearance", {
  x <- statcast_game_state(state_game())
  first <- function(ab) x[x$at_bat_number == ab, ][1, ]
  last <- function(ab) utils::tail(x[x$at_bat_number == ab, ], 1)
  expect_equal(first(1)$runs_roi, 2)
  expect_equal(first(3)$runs_roi, 0)
  expect_equal(last(2)$runs, 2)
  expect_equal(first(2)$runs, 0)
  expect_equal(unique(x$inning_runs[x$inning_topbot == "Top"]), 2)
  expect_equal(last(1)$state_post, "1__ 0")
  expect_equal(last(2)$state_post, "___ 0")
  expect_equal(last(3)$state_post, "___ 1")
  expect_equal(last(5)$state_post, "3 outs")
  expect_equal(first(3)$state_post, first(3)$state_pre)
})

test_that("a walk-off half-inning is incomplete", {
  x <- statcast_game_state(state_game())
  expect_true(all(x$inning_complete[x$inning_topbot == "Top"]))
  expect_false(any(x$inning_complete[x$inning_topbot == "Bot"]))
  expect_true(is.na(utils::tail(x$state_post, 1)))
})

test_that("a game ending on a double play is complete; one stopped mid-inning isn't", {
  dp <- pa(1L, "Top", "hit_into_play", 1L, on1 = 5, score = 1L, event = "grounded_into_double_play",
           inning = 9L, game = 2L, home_final = 4L, away_final = 1L)
  stopped <- pa(1L, "Top", "hit_into_play", 0L, score = 0L, event = "single",
                inning = 6L, game = 3L, home_final = 3L, away_final = 0L)
  x <- statcast_game_state(dplyr::bind_rows(dp, stopped))
  expect_true(x$inning_complete[x$game_pk == 2])
  expect_equal(x$state_post[x$game_pk == 2], "3 outs")
  expect_false(x$inning_complete[x$game_pk == 3])
})

test_that("a game ending on a hit with a runner thrown out is complete; a rain-shortened bottom half too", {
  # Home team behind, bottom 9: a double with the runner out at home ends it.
  lost <- pa(1L, "Bot", "hit_into_play", 2L, on1 = 5, score = 3L, event = "double",
             inning = 9L, game = 4L, home_final = 3L, away_final = 4L)
  # Home team ahead before the bottom 5 of a game called after five.
  called <- pa(1L, "Bot", "hit_into_play", 2L, score = 4L, event = "field_out",
               inning = 5L, game = 5L, home_final = 4L, away_final = 0L)
  x <- statcast_game_state(dplyr::bind_rows(lost, called))
  expect_true(all(x$inning_complete))
})

test_that("swing and take come from the description", {
  x <- statcast_game_state(state_game())
  expect_equal(x$swing[x$at_bat_number == 1], c(FALSE, FALSE, TRUE))
  expect_equal(x$swing[x$at_bat_number == 6], c(FALSE, NA, FALSE, FALSE))
})

test_that("the count-aware matrix and run values work on Statcast pitches", {
  x <- statcast_game_state(state_game())
  m <- re_count_matrix(x)
  expect_equal(nrow(m), 288)
  # Batters 1 (2 runs followed) and 3 (none followed), complete innings only.
  expect_equal(m$re[m$state == "___ 0" & m$count == "0-0"], 1)
  expect_equal(m$n[m$state == "___ 0" & m$count == "0-0"], 2L)
  v <- add_pitch_run_values(x[x$inning_complete, ], m)
  hr <- v[v$at_bat_number == 2 & v$pa_end, ]
  expect_equal(hr$re_post, m$re[m$state == "___ 0" & m$count == "0-0"])
  expect_equal(hr$run_value, hr$re_post - hr$re_pre + 2)
  expect_equal(v$re_post[v$at_bat_number == 5], 0)
})

test_that("statcast_pitch_result uses the Retrosheet labels", {
  expect_equal(
    statcast_pitch_result(c("ball", "blocked_ball", "called_strike", "hit_by_pitch", "hit_into_play",
                            "foul", "foul_tip", "swinging_strike", "missed_bunt", "automatic_ball")),
    c("Ball", "Ball", "Called strike", "Hit by pitch", "Put in play",
      "Foul", "Foul", "Swinging strike", "Swinging strike", "Other")
  )
})

test_that("missing columns give a clear error", {
  expect_error(statcast_game_state(dplyr::select(state_game(), -on_1b)), "on_1b")
})
