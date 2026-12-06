# A made-up half-inning, top of the 1st, in play order:
#   pn 1: single, runner to first                      0 outs
#   pn 2: stolen base (not a plate appearance)         runner on second
#   pn 3: home run, 2 runs                             bases empty
#   pn 4-6: three outs
# and the bottom of the 1st: a walk-off isn't possible in the 1st, so make it
# a game that ends after one out with a run (a shortened half-inning).
half_innings <- function() {
  tibble::tibble(
    gid = "TST202301010",
    inning = 1L,
    top_bot = c(0L, 0L, 0L, 0L, 0L, 0L, 1L, 1L),
    pn = 1:8,
    runs = c(0L, 0L, 2L, 0L, 0L, 0L, 1L, 0L),
    outs_pre = c(0L, 0L, 0L, 0L, 1L, 2L, 0L, 0L),
    outs_post = c(0L, 0L, 0L, 1L, 2L, 3L, 0L, 1L),
    br1_pre = c(NA, "aaa", NA, NA, NA, NA, NA, NA),
    br2_pre = NA_character_,
    br3_pre = NA_character_,
    br1_post = c("aaa", NA, NA, NA, NA, NA, NA, NA),
    br2_post = c(NA, "aaa", NA, NA, NA, NA, NA, NA),
    br3_post = NA_character_
  )
}

test_that("add_base_out_state codes runners and outs before and after each play", {
  s <- add_base_out_state(half_innings())
  expect_equal(s$on1_pre[1:2], c(FALSE, TRUE))
  expect_equal(s$on2_post[2], TRUE)
  expect_equal(s$bases_pre[1:3], c("___", "1__", "___"))
  expect_equal(s$bases_post[1:2], c("1__", "_2_"))
  expect_equal(s$state_pre[c(1, 2, 6)], c("___ 0", "1__ 0", "___ 2"))
  expect_equal(s$state_post[c(1, 5, 6)], c("1__ 0", "___ 2", "3 outs"))
})

test_that("add_base_out_state produces all eight base codes", {
  combos <- expand.grid(b1 = c(NA, "r1"), b2 = c(NA, "r2"), b3 = c(NA, "r3"), stringsAsFactors = FALSE)
  plays <- tibble::tibble(
    outs_pre = 1L, outs_post = 1L,
    br1_pre = combos$b1, br2_pre = combos$b2, br3_pre = combos$b3,
    br1_post = NA_character_, br2_post = NA_character_, br3_post = NA_character_
  )
  expect_setequal(
    add_base_out_state(plays)$bases_pre,
    c("___", "1__", "_2_", "12_", "__3", "1_3", "_23", "123")
  )
})

test_that("add_runs_rest_of_inning counts this play's runs and every later one in the half-inning", {
  r <- add_runs_rest_of_inning(half_innings())
  expect_equal(r$runs_roi, c(2L, 2L, 2L, 0L, 0L, 0L, 1L, 0L))
  expect_equal(r$inning_runs, c(rep(2L, 6), 1L, 1L))
  expect_equal(r$inning_complete, c(rep(TRUE, 6), FALSE, FALSE))
})

test_that("add_runs_rest_of_inning puts plays in game order first", {
  shuffled <- half_innings()[c(5, 1, 8, 3, 2, 7, 6, 4), ]
  r <- add_runs_rest_of_inning(shuffled)
  expect_equal(r$pn, 1:8)
  expect_equal(r$runs_roi, c(2L, 2L, 2L, 0L, 0L, 0L, 1L, 0L))
})

test_that("add_runs_rest_of_inning works on real plays", {
  # The sample file's first half-inning: a solo home run on the second play.
  p <- add_runs_rest_of_inning(read_retro_plays(fixture("plays_2023_sample.zip"), 2023))
  top1 <- p[p$inning == 1 & p$top_bot == 0, ]
  expect_equal(top1$runs_roi, c(1L, 1L, 0L, 0L, 0L, 0L))
  expect_true(all(top1$inning_complete))
})

test_that("missing columns give a clear error", {
  expect_error(add_base_out_state(tibble::tibble(outs_pre = 0L)), "Missing column")
  expect_error(add_runs_rest_of_inning(tibble::tibble(gid = "x")), "game_state_columns")
})
