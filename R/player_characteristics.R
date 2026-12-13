# Player characteristics for the zone model: measurable traits of each pitcher
# and batter (a pitcher's zone rate, a batter's chase rate, ...) that explain
# why one player's pitches differ from another's.
#
# Every characteristic is a mean of some value over the pitches that qualify,
# so each one is stored as a sum and a number of pitches. That keeps seasons
# easy to combine and to shrink toward the league average.
#
# A season's characteristics come only from EARLIER seasons, so they never
# include the pitch being predicted.

# Statcast `description` values for a swing that missed.
statcast_whiffs <- c("swinging_strike", "swinging_strike_blocked", "missed_bunt", "foul_tip")

# Each characteristic: `value` (what is averaged) and `where` (which pitches
# count), as expressions over the columns of the all-pitches dataset. A
# pitch counts if `where` is true and `value` is not missing. Walk and
# strikeout rates count plate appearances, which are the pitches that have an
# `events` value.
pitcher_characteristics <- list(
  zone_rate = list(value = rlang::expr(in_strike_zone), where = rlang::expr(TRUE)),
  zone_rate_hitters = list(value = rlang::expr(in_strike_zone), where = rlang::expr(balls > strikes)),
  zone_rate_ahead = list(value = rlang::expr(in_strike_zone), where = rlang::expr(balls < strikes)),
  zone_rate_three_balls = list(value = rlang::expr(in_strike_zone), where = rlang::expr(balls == 3)),
  first_pitch_zone = list(value = rlang::expr(in_strike_zone), where = rlang::expr(count_pre == "0-0")),
  velocity = list(value = rlang::expr(release_speed), where = rlang::expr(TRUE)),
  fastball_share = list(value = rlang::expr(pitch_type %in% c("FF", "SI", "FT", "FA")), where = rlang::expr(!is.na(pitch_type))),
  heart_share = list(value = rlang::expr(zone == 5), where = rlang::expr(TRUE)),
  walk_rate = list(value = rlang::expr(events == "walk"), where = rlang::expr(!is.na(events))),
  strikeout_rate = list(value = rlang::expr(events %in% c("strikeout", "strikeout_double_play")), where = rlang::expr(!is.na(events)))
)

batter_characteristics <- list(
  chase_rate = list(value = rlang::expr(swing), where = rlang::expr(!in_strike_zone)),
  zone_swing_rate = list(value = rlang::expr(swing), where = rlang::expr(in_strike_zone)),
  zone_contact_rate = list(value = rlang::expr(!(description %in% statcast_whiffs)), where = rlang::expr(in_strike_zone & swing)),
  swing_rate_hitters = list(value = rlang::expr(swing), where = rlang::expr(balls > strikes)),
  swing_rate_three_balls = list(value = rlang::expr(swing), where = rlang::expr(balls == 3)),
  zone_height = list(value = rlang::expr(sz_top - sz_bot), where = rlang::expr(TRUE)),
  contact_quality = list(value = rlang::expr(estimated_woba_using_speedangle), where = rlang::expr(TRUE)),
  walk_rate = list(value = rlang::expr(events == "walk"), where = rlang::expr(!is.na(events))),
  strikeout_rate = list(value = rlang::expr(events %in% c("strikeout", "strikeout_double_play")), where = rlang::expr(!is.na(events)))
)

# Traits for the swing model: how often a swing connects and how hard the ball
# is hit. Kept apart from the zone model's, so that model doesn't change.
swing_traits_in_play <- list(
  contact_quality = list(value = rlang::expr(estimated_woba_using_speedangle), where = rlang::expr(description == "hit_into_play")),
  home_run_rate = list(value = rlang::expr(events == "home_run"), where = rlang::expr(description == "hit_into_play")),
  hard_hit_rate = list(value = rlang::expr(launch_speed >= 95), where = rlang::expr(description == "hit_into_play"))
)

#' The traits measured for the swing model
#'
#' Batters: `contact_rate` (swings that didn't miss), `contact_quality`
#' (expected wOBA of balls in play), `home_run_rate` and `hard_hit_rate` (95 mph
#' or more) on balls in play. Pitchers: `whiff_rate` and the same three, allowed.
#'
#' @param role `"pitcher"` or `"batter"`.
#' @return A list of traits to give [player_season_stats()] and
#'   [prior_characteristics()].
#' @export
swing_characteristics <- function(role = c("pitcher", "batter")) {
  role <- match.arg(role)
  connects <- if (role == "batter") {
    list(contact_rate = list(value = rlang::expr(!(description %in% statcast_whiffs)), where = rlang::expr(swing)))
  } else {
    list(whiff_rate = list(value = rlang::expr(description %in% statcast_whiffs), where = rlang::expr(swing)))
  }
  c(connects, swing_traits_in_play)
}

characteristics_for <- function(role) {
  role <- match.arg(role, c("pitcher", "batter"))
  if (role == "pitcher") pitcher_characteristics else batter_characteristics
}

