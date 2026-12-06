# Statcast pitches, 2015 onward.
#
# Seasons come from private release files in the fishbaseball-statcast repo,
# which a GitHub Actions workflow there downloads from Baseball Savant once per
# season. If those files can't be reached (someone running this code without
# access to that repo), a season is downloaded from Savant directly instead,
# with the same request pacing as the workflow. Either way the season is cached
# locally like every other loader.
#
# Statcast data belongs to MLB Advanced Media: never commit it or publish the
# files, only results.

statcast_first_season <- 2015L
savant_row_cap <- 25000L

#' Load Statcast pitches
#'
#' One row per regular-season pitch from Baseball Savant, with all of Savant's
#' columns (about 119): pitch type, speed, location (`plate_x`, `plate_z`,
#' `zone`), the count (`balls`, `strikes`), outs, runners, score, the result
#' (`description`, `events`), batted-ball data (`launch_speed`,
#' `launch_angle`, `estimated_woba_using_speedangle`) and more. Column
#' descriptions: <https://baseballsavant.mlb.com/csv-docs>.
#'
#' The first time a season is asked for, it's downloaded and cached in
#' `data/statcast/pitches/`. With access to the private `fishbaseball-statcast`
#' repo, that takes seconds. Without it, the season is downloaded from Baseball
#' Savant directly, one request at a time with a pause between requests, which
#' takes about 30-40 minutes a season and needs the `baseballr` package.
#'
#' Player IDs (`batter`, `pitcher`, `fielder_2` to `fielder_9`) are MLB IDs,
#' not Retrosheet or Lahman IDs.
#'
#' @param seasons One season or a range, 2015 onward.
#' @param cols Columns to keep, or `NULL` for all of them.
#' @param refresh Download again even if the season is cached.
#' @param from Where to download missing seasons from: `"auto"` (the private
#'   release files, then Baseball Savant if they can't be reached),
#'   `"release"` or `"savant"`.
#' @return A tibble with one row per pitch.
#' @export
#' @examples
#' \dontrun{
#' pitches <- statcast_pitches(2023, cols = c("game_pk", "batter", "balls", "strikes", "zone", "description"))
#' }
statcast_pitches <- function(seasons, cols = NULL, refresh = FALSE, from = c("auto", "release", "savant")) {
  from <- match.arg(from)
  seasons <- check_seasons(seasons, first = statcast_first_season, source = "Statcast")
  for (s in seasons) {
    if (refresh || !cache_exists("statcast", "pitches", s)) {
      cache_write(statcast_download(s, from), "statcast", "pitches", s)
    }
  }
  cache_read("statcast", "pitches", seasons, cols)
}

#' Download one Statcast season from the release files or Savant
#' @keywords internal
statcast_download <- function(season, from) {
  if (from != "savant") {
    message("Downloading Statcast ", season, " from the fishbaseball-statcast release files...")
    df <- statcast_from_release(season)
    if (!is.null(df)) {
      return(df)
    }
    if (from == "release") {
      stop(
        "Statcast ", season, " isn't in the release files of ", statcast_repo(), ", or they can't be reached.",
        call. = FALSE
      )
    }
    message("Not available there; downloading from Baseball Savant instead.")
  }
  statcast_from_savant(season)
}

# Release files ------------------------------------------------------------------

#' The GitHub repo holding the Statcast release files
#' @keywords internal
statcast_repo <- function() {
  Sys.getenv("FISHBALL_STATCAST_REPO", "FishOfPitt116/fishbaseball-statcast")
}

#' A curl handle for GitHub's API
#'
#' Sends `FISHBALL_GITHUB_TOKEN` if it's set (for example from `gh auth
#' token`). Claude Code cloud sessions don't need it.
#' @keywords internal
github_handle <- function(accept = "application/vnd.github+json") {
  h <- curl::new_handle(followlocation = TRUE)
  headers <- list(Accept = accept, `User-Agent` = "fishball")
  token <- Sys.getenv("FISHBALL_GITHUB_TOKEN")
  if (nzchar(token)) {
    headers$Authorization <- paste("Bearer", token)
  }
  do.call(curl::handle_setheaders, c(list(h), headers))
  h
}

