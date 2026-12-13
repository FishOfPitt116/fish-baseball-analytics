# Helpers for valuing what happens when a batter takes a 3-0 pitch.
#
# A taken 3-0 pitch ends one of two ways: a ball (ball four, so a walk) or a
# called strike (the count goes to 3-1). Both are worth a fixed number of runs
# in a given base-out state, so what a take is worth comes down to the
# chance the pitch is a strike, from zone_chance(). These helpers value the
# two outcomes.

#' Where the runners are after a walk
#'
#' Runners move up only when forced. A walk with the bases loaded forces in a
#' run.
#'
#' @param bases_pre Bases before the walk as three characters, for example
#'   `"1_3"` for runners on first and third.
#' @return A tibble with `bases` (after the walk) and `runs` (forced in).
#' @export
walk_result <- function(bases_pre) {
  b1 <- substr(bases_pre, 1, 1) == "1"
  b2 <- substr(bases_pre, 2, 2) == "2"
  b3 <- substr(bases_pre, 3, 3) == "3"
  after2 <- b2 | b1
  after3 <- b3 | (b1 & b2)
  tibble::tibble(
    bases = paste0("1", ifelse(after2, "2", "_"), ifelse(after3, "3", "_")),
    runs = as.numeric(b1 & b2 & b3)
  )
}

#' Add what each outcome of taking a 3-0 pitch is worth
#'
#' For 3-0 pitches with a base-out state, adds the runs added by taking the
#' pitch under each outcome, from a matrix from [re_count_matrix()]:
#'
#' - `re_pre`: expected runs at 3-0 in the pitch's base-out state.
#' - `value_if_ball`: ball four. The next batter starts at 0-0 in the state
#'   after the walk, plus any run forced in, minus `re_pre`.
#' - `value_if_strike`: called strike. The same state at 3-1, minus `re_pre`.
#'
#' A take's expected value is then
#' `p_strike * value_if_strike + (1 - p_strike) * value_if_ball`.
#'
#' @param pitches 3-0 pitches with `bases_pre`, `outs_pre`, `state_pre` and
#'   `count_pre` (from [statcast_game_state()]), plus any `by` columns of the
#'   matrix.
#' @param matrix A matrix from [re_count_matrix()].
#' @return `pitches` with `re_pre`, `value_if_ball` and `value_if_strike` added.
#' @export
add_take_values <- function(pitches, matrix) {
  by <- attr(matrix, "by")
  check_has_cols(pitches, c(by, "bases_pre", "outs_pre", "state_pre"))
  key <- function(df, state, count) {
    k <- paste(df[[state]], count)
    for (b in rev(by)) k <- paste(df[[b]], k, sep = "|")
    k
  }
  lookup <- matrix[c(by, "state", "count", "re")]
  lookup$k <- key(lookup, "state", lookup$count)
  re_of <- stats::setNames(lookup$re, lookup$k)

  walk <- walk_result(pitches$bases_pre)
  pitches$walk_state <- paste(walk$bases, pitches$outs_pre)
  pitches$re_pre <- unname(re_of[key(pitches, "state_pre", "3-0")])
  re_walk <- unname(re_of[key(pitches, "walk_state", "0-0")])
  re_strike <- unname(re_of[key(pitches, "state_pre", "3-1")])
  pitches$value_if_ball <- re_walk + walk$runs - pitches$re_pre
  pitches$value_if_strike <- re_strike - pitches$re_pre
  pitches$walk_state <- NULL
  pitches
}
