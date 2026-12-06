# Game state for Statcast pitches: the same columns the Retrosheet helpers
# add (base-out state, count, runs to the end of the inning, whether the
# half-inning finished), so re_count_matrix() and add_pitch_run_values() work on
# Statcast pitches unchanged.

#' Columns needed for statcast_game_state()
#'
#' ```r
#' pitches <- statcast_pitches(2023, cols = union(c("batter", "zone"), statcast_state_columns))
#' ```
#'
#' @export
statcast_state_columns <- c(
  "game_pk", "game_year", "inning", "inning_topbot", "at_bat_number", "pitch_number",
  "balls", "strikes", "outs_when_up", "on_1b", "on_2b", "on_3b",
  "bat_score", "post_bat_score", "post_home_score", "post_away_score",
  "description", "events"
)

# Statcast `description` values.
statcast_swings <- c(
  "swinging_strike", "swinging_strike_blocked", "foul", "foul_tip", "foul_bunt",
  "bunt_foul_tip", "missed_bunt", "hit_into_play", "swinging_pitchout", "foul_pitchout"
)
statcast_takes <- c("ball", "blocked_ball", "called_strike", "hit_by_pitch", "pitchout")

# Plate appearance results that don't make an out.
statcast_no_out_events <- c(
  "single", "double", "triple", "home_run", "walk", "intent_walk", "hit_by_pitch",
  "catcher_interf", "field_error"
)