#' GET a GitHub API path, or NULL if it isn't found or can't be accessed
#' @keywords internal
github_get_json <- function(path) {
  url <- paste0("https://api.github.com/", path)
  res <- tryCatch(curl::curl_fetch_memory(url, handle = github_handle()), error = function(e) NULL)
  if (is.null(res) || res$status_code != 200) {
    return(NULL)
  }
  jsonlite::fromJSON(rawToChar(res$content), simplifyVector = FALSE)
}

#' Download a release file from GitHub by its asset ID
#' @keywords internal
github_download_asset <- function(asset_id, dest) {
  url <- sprintf("https://api.github.com/repos/%s/releases/assets/%s", statcast_repo(), asset_id)
  res <- curl::curl_fetch_disk(url, dest, handle = github_handle("application/octet-stream"))
  if (res$status_code != 200) {
    stop("Downloading ", url, " failed with HTTP ", res$status_code, ".", call. = FALSE)
  }
  invisible(dest)
}

#' Read one season from the release files, or NULL if it isn't there
#'
#' Checks each file against the SHA-256 in the release's manifest.
#' @keywords internal
statcast_from_release <- function(season) {
  release <- github_get_json(sprintf("repos/%s/releases/tags/statcast-%d", statcast_repo(), season))
  if (is.null(release)) {
    return(NULL)
  }
  assets <- release$assets
  ids <- stats::setNames(vapply(assets, function(a) as.character(a$id), ""), vapply(assets, `[[`, "", "name"))
  if (!"manifest.json" %in% names(ids)) {
    return(NULL)
  }
  dir <- tempfile("statcast")
  dir.create(dir)
  on.exit(unlink(dir, recursive = TRUE), add = TRUE)
  manifest_path <- github_download_asset(ids[["manifest.json"]], file.path(dir, "manifest.json"))
  manifest <- jsonlite::read_json(manifest_path)
  parts <- lapply(manifest$files, function(f) {
    if (!f$file %in% names(ids)) {
      stop("The statcast-", season, " release is missing ", f$file, ".", call. = FALSE)
    }
    path <- github_download_asset(ids[[f$file]], file.path(dir, f$file))
    sha <- paste(as.character(unclass(openssl::sha256(file(path)))), collapse = "")
    if (!identical(sha, f$sha256)) {
      stop(f$file, " doesn't match its checksum in the statcast-", season, " manifest.", call. = FALSE)
    }
    arrow::read_parquet(path)
  })
  out <- dplyr::bind_rows(parts)
  if (nrow(out) != manifest$rows) {
    stop("Statcast ", season, " has ", nrow(out), " rows; its manifest says ", manifest$rows, ".", call. = FALSE)
  }
  out
}

# Baseball Savant -------------------------------------------------------------------

#' Download one season from Baseball Savant
#'
#' Asks for March 15 to October 15 a few days at a time, one request at a
#' time with a pause between requests, then keeps regular-season pitches. The
#' same method as the fishbaseball-statcast workflow.
#' @keywords internal
statcast_from_savant <- function(season, chunk_days = 3, pause = 5) {
  if (!requireNamespace("baseballr", quietly = TRUE)) {
    stop("Downloading from Baseball Savant needs the baseballr package: install.packages(\"baseballr\").", call. = FALSE)
  }
  start <- as.Date(sprintf("%d-03-15", season))
  end <- as.Date(sprintf("%d-10-15", season))
  message(
    "Downloading Statcast ", season, " from Baseball Savant, a few days at a time. ",
    "This takes about 30-40 minutes, once; after that it's read from the cache."
  )
  chunk_starts <- seq(start, end, by = chunk_days)
  pieces <- vector("list", length(chunk_starts))
  for (i in seq_along(chunk_starts)) {
    if (i > 1) Sys.sleep(pause)
    from <- chunk_starts[[i]]
    pieces[[i]] <- savant_range(from, min(from + chunk_days - 1, end), pause)
    if (i %% 10 == 0) message("  ", format(min(from + chunk_days - 1, end)), " done")
  }
  out <- dplyr::bind_rows(pieces)
  if (nrow(out) == 0) {
    stop("Baseball Savant returned no pitches for ", season, ".", call. = FALSE)
  }
  out <- dplyr::filter(out, .data$game_type == "R")
  out <- dplyr::distinct(out, .data$game_pk, .data$at_bat_number, .data$pitch_number, .keep_all = TRUE)
  dplyr::arrange(out, .data$game_date, .data$game_pk, .data$at_bat_number, .data$pitch_number)
}

