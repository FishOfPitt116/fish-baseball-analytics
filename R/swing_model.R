# What a swing produces and what each result is worth on a 3-0 pitch.
#
# A swing at any count can stand in for a 3-0 swing: only its result carries
# over, priced as if it had happened on 3-0.

#' The results a swing is sorted into
#'
#' @export
swing_results <- c("foul_or_miss", "out", "single", "extra_base", "home_run")

#' What a swing produced
#'
#' `"foul_or_miss"` (a strike, whatever it did to the at-bat), `"out"` (any ball
#' in play that isn't a hit, including double plays, sacrifice flies and
#' errors), `"single"`, `"extra_base"` (double or triple) or `"home_run"`.
#'
#' @param description,events Statcast's columns.
#' @return A factor with levels [swing_results]; `NA` for takes, bunts,
#'   pitchouts and catcher's interference.
#' @export
swing_result <- function(description, events) {
  events <- rep_len(as.character(events), length(description))
  out <- rep(NA_character_, length(description))
  out[description %in% c("foul", "foul_tip", "swinging_strike", "swinging_strike_blocked")] <- "foul_or_miss"
  in_play <- description == "hit_into_play" & !grepl("^sac_bunt|^catcher_interf", events)
  in_play <- in_play & !is.na(events)
  out[in_play] <- "out"
  out[in_play & events == "single"] <- "single"
  out[in_play & events %in% c("double", "triple")] <- "extra_base"
  out[in_play & events == "home_run"] <- "home_run"
  factor(out, levels = swing_results)
}

#' What each swing result is worth on a 3-0 pitch, by base-out state
#'
#' A foul or miss moves the count to 3-1. Every other result is worth what balls
#' in play of that kind produced from that state, at any count: the runs that
#' scored plus the next batter's expected runs, less the expected runs at 3-0.
#' Averaging what happened takes in double plays, sacrifice flies and how far
#' runners usually move.
#'
#' @param in_play Balls in play with `state_pre`, `state_post`, `runs`,
#'   `inning_complete` (from [statcast_game_state()]) and `result` (from
#'   [swing_result()]). Incomplete half-innings are left out.
#' @param matrix A run expectancy matrix from [re_count_matrix()], not grouped.
#' @return A tibble with one row per base-out state and result: `state`,
#'   `result`, `value` (runs gained or lost from 3-0, `NA` if it never
#'   happened) and `pitches` (balls in play behind it).
#' @export
price_swing_results <- function(in_play, matrix) {
  check_has_cols(in_play, c("state_pre", "state_post", "runs", "inning_complete", "result"))
  re_of <- stats::setNames(matrix$re, paste(matrix$state, matrix$count))
  used <- in_play[in_play$inning_complete %in% TRUE & !in_play$result %in% "foul_or_miss", ]
  after <- unname(re_of[paste(used$state_post, "0-0")])
  after[used$state_post == "3 outs"] <- 0
  used$value <- after + used$runs - unname(re_of[paste(used$state_pre, "3-0")])
  used$result <- as.character(used$result)
  observed <- dplyr::summarise(used, value = mean(.data$value), pitches = dplyr::n(), .by = c("state_pre", "result"))

  grid <- cross_rows(tibble::tibble(state = base_out_states), tibble::tibble(result = swing_results))
  out <- dplyr::left_join(grid, observed, by = c("state" = "state_pre", "result" = "result"))
  strike <- out$result == "foul_or_miss"
  out$value[strike] <- unname(re_of[paste(out$state[strike], "3-1")] - re_of[paste(out$state[strike], "3-0")])
  out$pitches[is.na(out$pitches)] <- 0L
  out
}
