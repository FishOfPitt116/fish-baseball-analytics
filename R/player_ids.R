# Player IDs across data sources, from the Chadwick Bureau's register
# (https://github.com/chadwickbureau/register, Open Data Commons Attribution
# License). Statcast uses MLB IDs; Retrosheet and Lahman use Retrosheet IDs;
# this links them, and gives names for MLB IDs.

chadwick_base_url <- "https://raw.githubusercontent.com/chadwickbureau/register/master/data"

#' Player IDs and names across data sources
#'
#' One row per person who played in the majors, from the Chadwick Bureau's
#' register, with their IDs in each system:
#'
#' - `mlbam_id`: MLB's ID, used by Statcast (`batter`, `pitcher`, `fielder_2`
#'   and so on).
#' - `retro_id`: Retrosheet's ID, used by [retro_plays()] and Lahman's
#'   `retroID`.
#' - `bbref_id`, `fangraphs_id`, `chadwick_id`.
#' - `name_first`, `name_last`, `name` ("First Last"), `birth_year`,
#'   `mlb_first`, `mlb_last` (first and last MLB seasons played).
#'
#' Downloaded once and cached. The register is updated often; use
#' `refresh = TRUE` to pick up players who debuted since.
#'
#' @param cols Columns to keep, or `NULL` for all of them.
#' @param refresh Download the register again.
#' @return A tibble with one row per MLB player.
#' @export
#' @examples
#' \dontrun{
#' ids <- player_ids(cols = c("mlbam_id", "name"))
#' }
player_ids <- function(cols = NULL, refresh = FALSE) {
  if (refresh || !cache_exists("chadwick", "people", "all")) {
    message("Downloading the Chadwick Bureau player register...")
    parts <- lapply(c(0:9, letters[1:6]), function(k) {
      dest <- tempfile(fileext = ".csv")
      on.exit(unlink(dest))
      fb_download(sprintf("%s/people-%s.csv", chadwick_base_url, k), dest, what = "the Chadwick player register")
      readr::read_csv(dest, col_types = readr::cols(.default = readr::col_character()), progress = FALSE)
    })
    cache_write(chadwick_players(dplyr::bind_rows(parts)), "chadwick", "people", "all")
  }
  cache_read("chadwick", "people", "all", cols)
}

#' Keep MLB players from the Chadwick register and tidy the columns
#' @keywords internal
chadwick_players <- function(raw) {
  played <- !is.na(raw$mlb_played_first) & raw$mlb_played_first != ""
  raw <- raw[played, , drop = FALSE]
  blank_na <- function(x) ifelse(is.na(x) | x == "", NA_character_, x)
  out <- tibble::tibble(
    mlbam_id = suppressWarnings(as.integer(raw$key_mlbam)),
    retro_id = blank_na(raw$key_retro),
    bbref_id = blank_na(raw$key_bbref),
    fangraphs_id = suppressWarnings(as.integer(raw$key_fangraphs)),
    chadwick_id = raw$key_person,
    name_first = blank_na(raw$name_first),
    name_last = blank_na(raw$name_last),
    birth_year = suppressWarnings(as.integer(raw$birth_year)),
    mlb_first = suppressWarnings(as.integer(raw$mlb_played_first)),
    mlb_last = suppressWarnings(as.integer(raw$mlb_played_last))
  )
  out$name <- trimws(paste(ifelse(is.na(out$name_first), "", out$name_first), ifelse(is.na(out$name_last), "", out$name_last)))
  out <- dplyr::relocate(out, "name", .after = "name_last")
  dplyr::arrange(out, .data$name_last, .data$name_first)
}