#' Names of the characteristics measured for each role
#'
#' @param role `"pitcher"` or `"batter"`.
#' @return A character vector.
#' @export
characteristic_names <- function(role = c("pitcher", "batter")) {
  names(characteristics_for(match.arg(role)))
}

#' Each player's characteristics, season by season
#'
#' For every pitcher or batter and season, adds up each characteristic as a
#' sum (`<name>_sum`) and the number of pitches it was measured on
#' (`<name>_n`), so `sum / n` is the season's value. Pitchers' characteristics
#' are `zone_rate` (and in hitter's counts, when ahead, and with three balls),
#' `first_pitch_zone`, `velocity`, `fastball_share`, `heart_share`,
#' `walk_rate` and `strikeout_rate`. Batters' are `chase_rate`,
#' `zone_swing_rate`, `zone_contact_rate`, `swing_rate_hitters`,
#' `swing_rate_three_balls`, `zone_height`, `contact_quality`, `walk_rate`
#' and `strikeout_rate`.
#'
#' @param pitches Pitches from the all-pitches dataset (project step 5) with
#'   `season`, the player's ID, `balls`, `strikes`, `count_pre`,
#'   `in_strike_zone`, `swing`, `description`, `events`, `pitch_type`,
#'   `release_speed`, `zone`, `sz_top`, `sz_bot` and
#'   `estimated_woba_using_speedangle`.
#' @param role `"pitcher"` or `"batter"`.
#' @param traits What to measure, by default the zone model's traits; see also
#'   [swing_characteristics()].
#' @return A tibble with one row per player and season: the player's ID,
#'   `season`, `pitches`, and the `_sum` and `_n` columns.
#' @export
player_season_stats <- function(pitches, role = c("pitcher", "batter"), traits = NULL) {
  role <- match.arg(role)
  specs <- if (is.null(traits)) characteristics_for(role) else traits
  aggregates <- list(pitches = rlang::expr(dplyr::n()))
  for (name in names(specs)) {
    value <- specs[[name]]$value
    where <- specs[[name]]$where
    aggregates[[paste0(name, "_sum")]] <- rlang::expr(sum(as.numeric(!!value) * as.numeric(!!where), na.rm = TRUE))
    aggregates[[paste0(name, "_n")]] <- rlang::expr(sum(((!!where) & !is.na(!!value)) %in% TRUE))
  }
  dplyr::summarise(pitches, !!!aggregates, .by = dplyr::all_of(c(role, "season")))
}

#' Each player's characteristics from their earlier seasons
#'
#' For each season, combines the player's previous `window` seasons into one
#' value per characteristic, shrunk toward the league average of those same
#' seasons: `(sum + k * league) / (n + k)`. A player with few pitches is pulled
#' toward the league; one with many keeps their own rate. A season only ever
#' sees seasons before it, so nothing from the season itself leaks in.
#'
#' The first season in `stats` has no earlier seasons and gets no rows. A
#' player with no history gets the league average and `has_history = FALSE`.
#'
#' @param stats Season totals from [player_season_stats()].
#' @param role `"pitcher"` or `"batter"`, as given to [player_season_stats()].
#' @param window How many earlier seasons to use.
#' @param k How many pitches' worth of weight the league average gets, `0` for
#'   no shrinkage.
#' @param traits The traits given to [player_season_stats()], if not the zone
#'   model's.
#' @return A tibble with one row per player and season: the player's ID,
#'   `season`, `n_prior` (pitches in the earlier seasons), `has_history`, and
#'   one column per characteristic.
#' @export
prior_characteristics <- function(stats, role = c("pitcher", "batter"), window = 3, k = 100, traits = NULL) {
  role <- match.arg(role)
  names_ <- names(if (is.null(traits)) characteristics_for(role) else traits)
  seasons <- sort(unique(stats$season))
  out <- list()
  for (s in seasons) {
    history <- stats[stats$season >= s - window & stats$season < s, ]
    if (nrow(history) == 0) next
    players <- tibble::tibble(!!role := unique(stats[[role]][stats$season == s]))
    by_player <- dplyr::summarise(
      history,
      dplyr::across(dplyr::all_of(c("pitches", paste0(names_, "_sum"), paste0(names_, "_n"))), sum),
      .by = dplyr::all_of(role)
    )
    rows <- dplyr::left_join(players, by_player, by = role)
    rows[is.na(rows)] <- 0
    result <- tibble::tibble(!!role := rows[[role]], season = s, n_prior = rows$pitches, has_history = rows$pitches > 0)
    for (name in names_) {
      league <- sum(history[[paste0(name, "_sum")]]) / sum(history[[paste0(name, "_n")]])
      num <- rows[[paste0(name, "_sum")]]
      n <- rows[[paste0(name, "_n")]]
      value <- (num + k * league) / (n + k)
      value[n + k == 0] <- league
      result[[name]] <- value
    }
    out[[length(out) + 1]] <- result
  }
  dplyr::bind_rows(out)
}
