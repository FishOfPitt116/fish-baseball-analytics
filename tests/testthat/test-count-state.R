# A made-up half-inning, top of the 1st, 3 runs:
#  pn1 a  single on BBBCX         -> runner on 1st
#  pn2 b  stolen base after B1>S  -> runner on 2nd (not a plate appearance)
#  pn3 b  strikeout, B1>S.FFFS    -> 1 out
#  pn4 c  walk on BB.BB           -> 1st and 2nd (a "." with no earlier play,
#                                     as in 2023 and later)
#  pn5 d  home run on X           -> 3 runs, bases empty
#  pn6 e  "no play" row, no pitches
#  pn7 e  ground out on CX        -> 2 outs
#  pn8 f  strikeout on SS*S       -> 3 outs
count_plays <- function() {
  tibble::tibble(
    season = 2023L, gid = "G1", inning = 1L, top_bot = 0L, pn = 1:8,
    batter = c("a", "b", "b", "c", "d", "e", "e", "f"),
    pa = c(1L, 0L, 1L, 1L, 1L, 0L, 1L, 1L),
    pitches = c("BBBCX", "B1>S", "B1>S.FFFS", "BB.BB", "X", NA, "CX", "SS*S"),
    runs = c(0L, 0L, 0L, 0L, 3L, 0L, 0L, 0L),
    outs_pre = c(0L, 0L, 0L, 1L, 1L, 1L, 1L, 2L),
    outs_post = c(0L, 0L, 1L, 1L, 1L, 1L, 2L, 3L),
    br1_pre = c(NA, "a", NA, NA, "c", NA, NA, NA),
    br2_pre = c(NA, NA, "a", "a", "a", NA, NA, NA),
    br3_pre = NA_character_,
    br1_post = c("a", NA, NA, "c", NA, NA, NA, NA),
    br2_post = c(NA, "a", "a", "a", NA, NA, NA, NA),
    br3_post = NA_character_
  ) |>
    add_base_out_state() |>
    add_runs_rest_of_inning()
}

test_that("count_states lists the 12 counts in order", {
  expect_length(count_states, 12)
  expect_equal(count_states[c(1, 3, 10, 12)], c("0-0", "0-2", "3-0", "3-2"))
})

test_that("expand_pitches makes one row per pitch, skipping markers", {
  x <- expand_pitches(count_plays())
  # 5 + 2 + 4 (new after the steal) + 4 + 1 + 0 + 2 + 3
  expect_equal(nrow(x), 21)
  expect_equal(as.vector(table(x$pn)), c(5, 2, 4, 4, 1, 2, 3))
  expect_false("pitches" %in% names(x))
})

test_that("counts follow balls, strikes and two-strike fouls", {
  x <- expand_pitches(count_plays())
  p1 <- x[x$pn == 1, ]
  expect_equal(p1$count_pre, c("0-0", "1-0", "2-0", "3-0", "3-1"))
  expect_equal(p1$count_post, c("1-0", "2-0", "3-0", "3-1", NA))
  p3 <- x[x$pn == 3, ]
  expect_equal(p3$count_pre, c("1-1", "1-2", "1-2", "1-2"))
  expect_equal(p3$count_post[1:3], c("1-2", "1-2", "1-2"))
  expect_equal(p3$pitch_seq, 3:6)
})

test_that("pitches before a mid-PA play get that play's state and the PA's final pn", {
  x <- expand_pitches(count_plays())
  expect_equal(unique(x$state_pre[x$pn == 2]), "1__ 0")
  expect_equal(unique(x$state_pre[x$pn == 3]), "_2_ 0")
  expect_equal(unique(x$pa_pn[x$pn %in% 2:3]), 3L)
  expect_equal(unique(x$pa_pn[x$pn == 5]), 5L)
})

test_that("a \".\" with no earlier play doesn't drop the pitches before it", {
  x <- expand_pitches(count_plays())
  walk <- x[x$pn == 4, ]
  expect_equal(walk$count_pre, c("0-0", "1-0", "2-0", "3-0"))
  expect_equal(walk$pitch_seq, 1:4)
})

