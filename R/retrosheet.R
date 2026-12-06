# Retrosheet game logs and play-by-play.
#
# The information used here was obtained free of charge from and is
# copyrighted by Retrosheet. Interested parties may contact Retrosheet at
# "www.retrosheet.org".

retro_base_url <- "https://www.retrosheet.org"

#' Load Retrosheet game logs
#'
#' One row per game, with the score, line scores, team totals, umpires,
#' managers, key pitchers and starting lineups. Seasons not yet in the cache
#' are downloaded from Retrosheet and saved first.
#'
#' Column names follow Retrosheet's game-log field list
#' (<https://www.retrosheet.org/gamelogs/glfields.txt>), with `v_` for the
#' visiting team and `h_` for the home team. A `season` column is added.
#'
#' @param seasons One or more seasons, for example `2023` or `2015:2024`.
#'   Game logs start in 1871.
#' @param cols Columns to keep, or `NULL` for all 162.
#' @param refresh If `TRUE`, download the seasons again even if cached.
#' @return A tibble.
#' @export
#' @examples
#' \dontrun{
#' games <- retro_gamelogs(2023, cols = c("date", "h_team", "v_team", "h_score", "v_score"))
#' }
retro_gamelogs <- function(seasons, cols = NULL, refresh = FALSE) {
  seasons <- check_seasons(seasons, first = 1871, source = "Retrosheet game logs")
  retro_load(
    dataset = "gamelogs", seasons = seasons, cols = cols, refresh = refresh,
    url = function(s) sprintf("%s/gamelogs/gl%d.zip", retro_base_url, s),
    reader = read_retro_gamelogs,
    what = "Retrosheet game logs"
  )
}

#' Load Retrosheet play-by-play
#'
#' One row per play, from Retrosheet's parsed play-by-play files
#' (<https://www.retrosheet.org/downloads/plays.html>). Seasons not yet in the
#' cache are downloaded from Retrosheet and saved first. A modern season is
#' about 7 MB to download and about 190,000 rows.
#'
#' Includes regular-season, All-Star and postseason games: filter on
#' `gametype` (for example `"regular"`) to keep the games you want.
#'
#' Columns are described at
#' <https://www.retrosheet.org/downloads/csvcontents.html>. Player, team, park
#' and umpire IDs, and text such as `event` and `pitches`, are character
#' columns. `date` is a Date. Everything else is an integer. A `season` column
#' is added.
#'
#' @param seasons One or more seasons. Coverage starts in 1897. If
#'   Retrosheet has no file for a season (for example, the current season
#'   before it's published), you get a clear error.
#' @inheritParams retro_gamelogs
#' @return A tibble.
#' @export
#' @examples
#' \dontrun{
#' plays <- retro_plays(2023, cols = c("gid", "batter", "pitcher", "event", "hr"))
#' }
retro_plays <- function(seasons, cols = NULL, refresh = FALSE) {
  seasons <- check_seasons(seasons, first = 1897, source = "Retrosheet play-by-play")
  retro_load(
    dataset = "plays", seasons = seasons, cols = cols, refresh = refresh,
    url = function(s) sprintf("%s/downloads/plays/%dplays.zip", retro_base_url, s),
    reader = read_retro_plays,
    what = "Retrosheet play-by-play"
  )
}

#' Download any missing seasons, then read the requested ones from the cache
#' @keywords internal
retro_load <- function(dataset, seasons, cols, refresh, url, reader, what) {
  for (s in seasons) {
    if (refresh || !cache_exists("retrosheet", dataset, s)) {
      label <- paste(what, "for", s)
      message("Downloading ", label, "...")
      zip <- tempfile(fileext = ".zip")
      tryCatch(
        {
          fb_download(url(s), zip, what = label)
          cache_write(reader(zip, s), "retrosheet", dataset, s)
        },
        finally = unlink(zip)
      )
    }
  }
  cache_read("retrosheet", dataset, seasons, cols)
}

#' Read the single file inside a Retrosheet zip as text columns
#' @keywords internal
read_zip_csv <- function(zip, col_names = TRUE) {
  inner <- utils::unzip(zip, list = TRUE)$Name
  if (length(inner) != 1) {
    stop("Expected one file in ", basename(zip), ", found ", length(inner),
      call. = FALSE
    )
  }
  con <- unz(zip, inner)
  readr::read_csv(
    con,
    col_names = col_names,
    col_types = readr::cols(.default = readr::col_character()),
    na = "",
    progress = FALSE
  )
}

# Game logs ------------------------------------------------------------------

