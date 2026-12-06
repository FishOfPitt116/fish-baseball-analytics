# Count-aware run expectancy: one row per pitch, the expected runs from each
# base-out state *and* count, and the runs each pitch added or cost.
#
# Retrosheet has one row per play, not per pitch, but each play's `pitches`
# string lists every pitch of the plate appearance so far. A play that happens
# during a plate appearance (a stolen base, a wild pitch) gets its own row, and
# the batter's later row repeats that row's pitches, then a ".", then the rest.
# So the pitches *new* in a row are the ones after the earlier row's part, and
# they were thrown with that row's base-out state. (A "." alone doesn't mean
# there was an earlier row: from 2023, strings have them without one.)

#' The 12 ball-strike counts, in order
#'
#' `"0-0"` to `"3-2"`, balls first, as `count_pre` codes from
#' [expand_pitches()].
#'
#' @export
count_states <- as.vector(t(outer(0:3, 0:2, paste, sep = "-")))

#' Columns needed for expand_pitches()
#'
#' The play-by-play columns [expand_pitches()] reads: [game_state_columns]
#' plus `batter`, `pa` and `pitches`.
#'
#' ```r
#' plays <- retro_plays(2023, cols = union(c("gametype", "season"), pitch_columns))
#' ```
#'
#' @export
pitch_columns <- c(
  "gid", "inning", "top_bot", "pn", "runs",
  "outs_pre", "outs_post",
  "br1_pre", "br2_pre", "br3_pre", "br1_post", "br2_post", "br3_post",
  "batter", "pa", "pitches"
)

# Retrosheet pitch codes.
pitch_balls <- c("B", "I", "P", "V")             # ball, intentional, pitchout, automatic
pitch_strikes <- c("C", "S", "K", "A", "M", "Q", "T", "L", "O") # always a strike
pitch_fouls <- c("F", "R")                       # a strike unless there are two already
pitch_swings <- c("S", "F", "T", "X", "L", "M", "O", "Q", "R", "Y")
pitch_takes <- c("B", "C", "I", "P", "H")
pitch_codes <- c(pitch_balls, pitch_strikes, pitch_fouls, "X", "Y", "H")

#' What happened on a pitch
#'
#' Groups Retrosheet pitch codes into results: `"Ball"` (ball, intentional
#' ball, pitchout), `"Called strike"`, `"Hit by pitch"`, `"Put in play"`,
#' `"Foul"` (including foul tips, foul bunts and fouls on pitchouts) and
#' `"Swinging strike"` (including missed bunts). Anything else (automatic balls
#' and strikes, unknown strikes) is `"Other"`.
#'
#' @param code Pitch codes, such as the `pitch` column from [expand_pitches()].
#' @return A character vector the same length as `code`.
#' @export
pitch_result <- function(code) {
  out <- rep("Other", length(code))
  out[code %in% c("B", "I", "P")] <- "Ball"
  out[code == "C"] <- "Called strike"
  out[code == "H"] <- "Hit by pitch"
  out[code %in% c("X", "Y")] <- "Put in play"
  out[code %in% c("F", "T", "L", "R", "O")] <- "Foul"
  out[code %in% c("S", "M", "Q")] <- "Swinging strike"
  out
}

