# Two made-up complete half-innings and one walk-off, with game state added.
#   Inning 1 top: single (___ 0 -> 1__ 0), home run (1__ 0 -> ___ 0, 2 runs),
#                 three outs.
#   Inning 1 bottom: three straight outs.
#   Inning 2 bottom (walk-off): home run, then the game ends.
re_plays <- function() {
  tibble::tibble(
    gid = "TST202301010",
    inning = c(1L, 1L, 1L, 1L, 1L, 1L, 1L, 1L, 2L),
    top_bot = c(0L, 0L, 0L, 0L, 0L, 1L, 1L, 1L, 1L),
    pn = 1:9,
    runs = c(0L, 2L, 0L, 0L, 0L, 0L, 0L, 0L, 1L),
    outs_pre = c(0L, 0L, 0L, 1L, 2L, 0L, 1L, 2L, 0L),
    outs_post = c(0L, 0L, 1L, 2L, 3L, 1L, 2L, 3L, 0L),
    br1_pre = c(NA, "aaa", NA, NA, NA, NA, NA, NA, NA),
    br2_pre = NA_character_, br3_pre = NA_character_,
    br1_post = c("aaa", NA, NA, NA, NA, NA, NA, NA, NA),
    br2_post = NA_character_, br3_post = NA_character_
  ) |>
    add_base_out_state() |>
    add_runs_rest_of_inning()
}

test_that("base_out_states lists the 24 states in matrix order", {
  expect_length(base_out_states, 24)
  expect_equal(base_out_states[1:4], c("___ 0", "___ 1", "___ 2", "1__ 0"))
  expect_equal(base_out_states[24], "123 2")
})

test_that("re_matrix averages runs to the end of the inning by state, over complete innings", {
  m <- re_matrix(re_plays())
  expect_equal(nrow(m), 24)
  expect_named(m, c("state", "bases", "outs", "re", "n"))
  get <- function(state, col = "re") m[[col]][m$state == state]
  # "___ 0" starts both complete half-innings (2 runs, 0 runs) and follows the
  # home run (0 runs). The walk-off isn't counted.
  expect_equal(get("___ 0"), mean(c(2, 0, 0)))
  expect_equal(get("___ 0", "n"), 3L)
  expect_equal(get("1__ 0"), 2)
  expect_equal(get("___ 2"), 0)
  # States never seen are NA with n = 0.
  expect_true(is.na(get("123 2")))
  expect_equal(get("123 2", "n"), 0L)
  expect_equal(m$bases[m$state == "1_3 2"], "1_3")
  expect_equal(m$outs[m$state == "1_3 2"], 2L)
})

test_that("re_matrix skips plays that changed nothing", {
  plays <- re_plays()
  nothing <- plays[3, ]
  nothing$state_post <- nothing$state_pre
  nothing$pn <- 99L
  m <- re_matrix(dplyr::bind_rows(plays, nothing))
  expect_equal(m$n[m$state == "___ 0"], 3L)
})

test_that("re_matrix builds one matrix per group with `by`", {
  a <- re_plays()
  b <- re_plays()
  a$season <- 2022L
  b$season <- 2023L
  b$runs_roi <- b$runs_roi * 2L
  m <- re_matrix(dplyr::bind_rows(a, b), by = "season")
  expect_equal(nrow(m), 48)
  expect_equal(names(m)[1], "season")
  expect_equal(m$re[m$season == 2023 & m$state == "1__ 0"], 4)
  expect_equal(attr(m, "by"), "season")
})

test_that("add_run_values adds expectancy before and after, and the runs each play added", {
  plays <- re_plays()
  m <- re_matrix(plays)
  v <- add_run_values(plays, m)
  re_empty0 <- m$re[m$state == "___ 0"]
  # The home run: 1__ 0 (2.0) -> ___ 0, plus 2 runs.
  hr <- v[v$pn == 2, ]
  expect_equal(hr$re_pre, 2)
  expect_equal(hr$re_post, re_empty0)
  expect_equal(hr$re24, re_empty0 - 2 + 2)
  # The third out: run expectancy after is 0.
  third_out <- v[v$pn == 5, ]
  expect_equal(third_out$re_post, 0)
  expect_equal(third_out$re24, -third_out$re_pre)
})

test_that("add_run_values matches rows to their own group's matrix", {
  a <- re_plays()
  a$season <- 2022L
  b <- re_plays()
  b$season <- 2023L
  b$runs_roi <- b$runs_roi * 2L
  both <- dplyr::bind_rows(a, b)
  v <- add_run_values(both, re_matrix(both, by = "season"))
  expect_equal(v$re_pre[v$season == 2022 & v$pn == 2], 2)
  expect_equal(v$re_pre[v$season == 2023 & v$pn == 2], 4)
  expect_error(add_run_values(a[setdiff(names(a), "season")], re_matrix(both, by = "season")), "season")
})
