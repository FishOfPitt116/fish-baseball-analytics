# Shapes the results into what the demo app loads. Used by export_data.R; tested
# by tests/testthat/test-app-data.R.

#' Lay out the decision results for the demo app
#'
#' The app repeats compare_decisions() in the browser, so it needs each
#' batter's `p` in every state and `q` in every scenario, plus what each state's
#' results are worth. No pitch data goes in.
#'
#' @param decisions One row per batter, state and scenario: `batter`,
#'   `batter_name`, `has_history`, `state`, `scenario`, `p`, `q`, `low`, `high`.
#' @param states One row per base-out state: `state`, `value_if_strike`,
#'   `value_if_ball`, `gain`, `cost`.
#' @param teams Team abbreviations named by batter ID (see
#'   `latest_team()`). A batter without one gets `""`.
#' @param zone Output of `zone_parts()`, for choosing a pitcher.
#' @param pitchers The pitchers of `zone`, in order: `pitcher`, `name`,
#'   `p_throws`, `team`.
#' @return A list ready for JSON: `scenarios`, `states`, and `batters` sorted by
#'   name. Each batter's `p` follows the order of `states`, `q` that of
#'   `scenarios`, and `low` and `high` are one list per scenario, by state.
build_app_data <- function(decisions, states, teams = character(), zone = NULL, pitchers = NULL,
                           digits = 5) {
  scenarios <- c("as_3_0", "as_2_0", "as_3_1")
  n_states <- nrow(states)
  batters <- lapply(split(decisions, decisions$batter), function(rows) {
    at <- lapply(scenarios, function(s) {
      one <- rows[rows$scenario == s, ]
      i <- match(states$state, one$state)
      if (anyNA(i) || nrow(one) != n_states) {
        stop("Batter ", rows$batter[1], " doesn't have every state and scenario once.", call. = FALSE)
      }
      one[i, ]
    })
    column <- function(name) lapply(at, function(x) I(round(x[[name]], digits)))
    list(
      id = as.integer(rows$batter[1]),
      name = rows$batter_name[1],
      has_history = rows$has_history[1],
      team = unname(dplyr::coalesce(teams[as.character(rows$batter[1])], "")),
      p = I(round(at[[1]]$p, digits)),
      q = I(vapply(at, function(x) round(x$q[1], digits), numeric(1))),
      low = column("low"),
      high = column("high")
    )
  })
  batters <- unname(batters)
  batters <- batters[order(vapply(batters, `[[`, "", "name"))]
  columns <- c("state", "value_if_strike", "value_if_ball", "gain", "cost")
  states <- as.data.frame(states)[columns]
  states[-1] <- round(states[-1], digits)
  out <- list(scenarios = scenarios, states = states, batters = batters)
  if (is.null(zone)) return(out)
  out$batters <- lapply(batters, function(b) c(b, list(zone = I(round(unname(zone$batter[as.character(b$id), ]), digits)))))
  out$zone_state <- I(round(zone$state, digits))
  out$pitchers <- lapply(order(pitchers$name), function(i) {
    list(
      id = as.integer(pitchers$pitcher[i]), name = pitchers$name[i],
      team = dplyr::coalesce(pitchers$team[i], ""),
      hand = if (pitchers$p_throws[i] == "L") 0L else 1L, # its place in a batter's `zone`
      zone = round(zone$pitcher[i], digits)
    )
  })
  out
}

#' Which batters the demo app lists
#'
#' A batter with no earlier seasons is treated as an average hitter, which
#' misleads for pitchers and for rookies who barely played. So the list keeps
#' batters with history, plus those without it who saw at least `min_seen`
#' pitches and threw fewer than they saw (a regular, not a pitcher).
#'
#' @param decisions As for [build_app_data()]: `batter`, `has_history`.
#' @param pitches Statcast pitches of the season shown: `batter`, `pitcher`.
#' @param min_seen Pitches seen for a batter without history to be listed.
#' @return The batter IDs to list.
site_batters <- function(decisions, pitches, min_seen = 400) {
  batters <- decisions[!duplicated(decisions$batter), c("batter", "has_history")]
  id <- as.character(batters$batter)
  seen <- table(as.character(pitches$batter))[id]
  thrown <- table(as.character(pitches$pitcher))[id]
  seen[is.na(seen)] <- 0
  thrown[is.na(thrown)] <- 0
  keep <- batters$has_history | (seen >= min_seen & thrown < seen)
  batters$batter[as.vector(keep)]
}

#' The team each player last played for
#'
#' @param pitches Statcast pitches: `batter` or `pitcher`, `game_date`,
#'   `game_pk`, `home_team`, `away_team`, `inning_topbot`.
#' @param role Whose team: `"batter"` or `"pitcher"`.
#' @return Team abbreviations named by player ID.
latest_team <- function(pitches, role = c("batter", "pitcher")) {
  role <- match.arg(role)
  last <- pitches[order(pitches[[role]], pitches$game_date, pitches$game_pk), ]
  last <- last[!duplicated(last[[role]], fromLast = TRUE), ]
  # The visitors bat in the top of an inning.
  away <- (last$inning_topbot == "Top") == (role == "batter")
  stats::setNames(ifelse(away, last$away_team, last$home_team), last[[role]])
}

#' Split the zone model's chance into batter, state and pitcher pieces
#'
#' The model adds its inputs up on the log-odds scale, so for one setting of
#' the rest of the situation, `qlogis(p)` is a batter's piece (which depends on
#' the pitcher's hand) plus a state's plus a pitcher's. The app adds them back
#' up for any matchup.
#'
#' @param chance Function from a data frame of matchups to their chances.
#' @param batters Batter IDs.
#' @param pitchers Data frame with `pitcher` and `p_throws`.
#' @param states Base-out states, such as `"_2_ 1"`.
#' @param stands Function of `batter` and `p_throws` giving the batter's side.
#' @param situation Named list of the other inputs, held fixed.
#' @return A list: `batter` (matrix, one row per batter, columns `L` and `R`
#'   for the pitcher's hand), `state` and `pitcher` (one number each).
zone_parts <- function(chance, batters, pitchers, states, stands, situation = list()) {
  logit <- function(batter, pitcher, p_throws, stand, state) {
    rows <- tibble::tibble(
      batter = batter, pitcher = pitcher, p_throws = p_throws, stand = stand,
      bases_pre = substr(state, 1, 3), outs_pre = as.integer(substr(state, 5, 5))
    )
    for (name in names(situation)) rows[[name]] <- situation[[name]]
    stats::qlogis(chance(rows))
  }
  b0 <- batters[1]
  k0 <- pitchers$pitcher[1]
  s0 <- states[1]
  batter <- vapply(c(L = "L", R = "R"), function(hand) {
    logit(batters, k0, hand, stands(batters, rep(hand, length(batters))), s0)
  }, numeric(length(batters)))
  batter <- matrix(batter, ncol = 2, dimnames = list(batters, c("L", "R")))
  state <- logit(b0, k0, "R", "R", states) - logit(b0, k0, "R", "R", s0)
  # Each pitcher against the first one, throwing with the same hand.
  pitcher <- logit(b0, pitchers$pitcher, pitchers$p_throws, "R", s0) - logit(b0, k0, pitchers$p_throws, "R", s0)
  list(batter = batter, state = unname(state), pitcher = unname(pitcher))
}