#' One row per pitch
#'
#' Expands play-by-play into one row per pitch, using each play's pitch
#' string. Each pitch gets the base-out state and `runs_roi` of the play it was
#' thrown before, so a pitch thrown before a stolen base has the base-out state
#' before the steal.
#'
#' Adds:
#'
#' - `pa_pn`: the `pn` of the plate appearance's final play, which identifies
#'   the plate appearance. `NA` for pitches whose plate appearance never
#'   finished (for example, the game ended on a wild pitch).
#' - `pitch_seq`: the pitch's number in the plate appearance (1, 2, ...).
#' - `pitch`: Retrosheet's pitch code.
#' - `balls_pre`, `strikes_pre`, `count_pre` (for example `"3-0"`): the count
#'   before the pitch.
#' - `count_post`: the count after it. `NA` for the pitch that ended the plate
#'   appearance.
#' - `swing`: `TRUE` for a swing (swinging strike, foul, foul tip, ball in play
#'   and the bunt and pitchout versions), `FALSE` for a take (ball, called
#'   strike, hit by pitch), `NA` for automatic balls and strikes.
#' - `pa_end`: whether the pitch ended the plate appearance (the last pitch of
#'   the plate appearance's final play).
#'
#' Pickoff throws, catcher markers and "no pitch" codes are skipped. Plays with
#' an unknown pitch (`U`, `?`) or a count that doesn't add up are left out.
#'
#' Call [add_base_out_state()] and [add_runs_rest_of_inning()] first, on whole
#' seasons.
#'
#' @param plays Play-by-play with the [pitch_columns] and the game-state columns.
#' @return A tibble with one row per pitch: the play's columns (except
#'   `pitches`) plus the columns above.
#' @export
expand_pitches <- function(plays) {
  check_has_cols(plays, c(pitch_columns, "state_pre", "state_post", "runs_roi"))
  plays <- dplyr::arrange(plays, .data$gid, .data$pn)
  links <- link_plate_appearances(plays)
  plays$pa_pn <- links$pa_pn

  pitches <- plays$pitches
  pitches[is.na(pitches) | grepl("[U?]", pitches)] <- ""

  chars <- strsplit(pitches, "", fixed = TRUE)
  row <- rep(seq_along(chars), lengths(chars))
  ch <- unlist(chars, use.names = FALSE)
  if (length(ch) == 0) {
    return(empty_pitches(plays))
  }

  # Characters up to and including the "." after an earlier play of the same
  # plate appearance were already pitched in that play's row.
  pos <- row_cumsum(rep(TRUE, length(ch)), row)
  is_new <- pos > links$prefix_len[row]
  is_pitch <- ch %in% pitch_codes

  ball <- is_pitch & ch %in% pitch_balls
  strikeish <- is_pitch & ch %in% c(pitch_strikes, pitch_fouls)
  balls_pre <- row_cumsum(ball, row) - ball
  strikes_pre <- pmin(2L, row_cumsum(strikeish, row) - strikeish)
  pitch_seq <- row_cumsum(is_pitch, row)

  keep <- is_pitch & is_new
  out_row <- row[keep]
  ch <- ch[keep]
  balls_pre <- balls_pre[keep]
  strikes_pre <- strikes_pre[keep]
  pitch_seq <- pitch_seq[keep]

  last_pitch <- !duplicated(out_row, fromLast = TRUE)
  pa_end <- last_pitch & plays$pa[out_row] == 1L

  balls_post <- balls_pre + ch %in% pitch_balls
  strikes_post <- strikes_pre + (ch %in% pitch_strikes | (ch %in% pitch_fouls & strikes_pre < 2))
  count_post <- paste(balls_post, strikes_post, sep = "-")
  count_post[pa_end] <- NA_character_
  # A count past 3 balls or 2 strikes before the plate appearance ended means
  # the string doesn't add up.
  broken <- balls_pre > 3 | (!pa_end & (balls_post > 3 | strikes_post > 2))
  bad_rows <- unique(out_row[broken])

  swing <- ifelse(ch %in% pitch_swings, TRUE, ifelse(ch %in% pitch_takes, FALSE, NA))

  out <- plays[out_row, setdiff(names(plays), "pitches"), drop = FALSE]
  out$pitch_seq <- as.integer(pitch_seq)
  out$pitch <- ch
  out$balls_pre <- as.integer(balls_pre)
  out$strikes_pre <- as.integer(strikes_pre)
  out$count_pre <- paste(balls_pre, strikes_pre, sep = "-")
  out$count_post <- count_post
  out$swing <- swing
  out$pa_end <- pa_end
  out <- out[!out_row %in% bad_rows, , drop = FALSE]
  tibble::as_tibble(out)
}

