# Batted-ball geometry from hit coordinates, measured the same way for Statcast and,
# later, minor-league play-by-play, so fielding ratings built on one apply to the other.

# Home plate in Statcast's hit-coordinate system (hc_x, hc_y), and feet per unit.
hc_home_x <- 125.42
hc_home_y <- 198.27
hc_feet_per_unit <- 2.5

#' Spray angle of a batted ball
#'
#' The direction from home plate to where the ball was fielded or landed, from
#' Statcast's hit coordinates (`hc_x`, `hc_y`).
#'
#' @param hc_x,hc_y Hit coordinates.
#' @return Degrees: 0 is straight up the middle, negative toward third base (the
#'   left-field line is about -45), positive toward first. `NA` where a
#'   coordinate is missing.
#' @export
spray_angle <- function(hc_x, hc_y) {
  atan2(hc_x - hc_home_x, hc_home_y - hc_y) * 180 / pi
}

#' Distance from home plate to where a batted ball was fielded or landed
#'
#' Straight-line distance in feet from Statcast's hit coordinates. It's where the
#' ball was first touched or came to rest, so it's shorter than Statcast's
#' `hit_distance_sc` for grounders that rolled, and close to it for caught fly
#' balls.
#'
#' @inheritParams spray_angle
#' @return Feet.
#' @export
coord_distance <- function(hc_x, hc_y) {
  hc_feet_per_unit * sqrt((hc_x - hc_home_x)^2 + (hc_home_y - hc_y)^2)
}

#' Exit-speed cutoffs, in mph, for the soft / medium / hard label
#' @export
hardness_cutoffs <- c(medium = 85, hard = 95)

#' A rough soft / medium / hard label from exit speed
#'
#' Mimics the label minor-league play-by-play records for each batted ball, so a
#' model built on MLB data uses only what the minors have. How the minor-league
#' label is really assigned is still to be checked against Triple-A games that
#' have both.
#'
#' @param launch_speed Exit speed in mph.
#' @param cutoffs Lower bounds of `"medium"` and `"hard"`.
#' @return A character vector: `"soft"`, `"medium"`, `"hard"` or `NA`.
#' @export
hardness_label <- function(launch_speed, cutoffs = hardness_cutoffs) {
  out <- rep(NA_character_, length(launch_speed))
  ok <- !is.na(launch_speed)
  out[ok] <- "soft"
  out[ok & launch_speed >= cutoffs[["medium"]]] <- "medium"
  out[ok & launch_speed >= cutoffs[["hard"]]] <- "hard"
  out
}

#' Statcast events of fielded balls, split into outs and not-outs
#'
#' An error counts as not an out (a missed out, as in Outs Above Average), and so
#' does a fielder's choice with no out recorded. Home runs and bunts aren't
#' listed: they aren't rated.
#' @export
fielded_events <- list(
  out = c(
    "field_out", "force_out", "grounded_into_double_play", "double_play",
    "triple_play", "sac_fly", "sac_fly_double_play", "fielders_choice_out"
  ),
  not_out = c("single", "double", "triple", "field_error", "fielders_choice")
)
