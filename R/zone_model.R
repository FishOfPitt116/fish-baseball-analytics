# Helpers for modelling where a pitcher throws: whether a pitch is in the
# strike zone, from what is known before the pitch (the batter, the pitcher and
# the game situation).

#' Is the pitch in the strike zone?
#'
#' A pitch is in the zone if any part of the ball touches it, which is how the
#' rulebook (and the automated ball-strike system) defines a strike. The zone
#' is the plate's width (17 inches) and the batter's zone from `sz_bot` to
#' `sz_top`, each widened by the ball's radius (a ball is about 2.9 inches
#' across).
#'
#' Statcast's own `zone` (1-9) gives almost the same answer: the two differ on
#' under 0.1% of 2016-2025 pitches. This one is worked out from the location,
#' so the zone can be changed, for example to a different height.
#'
#' @param plate_x Where the pitch crossed the plate, in feet from its middle.
#' @param plate_z Height of the pitch at the plate, in feet.
#' @param sz_bot,sz_top Bottom and top of the batter's zone, in feet.
#' @param ball_radius The ball's radius, in feet.
#' @return `TRUE` or `FALSE` for each pitch, `NA` if the location or the
#'   batter's zone is missing.
#' @export
in_strike_zone <- function(plate_x, plate_z, sz_bot, sz_top, ball_radius = 1.45 / 12) {
  half_plate <- 17 / 24
  inside <- abs(plate_x) <= half_plate + ball_radius &
    plate_z >= sz_bot - ball_radius &
    plate_z <= sz_top + ball_radius
  # `NA & FALSE` is FALSE in R: a missing location is unknown, never a ball.
  inside[is.na(plate_x) | is.na(plate_z) | is.na(sz_bot) | is.na(sz_top)] <- NA
  inside
}

#' Which pitches the zone model should leave out, and why
#'
#' The zone model is about a pitcher choosing where to throw a pitch that is
#' a real attempt at the zone, so it leaves out pitches thrown for other
#' reasons:
#'
#' - `"intentional walk"`: every pitch of a plate appearance that ended in an
#'   intentional walk, whether thrown or (from 2023) automatic balls.
#' - `"no batter decision"`: automatic balls and strikes (pitch-clock
#'   violations), which have no swing or take.
#' - `"pitchout"`: thrown out of the zone on purpose.
#' - `"no location"`: Statcast has no location or batter zone for the pitch.
#'
#' A pitch that fits more than one reason gets the first in this list.
#'
#' @param pitches Statcast pitches with game state (see [statcast_game_state()])
#'   and `description`, `events`, `swing`, `plate_x`, `plate_z`, `sz_bot` and
#'   `sz_top`.
#' @return A character vector: the reason each pitch is left out, or `NA` if it
#'   is kept.
#' @export
zone_model_exclusion <- function(pitches) {
  check_has_cols(pitches, c(
    "game_pk", "at_bat_number", "description", "events", "swing",
    "plate_x", "plate_z", "sz_bot", "sz_top"
  ))
  ibb <- dplyr::mutate(
    pitches[c("game_pk", "at_bat_number", "events")],
    intentional = any(.data$events %in% "intent_walk"),
    .by = c("game_pk", "at_bat_number")
  )$intentional
  located <- !is.na(in_strike_zone(pitches$plate_x, pitches$plate_z, pitches$sz_bot, pitches$sz_top))

  dplyr::case_when(
    ibb ~ "intentional walk",
    is.na(pitches$swing) ~ "no batter decision",
    pitches$description %in% c("pitchout", "swinging_pitchout", "foul_pitchout") ~ "pitchout",
    !located ~ "no location",
    .default = NA_character_
  )
}
