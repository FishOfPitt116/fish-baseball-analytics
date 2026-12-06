# Run expectancy: the average runs a team scores from each base-out state to
# the end of the inning, and the runs each play added or cost against it.
#
# Build the matrix once from all plays (re_matrix()), then apply it to any rows
# you like (add_run_values()): a subset such as 3-0 plate appearances gets its
# run values from the league-wide baseline, not from itself.

#' The 24 base-out states, in matrix order
#'
#' Bases empty to loaded, each with 0, 1 and 2 outs, as `state_pre` codes from
#' [add_base_out_state()].
#'
#' @export
base_out_states <- as.vector(t(outer(
  c("___", "1__", "_2_", "__3", "12_", "1_3", "_23", "123"), 0:2, paste
)))

#' Build a run expectancy matrix
#'
#' For each of the 24 base-out states, the average runs scored from that state
#' to the end of the half-inning (`runs_roi`), over complete half-innings.
#'
#' Follows the usual method (Marchi, Albert and Baumer, *Analyzing Baseball
#' Data with R*): it counts every play that changed the base-out state or
#' scored a run, including plays that aren't plate appearances, such as stolen
#' bases. Plays that changed nothing (Retrosheet's "no play" rows, dropped foul
#' flies) are skipped, and so are half-innings that never reached three outs
#' (walk-offs, shortened games), since their remaining runs were cut short.
#'
#' Build it from whole seasons of plays, with every play of each half-inning,
#' not from a subset: the matrix is the baseline that subsets are measured
#' against.
#'
#' @param plays Play-by-play with the columns from [add_base_out_state()] and
#'   [add_runs_rest_of_inning()].
#' @param by Optional columns to build a separate matrix for each value of, for
#'   example `"season"`. `NULL` (the default) pools all plays.
#' @return A tibble with one row per state (and `by` group): `state`, `bases`,
#'   `outs`, `re` (expected runs) and `n` (plays). States never seen get
#'   `re = NA`. The `by` columns are recorded so [add_run_values()] can join on
#'   them.
#' @export
#' @examples
#' \dontrun{
#' plays <- retro_plays(2023, cols = c("gametype", game_state_columns)) |>
#'   dplyr::filter(gametype == "regular") |>
#'   add_base_out_state() |>
#'   add_runs_rest_of_inning()
#' re_matrix(plays)
#' }
re_matrix <- function(plays, by = NULL) {
  check_has_cols(plays, c(by, "state_pre", "state_post", "runs", "runs_roi", "inning_complete"))
  used <- dplyr::filter(
    plays,
    .data$inning_complete,
    .data$state_pre != "3 outs",
    .data$state_pre != .data$state_post | .data$runs > 0
  )
  re <- dplyr::summarise(
    used,
    re = mean(.data$runs_roi),
    n = dplyr::n(),
    .by = dplyr::all_of(c(by, "state_pre"))
  )
  # Every state for every group, in matrix order, even if never seen.
  groups <- if (is.null(by)) tibble::tibble(.dummy = 1L) else dplyr::distinct(plays, dplyr::across(dplyr::all_of(by)))
  grid <- cross_rows(groups, tibble::tibble(state_pre = base_out_states))
  out <- dplyr::left_join(grid, re, by = c(by, "state_pre"))
  out$.dummy <- NULL
  out$n[is.na(out$n)] <- 0L
  out <- dplyr::rename(out, state = "state_pre")
  out$bases <- substr(out$state, 1, 3)
  out$outs <- as.integer(substr(out$state, 5, 5))
  out <- dplyr::relocate(out, dplyr::all_of(c(by, "state", "bases", "outs", "re", "n")))
  out <- dplyr::arrange(out, dplyr::across(dplyr::all_of(by)), match(.data$state, base_out_states))
  attr(out, "by") <- by
  out
}

#' Add run expectancy and run values to plays
#'
#' Looks up each row's run expectancy before and after the play in a matrix
#' from [re_matrix()], and adds:
#'
#' - `re_pre`: expected runs from the state before the play.
#' - `re_post`: expected runs from the state after it (0 once the inning has
#'   three outs).
#' - `re24`: runs the play added (or cost, if negative):
#'   `re_post - re_pre + runs`.
#'
#' The rows can be any subset of plays, such as 3-0 plate appearances. If the
#' matrix was built with `by` (for example per season), rows are matched to the
#' matrix for their own group.
#'
#' @param rows Plays with `state_pre`, `state_post` and `runs` (from
#'   [add_base_out_state()]), plus any `by` columns of the matrix.
#' @param matrix A run expectancy matrix from [re_matrix()].
#' @return `rows` with `re_pre`, `re_post` and `re24` added.
#' @export
add_run_values <- function(rows, matrix) {
  by <- attr(matrix, "by")
  check_has_cols(rows, c(by, "state_pre", "state_post", "runs"))
  lookup <- matrix[c(by, "state", "re")]
  pre <- dplyr::rename(lookup, state_pre = "state", re_pre = "re")
  post <- dplyr::rename(lookup, state_post = "state", re_post = "re")
  out <- dplyr::left_join(rows, pre, by = c(by, "state_pre"))
  out <- dplyr::left_join(out, post, by = c(by, "state_post"))
  out$re_pre[out$state_pre == "3 outs"] <- 0
  out$re_post[out$state_post == "3 outs"] <- 0
  out$re24 <- out$re_post - out$re_pre + out$runs
  out
}

#' Every combination of the rows of two data frames
#' @keywords internal
cross_rows <- function(a, b) {
  na <- nrow(a)
  nb <- nrow(b)
  tibble::as_tibble(cbind(
    a[rep(seq_len(na), each = nb), , drop = FALSE],
    b[rep(seq_len(nb), times = na), , drop = FALSE]
  ))
}
