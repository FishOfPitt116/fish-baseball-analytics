# Game state: the base-out situation around each play, and the runs scored
# from each play to the end of its half-inning.
#
# These are the building blocks for run expectancy: the run expectancy matrix
# is the average of `runs_roi` for each `state_pre`, over complete innings.
# They work on Retrosheet play-by-play from retro_plays().

#' Columns needed for the game-state helpers
#'
#' The play-by-play columns that [add_base_out_state()] and
#' [add_runs_rest_of_inning()] read. Add them to `cols` when loading:
#'
#' ```r
#' plays <- retro_plays(2023, cols = union(c("batter", "event"), game_state_columns))
#' ```
#'
#' @export
game_state_columns <- c(
  "gid", "inning", "top_bot", "pn", "runs",
  "outs_pre", "outs_post",
  "br1_pre", "br2_pre", "br3_pre", "br1_post", "br2_post", "br3_post"
)

#' Add the base-out state before and after each play
#'
#' Adds, for before (`_pre`) and after (`_post`) each play:
#'
#' - `on1_pre`, `on2_pre`, `on3_pre` (and `_post`): whether a runner is on
#'   first, second and third.
#' - `bases_pre` (and `bases_post`): the bases as one code, with the base number
#'   for an occupied base and `_` for an empty one: `"___"` (empty), `"1__"`,
#'   `"_2_"`, `"__3"`, `"12_"`, `"1_3"`, `"_23"`, `"123"` (loaded).
#' - `state_pre` (and `state_post`): bases and outs together, for example
#'   `"1_3 2"` for runners on first and third with two outs. These are the 24
#'   states of the run expectancy matrix. `state_post` is `"3 outs"` when the
#'   play ends the half-inning. A few times a season, Retrosheet records a
#'   "no play" row (`event` `"NP"`, not a plate appearance) after the third out;
#'   its `state_pre` is `"3 outs"` too.
#'
#' Outs are already in `outs_pre` and `outs_post`.
#'
#' @param plays Play-by-play from [retro_plays()], with at least the columns
#'   `outs_pre`, `outs_post` and `br1_pre` to `br3_post`.
#' @return `plays` with the new columns added.
#' @export
add_base_out_state <- function(plays) {
  check_has_cols(plays, c("outs_pre", "outs_post", paste0("br", 1:3, "_pre"), paste0("br", 1:3, "_post")))
  for (when in c("pre", "post")) {
    on <- lapply(1:3, function(b) !is.na(plays[[paste0("br", b, "_", when)]]))
    for (b in 1:3) {
      plays[[paste0("on", b, "_", when)]] <- on[[b]]
    }
    bases <- paste0(
      ifelse(on[[1]], "1", "_"), ifelse(on[[2]], "2", "_"), ifelse(on[[3]], "3", "_")
    )
    outs <- plays[[paste0("outs_", when)]]
    plays[[paste0("bases_", when)]] <- bases
    plays[[paste0("state_", when)]] <- ifelse(outs >= 3, "3 outs", paste(bases, outs))
  }
  plays
}

#' Add the runs scored from each play to the end of its half-inning
#'
#' Adds:
#'
#' - `runs_roi`: runs scored from the start of this play to the end of the
#'   half-inning, including runs scored on this play. Runs scored on plays that
#'   aren't plate appearances (stolen bases, wild pitches, balks) count too.
#' - `inning_runs`: total runs scored in the half-inning.
#' - `inning_complete`: whether the half-inning reached three outs. Walk-off and
#'   shortened half-innings are `FALSE`; leave them out when estimating run
#'   expectancy, since their remaining runs were cut short.
#'
#' The plays of each half-inning must all be present: load whole seasons, and
#' filter to the rows you want *after* calling this. Plays are put in game
#' order (by `gid` and `pn`), which is the order of the returned rows.
#'
#' @param plays Play-by-play from [retro_plays()], with at least the columns
#'   `gid`, `inning`, `top_bot`, `pn`, `runs` and `outs_post`.
#' @return `plays` in game order, with the new columns added.
#' @export
add_runs_rest_of_inning <- function(plays) {
  check_has_cols(plays, c("gid", "inning", "top_bot", "pn", "runs", "outs_post"))
  plays |>
    dplyr::arrange(.data$gid, .data$pn) |>
    dplyr::mutate(
      runs_roi = rev(cumsum(rev(.data$runs))),
      inning_runs = sum(.data$runs),
      inning_complete = dplyr::last(.data$outs_post) == 3,
      .by = c("gid", "inning", "top_bot")
    )
}

#' Stop with a clear message if columns are missing
#' @keywords internal
check_has_cols <- function(df, cols) {
  missing <- setdiff(cols, names(df))
  if (length(missing) > 0) {
    stop(
      "Missing column(s): ", paste(missing, collapse = ", "),
      ". Load them with retro_plays(..., cols = union(your_cols, game_state_columns)).",
      call. = FALSE
    )
  }
  invisible(TRUE)
}