#' Link each play to the final play of its plate appearance
#'
#' A play during a plate appearance (pa = 0) belongs to the batter's next row
#' if that row's pitch string continues it (starts with its pitches and a ".").
#' Returns each row's `pa_pn`, and `prefix_len`: how many characters at the
#' start of its pitch string were already pitched in the row it continues.
#' @keywords internal
link_plate_appearances <- function(plays) {
  n <- nrow(plays)
  ord <- order(plays$gid, plays$batter, plays$pn)
  p <- plays[ord, c("gid", "batter", "pn", "pa", "pitches")]
  same_next <- c(p$gid[-1] == p$gid[-n] & p$batter[-1] == p$batter[-n], FALSE)
  next_pitches <- c(p$pitches[-1], NA)
  continues <- p$pa == 0L & same_next & !is.na(p$pitches) & !is.na(next_pitches) &
    startsWith(next_pitches, paste0(p$pitches, "."))
  # Each run of rows that continue into the next row, ending at a row that
  # doesn't, is one plate appearance; it's complete if that last row is a PA.
  ends <- !continues
  group <- rev(cumsum(rev(ends))) # counts down: the last group is 1
  end_rows <- which(ends)
  last_idx <- end_rows[length(end_rows) - group + 1]
  pa_pn <- ifelse(p$pa[last_idx] == 1L, p$pn[last_idx], NA_integer_)
  # How many characters of each row's pitch string belong to the earlier row
  # it continues (its pitches plus the ".").
  prev_continues <- c(FALSE, continues[-n])
  prefix_len <- ifelse(prev_continues, c(0L, nchar(p$pitches[-n]) + 1L), 0L)
  out_pa <- integer(n)
  out_pa[ord] <- as.integer(pa_pn)
  out_prefix <- integer(n)
  out_prefix[ord] <- as.integer(prefix_len)
  list(pa_pn = out_pa, prefix_len = out_prefix)
}

#' Cumulative sum that restarts at each new value of `row` (rows are sorted)
#' @keywords internal
row_cumsum <- function(x, row) {
  cs <- cumsum(as.integer(x))
  start <- !duplicated(row)
  offset <- (cs - x)[start]
  cs - offset[cumsum(start)]
}

#' Zero-row result of expand_pitches()
#' @keywords internal
empty_pitches <- function(plays) {
  out <- plays[0, setdiff(names(plays), "pitches"), drop = FALSE]
  out$pitch_seq <- integer()
  out$pitch <- character()
  out$balls_pre <- integer()
  out$strikes_pre <- integer()
  out$count_pre <- character()
  out$count_post <- character()
  out$swing <- logical()
  out$pa_end <- logical()
  tibble::as_tibble(out)
}