test_that("pa_end marks the last pitch of each plate appearance; swing codes", {
  x <- expand_pitches(count_plays())
  expect_equal(sum(x$pa_end), 6)
  expect_false(any(x$pa_end[x$pn == 2]))
  expect_equal(x$swing[x$pn == 1], c(FALSE, FALSE, FALSE, FALSE, TRUE))
  expect_equal(x$swing[x$pn == 3], rep(TRUE, 4))
  expect_true(is.na(expand_pitches(dplyr::mutate(count_plays()[1, ], pitches = "VX"))$swing[1]))
})

test_that("plays with unknown pitches are left out", {
  plays <- count_plays()
  plays$pitches[4] <- "BBUB"
  x <- expand_pitches(plays)
  expect_false(4L %in% x$pn)
  expect_equal(nrow(x), 17)
})

test_that("a mid-PA play whose plate appearance never finishes gets no pa_pn", {
  plays <- count_plays()
  plays$pitches[3] <- "FFFS" # doesn't continue pn 2's pitches
  x <- expand_pitches(plays)
  expect_true(all(is.na(x$pa_pn[x$pn == 2])))
  expect_equal(unique(x$pa_pn[x$pn == 3]), 3L)
})

test_that("re_count_matrix averages runs to the end of the inning, once per PA", {
  m <- re_count_matrix(expand_pitches(count_plays()))
  expect_equal(nrow(m), 288)
  expect_equal(names(m), c("state", "count", "bases", "outs", "balls", "strikes", "re", "n"))
  cell <- function(s, cnt) m[m$state == s & m$count == cnt, ]
  expect_equal(cell("___ 0", "3-0")$re, 3)
  expect_equal(cell("_2_ 0", "1-2")$n, 1L) # three fouls at 1-2 count once
  expect_equal(cell("___ 1", "0-0")$re, 0)
  expect_true(is.na(cell("123 2", "3-2")$re))
  expect_equal(cell("123 2", "3-2")$n, 0L)
})

test_that("re_count_matrix builds one matrix per group with by", {
  plays <- dplyr::bind_rows(count_plays(), dplyr::mutate(count_plays(), season = 2024L, gid = "G2"))
  m <- re_count_matrix(expand_pitches(plays), by = "season")
  expect_equal(nrow(m), 576)
  expect_equal(attr(m, "by"), "season")
})

test_that("add_pitch_run_values looks up states before and after each pitch", {
  x <- expand_pitches(count_plays())
  m <- re_count_matrix(x)
  m$re[m$state == "___ 0" & m$count == "1-0"] <- 0.6
  m$re[m$state == "___ 0" & m$count == "0-0"] <- 0.5
  v <- add_pitch_run_values(x, m)
  first <- v[v$pn == 1 & v$pitch_seq == 1, ]
  expect_equal(c(first$re_pre, first$re_post, first$run_value), c(0.5, 0.6, 0.1))
  hr <- v[v$pn == 5, ]
  re_of <- function(s, cnt) m$re[m$state == s & m$count == cnt]
  expect_equal(hr$re_pre, re_of("12_ 1", "0-0"))
  expect_equal(hr$re_post, re_of("___ 1", "0-0"))
  expect_equal(hr$run_value, hr$re_post - hr$re_pre + 3)
  last <- v[v$pn == 8 & v$pa_end, ]
  expect_equal(last$re_post, 0)
})

test_that("a plate appearance's pitch values add up to its change in run expectancy", {
  x <- expand_pitches(count_plays())
  m <- re_count_matrix(x)
  v <- add_pitch_run_values(x, m)
  walk <- v[v$pn == 4, ]
  re_of <- function(s, cnt) m$re[m$state == s & m$count == cnt]
  expect_equal(sum(walk$run_value), re_of("12_ 1", "0-0") - re_of("_2_ 1", "0-0"))
})

test_that("missing columns give a clear error", {
  expect_error(expand_pitches(dplyr::select(count_plays(), -pitches)), "pitches")
  m <- re_count_matrix(expand_pitches(count_plays()), by = "season")
  expect_error(add_pitch_run_values(dplyr::select(expand_pitches(count_plays()), -season), m), "season")
})

test_that("pitch_result groups pitch codes", {
  expect_equal(
    pitch_result(c("B", "I", "C", "H", "X", "Y", "F", "T", "L", "S", "M", "V", "A")),
    c("Ball", "Ball", "Called strike", "Hit by pitch", "Put in play", "Put in play",
      "Foul", "Foul", "Foul", "Swinging strike", "Swinging strike", "Other", "Other")
  )
  expect_equal(pitch_result(character()), character())
})