#' Ask Savant for a date range, splitting it if the answer is at the row cap
#' @keywords internal
savant_range <- function(from, to, pause) {
  df <- savant_fetch(from, to)
  if (nrow(df) >= savant_row_cap - 100) {
    if (from == to) {
      stop("Baseball Savant returned ", nrow(df), " rows for ", format(from), ", at its cap.", call. = FALSE)
    }
    mid <- from + floor(as.numeric(to - from) / 2)
    Sys.sleep(pause)
    first <- savant_range(from, mid, pause)
    Sys.sleep(pause)
    return(dplyr::bind_rows(first, savant_range(mid + 1, to, pause)))
  }
  df
}

#' One request to Savant through baseballr, with retries
#' @keywords internal
savant_fetch <- function(from, to, waits = c(30, 60, 120, 240)) {
  for (attempt in seq_len(length(waits) + 1)) {
    res <- tryCatch(
      suppressWarnings(suppressMessages(
        baseballr::statcast_search(start_date = from, end_date = to, player_type = "batter")
      )),
      error = function(e) e
    )
    if (!inherits(res, "error")) {
      if (ncol(res) <= 1 || nrow(res) == 0) {
        return(tibble::tibble())
      }
      return(statcast_fix_types(res))
    }
    if (attempt > length(waits)) {
      stop("Baseball Savant request for ", format(from), " to ", format(to), " failed: ", conditionMessage(res), call. = FALSE)
    }
    Sys.sleep(waits[attempt])
  }
}

# Column types ---------------------------------------------------------------------
#
# The same as the fishbaseball-statcast workflow's, so seasons from either
# source combine. Keep the two in step.

statcast_char_cols <- c(
  "pitch_type", "player_name", "events", "description", "des", "game_type", "stand",
  "p_throws", "home_team", "away_team", "type", "bb_type", "inning_topbot", "pitch_name",
  "if_fielding_alignment", "of_fielding_alignment", "sv_id", "umpire"
)
statcast_int_cols <- c(
  "batter", "pitcher", "game_pk", paste0("fielder_", 2:9), "zone", "hit_location",
  "balls", "strikes", "game_year", "on_1b", "on_2b", "on_3b", "outs_when_up", "inning",
  "at_bat_number", "pitch_number", "home_score", "away_score", "bat_score", "fld_score",
  "post_away_score", "post_home_score", "post_bat_score", "post_fld_score",
  "woba_denom", "babip_value", "iso_value", "launch_speed_angle", "home_score_diff",
  "bat_score_diff", "age_pit_legacy", "age_bat_legacy", "age_pit", "age_bat",
  "n_thruorder_pitcher", "n_priorpa_thisgame_player_at_bat",
  "pitcher_days_since_prev_game", "batter_days_since_prev_game",
  "pitcher_days_until_next_game", "batter_days_until_next_game"
)

#' Give Savant's columns fixed types
#'
#' Text columns as character, IDs and counts as integer, `game_date` as a
#' Date, everything else as double. Savant sends a column it didn't measure as
#' all blanks, which would otherwise come back as a different type.
#' @keywords internal
statcast_fix_types <- function(df) {
  df <- as.data.frame(df)
  for (col in names(df)) {
    x <- df[[col]]
    df[[col]] <- if (col == "game_date") {
      as.Date(x)
    } else if (col %in% statcast_char_cols || (is.character(x) && !col %in% statcast_int_cols)) {
      as.character(x)
    } else if (col %in% statcast_int_cols) {
      suppressWarnings(as.integer(x))
    } else {
      suppressWarnings(as.numeric(x))
    }
  }
  tibble::as_tibble(df)
}