#' Build a count-aware run expectancy matrix
#'
#' For each of the 288 combinations of base-out state and count, the average
#' runs scored from that point to the end of the half-inning, over complete
#' half-innings.
#'
#' Each plate appearance counts once for each state and count it passed
#' through, so a plate appearance with five two-strike fouls counts once at
#' its two-strike count. Build it from the pitches of whole seasons, not a
#' subset.
#'
#' @param pitches Pitches from [expand_pitches()] (Retrosheet) or
#'   [statcast_game_state()] (Statcast).
#' @param by Optional columns to build a separate matrix for each value of, for
#'   example `"season"`. `NULL` (the default) pools all pitches.
#' @param id_cols The columns identifying a plate appearance (a Retrosheet
#'   play), so each counts once per state. `NULL` picks `gid` and `pn` for
#'   Retrosheet, or `game_pk` and `at_bat_number` for Statcast.
#' @return A tibble with one row per base-out state and count (and `by`
#'   group): `state` (base-out state), `count`, `bases`, `outs`, `balls`,
#'   `strikes`, `re` (expected runs) and `n` (plate appearances). The `by`
#'   columns are recorded so [add_pitch_run_values()] can join on them.
#' @export
re_count_matrix <- function(pitches, by = NULL, id_cols = NULL) {
  if (is.null(id_cols)) {
    id_cols <- if (all(c("gid", "pn") %in% names(pitches))) c("gid", "pn") else c("game_pk", "at_bat_number")
  }
  check_has_cols(pitches, c(by, id_cols, "state_pre", "count_pre", "runs_roi", "inning_complete"))
  used <- dplyr::filter(pitches, .data$inning_complete, .data$state_pre != "3 outs")
  used <- dplyr::distinct(used, dplyr::across(dplyr::all_of(c(by, id_cols, "state_pre", "count_pre", "runs_roi"))))
  re <- dplyr::summarise(
    used,
    re = mean(.data$runs_roi),
    n = dplyr::n(),
    .by = dplyr::all_of(c(by, "state_pre", "count_pre"))
  )
  groups <- if (is.null(by)) tibble::tibble(.dummy = 1L) else dplyr::distinct(pitches, dplyr::across(dplyr::all_of(by)))
  states <- cross_rows(
    tibble::tibble(state_pre = base_out_states),
    tibble::tibble(count_pre = count_states)
  )
  grid <- cross_rows(groups, states)
  out <- dplyr::left_join(grid, re, by = c(by, "state_pre", "count_pre"))
  out$.dummy <- NULL
  out$n[is.na(out$n)] <- 0L
  out <- dplyr::rename(out, state = "state_pre", count = "count_pre")
  out$bases <- substr(out$state, 1, 3)
  out$outs <- as.integer(substr(out$state, 5, 5))
  out$balls <- as.integer(substr(out$count, 1, 1))
  out$strikes <- as.integer(substr(out$count, 3, 3))
  out <- dplyr::relocate(out, dplyr::all_of(c(by, "state", "count", "bases", "outs", "balls", "strikes", "re", "n")))
  out <- dplyr::arrange(
    out, dplyr::across(dplyr::all_of(by)),
    match(.data$state, base_out_states), match(.data$count, count_states)
  )
  attr(out, "by") <- by
  out
}

#' Add run expectancy and run values to pitches
#'
#' Looks up each pitch's run expectancy before and after it in a matrix from
#' [re_count_matrix()], and adds:
#'
#' - `re_pre`: expected runs from the base-out state and count before the pitch.
#' - `re_post`: expected runs after it. If the plate appearance goes on, that's
#'   the same base-out state at the new count. If the pitch ended it, it's the
#'   base-out state after the play, at 0-0 for the next batter (0 once the
#'   inning has three outs).
#' - `run_value`: runs the pitch added (or cost): `re_post - re_pre`, plus the
#'   play's `runs` if the pitch ended the plate appearance.
#'
#' A pitch followed by a play during the plate appearance (a stolen base, a
#' wild pitch) is valued for the count change only; the play's own value isn't
#' included.
#'
#' @param pitches Pitches from [expand_pitches()], or any subset of them, plus
#'   any `by` columns of the matrix.
#' @param matrix A matrix from [re_count_matrix()].
#' @return `pitches` with `re_pre`, `re_post` and `run_value` added.
#' @export
add_pitch_run_values <- function(pitches, matrix) {
  by <- attr(matrix, "by")
  check_has_cols(pitches, c(by, "state_pre", "state_post", "count_pre", "count_post", "pa_end", "runs"))
  lookup <- matrix[c(by, "state", "count", "re")]
  key <- function(df, state, count) {
    k <- paste(df[[state]], df[[count]])
    for (b in rev(by)) k <- paste(df[[b]], k, sep = "|")
    k
  }
  re_of <- stats::setNames(lookup$re, key(lookup, "state", "count"))
  pitches$re_pre <- unname(re_of[key(pitches, "state_pre", "count_pre")])
  post_state <- ifelse(pitches$pa_end, pitches$state_post, pitches$state_pre)
  post_count <- ifelse(pitches$pa_end, "0-0", pitches$count_post)
  post <- pitches[by]
  post$s <- post_state
  post$c <- post_count
  pitches$re_post <- unname(re_of[key(post, "s", "c")])
  pitches$re_post[post_state == "3 outs"] <- 0
  pitches$re_pre[pitches$state_pre == "3 outs"] <- 0
  pitches$run_value <- pitches$re_post - pitches$re_pre + ifelse(pitches$pa_end, pitches$runs, 0)
  pitches
}
