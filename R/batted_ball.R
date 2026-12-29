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

#' The field zone a batted ball falls in
#'
#' Spray angle is cut into bins (balls beyond the end bins go in them).
#' Grounders are zoned by spray angle only, since where a grounder was picked up
#' says little about who should have fielded it; other balls also by distance, in
#' rings.
#'
#' @inheritParams hardness_label
#' @param spray_angle Degrees, from [spray_angle()].
#' @param distance Feet, from [coord_distance()].
#' @param bb_type Statcast ball type: `"ground_ball"`, `"line_drive"`,
#'   `"fly_ball"` or `"popup"`.
#' @param angle_width Width of a spray bin, in degrees.
#' @param ring_width Width of a distance ring, in feet.
#' @param max_distance Balls this far or farther share the last ring.
#' @return A character vector such as `"s-20|r150"` (spray bin starting at -20
#'   degrees, ring starting at 150 feet) or `"s-20"` for a grounder.
#' @export
zone_id <- function(spray_angle, distance, bb_type, angle_width = 5, ring_width = 30, max_distance = 450) {
  edge <- 45
  a <- pmin(pmax(spray_angle, -edge), edge - 1e-9)
  s <- floor(a / angle_width) * angle_width
  r <- floor(pmin(distance, max_distance - 1e-9) / ring_width) * ring_width
  out <- ifelse(bb_type == "ground_ball", paste0("s", s), paste0("s", s, "|r", r))
  out[is.na(spray_angle) | is.na(bb_type) | (is.na(distance) & bb_type != "ground_ball")] <- NA_character_
  out
}

#' The spray bin part of a zone
#' @keywords internal
zone_spray <- function(zone) sub("\\|.*", "", zone)

#' Who played each position, one row per ball and position
#'
#' @param balls Balls in play with `pitcher` and `fielder_2` to `fielder_9`.
#' @param key Columns that identify a ball.
#' @return A tibble with `key`, `position` (1-9, integer) and `fielder_id`.
#' @export
fielders_long <- function(balls, key = c("game_pk", "at_bat_number", "pitch_number")) {
  wide <- balls[, c(key, "pitcher", paste0("fielder_", 2:9))]
  names(wide) <- c(key, paste0("p", 1:9))
  long <- tidyr::pivot_longer(wide, dplyr::all_of(paste0("p", 1:9)), names_to = "position", values_to = "fielder_id")
  long$position <- as.integer(sub("p", "", long$position))
  long$fielder_id <- as.integer(long$fielder_id)
  long
}
