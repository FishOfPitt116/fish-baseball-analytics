# Baseball Savant leaderboards: small season-level tables, fetched straight from
# Savant and cached. This is MLB Advanced Media data: cache it, never commit it.

oaa_url <- "https://baseballsavant.mlb.com/leaderboard/outs_above_average"

# Positions the Outs Above Average leaderboard covers, with Savant's codes.
# Catchers have no Outs Above Average. "all" is each player's total.
oaa_positions <- c(all = "", `1B` = "3", `2B` = "4", `3B` = "5", SS = "6", LF = "7", CF = "8", RF = "9")

# Fields every row of Savant's data must have, and the columns they become.
oaa_fields <- c(
  entity_id = "player_id",
  entity_name = "name_full",
  display_team_name = "team",
  n_teams = "n_teams",
  primary_pos_formatted = "primary_position",
  n = "opportunities",
  outs_above_average = "oaa",
  fielding_runs_prevented = "fielding_runs_prevented",
  outs_above_average_infront = "oaa_in_front",
  outs_above_average_lateral = "oaa_lateral",
  outs_above_average_lateral_toward3bline = "oaa_toward_3b",
  outs_above_average_lateral_toward1bline = "oaa_toward_1b",
  outs_above_average_behind = "oaa_behind",
  outs_above_average_rhh = "oaa_vs_rhh",
  outs_above_average_lhh = "oaa_vs_lhh",
  n_infront = "n_in_front",
  n_lateral = "n_lateral",
  n_lateral_toward3bline = "n_toward_3b",
  n_lateral_toward1bline = "n_toward_1b",
  n_behind = "n_behind",
  n_rhh = "n_vs_rhh",
  n_lhh = "n_vs_lhh",
  actual_success_rate = "success_rate",
  adj_estimated_success_rate = "expected_success_rate",
  diff_success_rate = "success_rate_diff"
)

#' Outs Above Average, from Baseball Savant's leaderboard
#'
#' One row per player, season and position, for every fielder who had a
#' chance (no playing-time minimum), from Savant's Outs Above Average
#' leaderboard. Catchers aren't covered.
#'
#' Each season holds every player's total (`position == "all"`) and his numbers
#' at each of the seven positions he played, so a player who played shortstop
#' and second base has three rows. **Compare a rating built at one position with
#' that position's rows, not the totals.**
#'
#' Columns:
#' - `season`, `player_id` (MLB ID, as in [statcast_pitches()] and
#'   [player_ids()]), `name_last`, `name_first`, `name` ("First Last").
#' - `team` (`NA` for players with more than one team that season), `n_teams`.
#' - `position` (the position the row covers, or `"all"`), `primary_position`.
#' - `opportunities`: plays the fielder had a chance at.
#' - `oaa`, `fielding_runs_prevented`: whole numbers, as Savant publishes them.
#' - Splits by direction (`oaa_in_front`, `oaa_lateral`, `oaa_toward_3b`,
#'   `oaa_toward_1b`, `oaa_behind`) and batter hand (`oaa_vs_rhh`,
#'   `oaa_vs_lhh`), each with its opportunities (`n_in_front`, ...,
#'   `n_vs_lhh`).
#' - `success_rate`, `expected_success_rate`, `success_rate_diff`: shares, for
#'   example 0.727.
#' - `downloaded`: the date the season was fetched.
#'
#' OAA is measured against league-wide expected outs, not against the average
#' fielder at each position, so a position's players needn't sum to zero (center
#' fielders as a group come out well ahead); the totals across everyone do.
#'
#' Each season takes 8 requests to Savant, about 5 seconds apart, the first
#' time; after that it's read from the cache. Savant revises past seasons when it
#' updates its models; use `refresh = TRUE` to fetch them again.
#'
#' @param seasons Seasons, 2016 on.
#' @param position `"all"`, or one or more of `"1B"`, `"2B"`, `"3B"`, `"SS"`,
#'   `"LF"`, `"CF"`, `"RF"`.
#' @param cols Columns to keep, or `NULL` for all of them.
#' @param refresh Download the seasons again.
#' @return A tibble.
#' @export
#' @examples
#' \dontrun{
#' ss <- oaa_leaderboard(2016:2025, position = "SS", cols = c("season", "player_id", "name", "opportunities", "oaa"))
#' }
oaa_leaderboard <- function(seasons, position = "all", cols = NULL, refresh = FALSE) {
  seasons <- check_seasons(seasons, 2016, "Savant's Outs Above Average")
  bad <- setdiff(position, names(oaa_positions))
  if (length(position) == 0 || length(bad) > 0) {
    stop(
      "`position` must be any of ", paste0('"', names(oaa_positions), '"', collapse = ", "),
      ". Not available: ", paste(bad, collapse = ", "),
      call. = FALSE
    )
  }
  for (season in seasons) {
    if (refresh || !cache_exists("savant", "oaa", season)) {
      message("Downloading Savant's Outs Above Average for ", season, "...")
      cache_write(oaa_fetch_season(season), "savant", "oaa", season)
    }
  }
  out <- cache_read("savant", "oaa", seasons)
  out <- out[out$position %in% position, , drop = FALSE]
  if (!is.null(cols)) {
    unknown <- setdiff(cols, names(out))
    if (length(unknown) > 0) {
      stop("Unknown column(s) for Savant OAA: ", paste(unknown, collapse = ", "), call. = FALSE)
    }
    out <- out[, cols, drop = FALSE]
  }
  out
}