gamelog_team_stats <- c(
  # offense
  "ab", "h", "doubles", "triples", "hr", "rbi", "sh", "sf", "hbp", "bb",
  "ibb", "k", "sb", "cs", "gidp", "ci", "lob",
  # pitching
  "pitchers_used", "indiv_er", "team_er", "wp", "balks",
  # defense
  "po", "a", "e", "pb", "dp", "tp"
)

gamelog_lineup <- function(side) {
  unlist(lapply(1:9, function(i) {
    paste0(side, "_bat", i, c("_id", "_name", "_pos"))
  }))
}

#' Column names for Retrosheet game logs, in file order
#' @keywords internal
gamelog_cols <- c(
  "date", "game_num", "day_of_week",
  "v_team", "v_league", "v_game_num",
  "h_team", "h_league", "h_game_num",
  "v_score", "h_score", "length_outs", "day_night",
  "completion", "forfeit", "protest", "park_id", "attendance",
  "length_minutes", "v_line_score", "h_line_score",
  paste0("v_", gamelog_team_stats),
  paste0("h_", gamelog_team_stats),
  paste0("ump_", rep(c("hp", "1b", "2b", "3b", "lf", "rf"), each = 2), c("_id", "_name")),
  "v_mgr_id", "v_mgr_name", "h_mgr_id", "h_mgr_name",
  "win_p_id", "win_p_name", "loss_p_id", "loss_p_name",
  "save_p_id", "save_p_name", "gwrbi_id", "gwrbi_name",
  "v_start_p_id", "v_start_p_name", "h_start_p_id", "h_start_p_name",
  gamelog_lineup("v"), gamelog_lineup("h"),
  "additional_info", "acquisition_info"
)

gamelog_int_cols <- c(
  "game_num", "v_game_num", "h_game_num", "v_score", "h_score",
  "length_outs", "attendance", "length_minutes",
  paste0("v_", gamelog_team_stats), paste0("h_", gamelog_team_stats),
  grep("_pos$", gamelog_cols, value = TRUE)
)

#' Parse one season's game-log zip
#' @keywords internal
read_retro_gamelogs <- function(zip, season) {
  df <- read_zip_csv(zip, col_names = FALSE)
  if (ncol(df) != length(gamelog_cols)) {
    stop(
      "Expected ", length(gamelog_cols), " game-log columns but found ",
      ncol(df), ". Retrosheet may have changed the file format.",
      call. = FALSE
    )
  }
  names(df) <- gamelog_cols
  df <- to_integer_cols(df, gamelog_int_cols,
    what = paste("Retrosheet game logs", season)
  )
  df$date <- as.Date(df$date, format = "%Y%m%d")
  tibble::add_column(tibble::as_tibble(df), season = as.integer(season), .before = 1)
}

# Play-by-play ---------------------------------------------------------------

# Columns that hold IDs or text. Checked against the 1955, 2023 and 2024
# files: every other column holds only whole numbers.
plays_char_cols <- c(
  "gid", "event", "site", "batteam", "pitteam", "batter", "pitcher",
  "bathand", "pithand", "count", "pitches",
  "br1_pre", "br2_pre", "br3_pre", "br1_post", "br2_post", "br3_post",
  "lob_id1", "lob_id2", "lob_id3",
  "pr1_pre", "pr2_pre", "pr3_pre", "pr1_post", "pr2_post", "pr3_post",
  "run_b", "run1", "run2", "run3", "prun_b", "prun1", "prun2", "prun3",
  paste0("l", 1:9), paste0("f", 2:9),
  "fseq", "loc", "hittype",
  "umphome", "ump1b", "ump2b", "ump3b", "umplf", "umprf",
  "gametype", "pbp"
)

# Integer columns where Retrosheet uses a non-number for "unknown"
# (older seasons record an unknown count this way).
plays_unknown_ok <- c("balls", "strikes")

#' Parse one season's play-by-play zip
#' @keywords internal
read_retro_plays <- function(zip, season) {
  df <- read_zip_csv(zip, col_names = TRUE)
  missing <- setdiff(c(plays_char_cols, "date"), names(df))
  if (length(missing) > 0) {
    stop(
      "Retrosheet play-by-play for ", season, " is missing expected column(s): ",
      paste(missing, collapse = ", "),
      ". Retrosheet may have changed the file format.",
      call. = FALSE
    )
  }
  int_cols <- setdiff(names(df), c(plays_char_cols, "date"))
  df <- to_integer_cols(df, int_cols,
    quiet_cols = plays_unknown_ok,
    what = paste("Retrosheet play-by-play", season)
  )
  df$date <- as.Date(df$date, format = "%Y%m%d")
  tibble::add_column(tibble::as_tibble(df), season = as.integer(season), .before = 1)
}