#' Add game state to Statcast pitches
#'
#' Adds the columns the Retrosheet game-state helpers add, so
#' [re_count_matrix()] and [add_pitch_run_values()] work on Statcast pitches:
#'
#' - `on1_pre`, `on2_pre`, `on3_pre`, `bases_pre` (for example `"1_3"`),
#'   `outs_pre` and `state_pre` (for example `"1_3 2"`): before the pitch.
#' - `count_pre` (for example `"3-0"`) and `count_post`: the count before the
#'   pitch and at the next pitch of the plate appearance (`NA` for its last
#'   pitch).
#' - `pa_end`: the pitch is the plate appearance's last.
#' - `state_post`: on a plate appearance's last pitch, the base-out state the
#'   next batter starts with, or `"3 outs"`. On other pitches it's `state_pre`
#'   (runners moving during a plate appearance aren't credited to the pitch).
#' - `runs`: on a plate appearance's last pitch, runs scored from that pitch
#'   until the next plate appearance began; 0 on other pitches.
#' - `runs_roi`: runs from this pitch to the end of the half-inning.
#' - `inning_runs`, `inning_complete`: the half-inning's runs, and whether it
#'   reached three outs (not a walk-off or a game stopped mid-inning).
#' - `swing`: `TRUE` for a swing (swinging strike, foul, foul tip, ball in
#'   play, and the bunt and pitchout versions), `FALSE` for a take (ball,
#'   called strike, hit by pitch, pitchout), `NA` for automatic balls and
#'   strikes and intentional-walk pitches.
#'
#' Scores come from Statcast's `bat_score` on each pitch, so runs scored on a
#' wild pitch or stolen base count toward `runs_roi`.
#'
#' @param pitches Statcast pitches from [statcast_pitches()] with at least the
#'   [statcast_state_columns], and every pitch of each half-inning (load whole
#'   seasons and filter afterward).
#' @return `pitches`, in game order, with the new columns added.
#' @export
statcast_game_state <- function(pitches) {
  check_has_cols(pitches, statcast_state_columns)
  p <- dplyr::arrange(pitches, .data$game_pk, .data$at_bat_number, .data$pitch_number)

  p$on1_pre <- !is.na(p$on_1b)
  p$on2_pre <- !is.na(p$on_2b)
  p$on3_pre <- !is.na(p$on_3b)
  p$bases_pre <- paste0(
    ifelse(p$on1_pre, "1", "_"), ifelse(p$on2_pre, "2", "_"), ifelse(p$on3_pre, "3", "_")
  )
  p$outs_pre <- p$outs_when_up
  p$state_pre <- paste(p$bases_pre, p$outs_pre)
  p$count_pre <- paste(p$balls, p$strikes, sep = "-")

  # How each game ended, to tell a walk-off from a finished half-inning.
  finals <- dplyr::summarise(
    p,
    final_home = max(.data$post_home_score), final_away = max(.data$post_away_score),
    .by = "game_pk"
  )
  p <- dplyr::left_join(p, finals, by = "game_pk")

  p <- dplyr::mutate(
    p,
    pa_end = dplyr::row_number() == dplyr::n(),
    count_post = ifelse(.data$pa_end, NA_character_, dplyr::lead(.data$count_pre)),
    .by = c("game_pk", "at_bat_number")
  )
  p <- dplyr::mutate(
    p,
    end_score = max(.data$post_bat_score),
    next_score = dplyr::lead(.data$bat_score, default = dplyr::last(.data$end_score)),
    next_state = dplyr::lead(.data$state_pre),
    last_of_half = dplyr::row_number() == dplyr::n(),
    start_score = dplyr::first(.data$bat_score),
    inning_runs = dplyr::last(.data$end_score) - .data$start_score,
    .by = c("game_pk", "inning", "inning_topbot")
  )
  # A half-inning that isn't the game's last always reached three outs. For the
  # game's last:
  # - a bottom half the home team started level or behind and won is a
  #   walk-off: incomplete;
  # - a top half of the 9th or later with the home team ahead, or a bottom half
  #   with the home team behind, ended the game normally: complete (its last
  #   play may be a hit with a runner thrown out);
  # - otherwise (shortened or stopped games, extra-inning losses at home), it's
  #   complete if its last plate appearance made the third out.
  game_last <- p[p$last_of_half, c("game_pk", "at_bat_number", "inning", "inning_topbot", "outs_when_up",
                                   "events", "start_score", "final_home", "final_away")]
  game_last <- dplyr::slice_max(game_last, .data$at_bat_number, n = 1, by = "game_pk")
  outs_made <- ifelse(
    game_last$events == "triple_play", 3L,
    ifelse(grepl("double_play", game_last$events), 2L, 1L)
  )
  third_out <- !is.na(game_last$events) & !game_last$events %in% statcast_no_out_events &
    game_last$outs_when_up + outs_made >= 3
  bottom <- game_last$inning_topbot == "Bot"
  walk_off <- bottom & game_last$start_score <= game_last$final_away & game_last$final_home > game_last$final_away
  normal_end <- game_last$inning >= 9 & ifelse(
    bottom, game_last$final_home < game_last$final_away, game_last$final_home > game_last$final_away
  )
  game_last$complete <- !walk_off & (normal_end | third_out)
  incomplete <- game_last[!game_last$complete, c("game_pk", "inning", "inning_topbot")]
  incomplete$inning_complete <- FALSE
  p <- dplyr::left_join(p, incomplete, by = c("game_pk", "inning", "inning_topbot"))
  p$inning_complete[is.na(p$inning_complete)] <- TRUE

  p$runs_roi <- p$end_score - p$bat_score
  p$runs <- ifelse(p$pa_end, p$next_score - p$bat_score, 0L)
  p$state_post <- ifelse(
    !p$pa_end, p$state_pre,
    ifelse(!p$last_of_half, p$next_state, ifelse(p$inning_complete, "3 outs", NA_character_))
  )
  p$swing <- ifelse(
    p$description %in% statcast_swings, TRUE,
    ifelse(p$description %in% statcast_takes, FALSE, NA)
  )

  drop <- c("final_home", "final_away", "start_score", "end_score", "next_score", "next_state", "last_of_half")
  tibble::as_tibble(p[setdiff(names(p), drop)])
}

#' What happened on a Statcast pitch
#'
#' The Statcast version of [pitch_result()], with the same labels: `"Ball"`,
#' `"Called strike"`, `"Hit by pitch"`, `"Put in play"`, `"Foul"` (including
#' foul tips and foul bunts), `"Swinging strike"` (including missed bunts) and
#' `"Other"` (automatic balls and strikes, intentional-walk pitches).
#'
#' @param description Statcast's `description` column.
#' @return A character vector the same length as `description`.
#' @export
statcast_pitch_result <- function(description) {
  out <- rep("Other", length(description))
  out[description %in% c("ball", "blocked_ball", "pitchout")] <- "Ball"
  out[description == "called_strike"] <- "Called strike"
  out[description == "hit_by_pitch"] <- "Hit by pitch"
  out[description == "hit_into_play"] <- "Put in play"
  out[description %in% c("foul", "foul_tip", "foul_bunt", "bunt_foul_tip", "foul_pitchout")] <- "Foul"
  out[description %in% c("swinging_strike", "swinging_strike_blocked", "missed_bunt", "swinging_pitchout")] <- "Swinging strike"
  out
}