#' Fetch one season: every player's total and each position, politely
#' @keywords internal
oaa_fetch_season <- function(season, pause = getOption("fishball.savant_pause", 5)) {
  downloaded <- Sys.Date()
  parts <- list()
  for (i in seq_along(oaa_positions)) {
    if (i > 1 && pause > 0) Sys.sleep(pause)
    pos <- names(oaa_positions)[i]
    url <- sprintf(
      "%s?type=Fielder&year=%d&team=&range=year&min=0&pos=%s&roles=&viz=show",
      oaa_url, season, oaa_positions[[i]]
    )
    what <- sprintf("Savant's Outs Above Average for %d (%s)", season, pos)
    dest <- tempfile(fileext = ".html")
    fb_download(url, dest, what = what)
    rows <- oaa_parse_page(dest, what)
    unlink(dest)
    if (nrow(rows) == 0) stop(what, " came back with no players.", call. = FALSE)
    parts[[pos]] <- oaa_tidy(rows, season, pos, downloaded)
  }
  dplyr::bind_rows(parts)
}

#' Read the data embedded in a Savant leaderboard page
#'
#' The page carries the table as `var data = [...]`, which has more than the
#' CSV download: opportunity counts and unrounded success rates.
#'
#' @param path A saved leaderboard page.
#' @param what Description used in errors.
#' @return A data frame of the raw fields, all character.
#' @keywords internal
oaa_parse_page <- function(path, what = "Savant's leaderboard") {
  html <- paste(readLines(path, encoding = "UTF-8", warn = FALSE), collapse = "\n")
  m <- regmatches(html, regexec("var data = (\\[.*?\\]);\\s*\n", html, perl = TRUE))[[1]]
  if (length(m) < 2) {
    stop(what, ": the page has no leaderboard data. Savant may have changed its layout.", call. = FALSE)
  }
  rows <- jsonlite::fromJSON(m[2], simplifyVector = FALSE)
  if (length(rows) == 0) {
    return(as.data.frame(stats::setNames(rep(list(character()), length(oaa_fields)), names(oaa_fields))))
  }
  missing <- setdiff(names(oaa_fields), unique(unlist(lapply(rows, names))))
  if (length(missing) > 0) {
    stop(what, ": Savant's data is missing field(s) ", paste(missing, collapse = ", "),
      ". Savant may have renamed them; update `oaa_fields`.",
      call. = FALSE
    )
  }
  cols <- lapply(names(oaa_fields), function(f) {
    vapply(rows, function(r) if (is.null(r[[f]])) NA_character_ else as.character(r[[f]]), "")
  })
  as.data.frame(stats::setNames(cols, names(oaa_fields)), stringsAsFactors = FALSE)
}

#' Rename and type Savant's fields
#' @keywords internal
oaa_tidy <- function(raw, season, position, downloaded) {
  names(raw) <- oaa_fields[names(raw)]
  ints <- c(
    "player_id", "n_teams", "opportunities", grep("^(oaa|n_)", names(raw), value = TRUE),
    "fielding_runs_prevented"
  )
  raw <- to_integer_cols(raw, unique(ints), what = "Savant OAA")
  for (col in c("success_rate", "expected_success_rate", "success_rate_diff")) {
    raw[[col]] <- suppressWarnings(as.numeric(raw[[col]]))
  }
  split <- regmatches(raw$name_full, regexpr(", ", raw$name_full), invert = TRUE)
  raw$name_last <- vapply(split, `[`, "", 1)
  raw$name_first <- vapply(split, function(x) if (length(x) > 1) x[2] else NA_character_, "")
  raw$name <- trimws(paste(ifelse(is.na(raw$name_first), "", raw$name_first), raw$name_last))
  raw$team[raw$n_teams > 1 | raw$team %in% c("---", "")] <- NA_character_
  tibble::tibble(
    season = as.integer(season),
    player_id = raw$player_id,
    name_last = raw$name_last,
    name_first = raw$name_first,
    name = raw$name,
    team = raw$team,
    n_teams = raw$n_teams,
    position = position,
    primary_position = raw$primary_position,
    opportunities = raw$opportunities,
    oaa = raw$oaa,
    fielding_runs_prevented = raw$fielding_runs_prevented,
    oaa_in_front = raw$oaa_in_front,
    oaa_lateral = raw$oaa_lateral,
    oaa_toward_3b = raw$oaa_toward_3b,
    oaa_toward_1b = raw$oaa_toward_1b,
    oaa_behind = raw$oaa_behind,
    oaa_vs_rhh = raw$oaa_vs_rhh,
    oaa_vs_lhh = raw$oaa_vs_lhh,
    n_in_front = raw$n_in_front,
    n_lateral = raw$n_lateral,
    n_toward_3b = raw$n_toward_3b,
    n_toward_1b = raw$n_toward_1b,
    n_behind = raw$n_behind,
    n_vs_rhh = raw$n_vs_rhh,
    n_vs_lhh = raw$n_vs_lhh,
    success_rate = raw$success_rate,
    expected_success_rate = raw$expected_success_rate,
    success_rate_diff = raw$success_rate_diff,
    downloaded = as.Date(downloaded)
  )
}
