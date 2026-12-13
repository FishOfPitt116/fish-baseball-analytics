# Made-up run expectancy matrix: more runners and fewer outs are worth more,
# more balls and fewer strikes are worth more.
toy_matrix <- function() {
  grid <- tidyr::expand_grid(state = base_out_states, count = count_states)
  grid$bases <- substr(grid$state, 1, 3)
  grid$outs <- as.integer(substr(grid$state, 5, 5))
  grid$balls <- as.integer(substr(grid$count, 1, 1))
  grid$strikes <- as.integer(substr(grid$count, 3, 3))
  runners <- nchar(gsub("_", "", grid$bases))
  grid$re <- 0.4 * runners + 0.1 * (2 - grid$outs) + 0.05 * grid$balls - 0.04 * grid$strikes
  grid$n <- 100L
  attr(grid, "by") <- NULL
  grid
}

test_that("a walk forces runners ahead only as far as they are forced", {
  w <- walk_result(c("___", "1__", "_2_", "__3", "12_", "1_3", "_23", "123"))
  expect_equal(w$bases, c("1__", "12_", "12_", "1_3", "123", "123", "123", "123"))
  expect_equal(w$runs, c(0, 0, 0, 0, 0, 0, 0, 1))
})

test_that("take values are a ball's walk value and a strike's 3-1 value", {
  m <- toy_matrix()
  pitches <- tibble::tibble(
    bases_pre = c("___", "123"), outs_pre = c(0L, 2L),
    state_pre = c("___ 0", "123 2"), count_pre = "3-0"
  )
  x <- add_take_values(pitches, m)
  re <- function(state, count) m$re[m$state == state & m$count == count]
  expect_equal(x$re_pre, c(re("___ 0", "3-0"), re("123 2", "3-0")))
  # Ball: next batter at 0-0 in the walk state (plus the forced-in run).
  expect_equal(x$value_if_ball, c(re("1__ 0", "0-0") - re("___ 0", "3-0"), re("123 2", "0-0") + 1 - re("123 2", "3-0")))
  # Strike: same state at 3-1.
  expect_equal(x$value_if_strike, c(re("___ 0", "3-1") - re("___ 0", "3-0"), re("123 2", "3-1") - re("123 2", "3-0")))
})

test_that("take values use the matrix of each pitch's group", {
  m <- toy_matrix()
  m2 <- m
  m2$re <- m2$re + 1
  m$season <- 2020L
  m2$season <- 2021L
  both <- dplyr::bind_rows(m, m2)
  attr(both, "by") <- "season"
  pitches <- tibble::tibble(
    season = c(2020L, 2021L), bases_pre = "___", outs_pre = 0L, state_pre = "___ 0", count_pre = "3-0"
  )
  x <- add_take_values(pitches, both)
  expect_equal(x$re_pre[2] - x$re_pre[1], 1)
  expect_equal(x$value_if_strike[1], x$value_if_strike[2])
})
