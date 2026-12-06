# Local Parquet cache.
#
# Every loader stores its downloaded data through these functions, one Parquet
# file per data set and season. They are the only code that knows where the
# data lives, so a remote store (for example, a cloud bucket for Statcast) can
# be added here later without changing any loader.

#' Folder where downloaded data is cached
#'
#' Uses the `FISHBALL_DATA_DIR` environment variable when it is set. Otherwise
#' uses `data/` at the root of this repository, found by searching upward from
#' the working directory for the `DESCRIPTION` file.
#'
#' @return A path to a folder. It may not exist yet.
#' @export
fishball_data_dir <- function() {
  dir <- Sys.getenv("FISHBALL_DATA_DIR", unset = "")
  if (nzchar(dir)) {
    return(dir)
  }
  root <- tryCatch(
    rprojroot::find_package_root_file(),
    error = function(e) {
      stop(
        "Can't find the fish-baseball-analytics repository from the working ",
        "directory (", getwd(), "). Run R from inside the repository, or set ",
        "the FISHBALL_DATA_DIR environment variable.",
        call. = FALSE
      )
    }
  )
  file.path(root, "data")
}

#' Path of one cached season
#'
#' @param source Data source, for example `"retrosheet"`.
#' @param dataset Data set within the source, for example `"plays"`.
#' @param season A single season.
#' @return The path of the season's Parquet file.
#' @keywords internal
cache_path <- function(source, dataset, season) {
  file.path(
    fishball_data_dir(), source, dataset,
    paste0("season=", season, ".parquet")
  )
}

#' @rdname cache_path
#' @keywords internal
cache_exists <- function(source, dataset, season) {
  file.exists(cache_path(source, dataset, season))
}

#' Save one season to the cache
#'
#' Writes to a temporary file first and then renames it, so an interrupted
#' write never leaves a half-written season in the cache.
#'
#' @param df The data frame to save.
#' @inheritParams cache_path
#' @return The path written, invisibly.
#' @keywords internal
cache_write <- function(df, source, dataset, season) {
  path <- cache_path(source, dataset, season)
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  tmp <- paste0(path, ".tmp")
  on.exit(unlink(tmp), add = TRUE)
  arrow::write_parquet(df, tmp)
  if (!file.rename(tmp, path)) {
    stop("Couldn't save ", path, call. = FALSE)
  }
  invisible(path)
}

#' Read cached seasons
#'
#' @inheritParams cache_path
#' @param seasons One or more seasons, all of which must be cached.
#' @param cols Columns to keep, or `NULL` for all of them.
#' @return A tibble with every requested season.
#' @keywords internal
cache_read <- function(source, dataset, seasons, cols = NULL) {
  paths <- vapply(seasons, function(s) cache_path(source, dataset, s), "")
  ds <- arrow::open_dataset(paths, format = "parquet")
  if (!is.null(cols)) {
    unknown <- setdiff(cols, names(ds))
    if (length(unknown) > 0) {
      stop(
        "Unknown column(s) for ", source, " ", dataset, ": ",
        paste(unknown, collapse = ", "),
        call. = FALSE
      )
    }
    ds <- dplyr::select(ds, dplyr::all_of(cols))
  }
  tibble::as_tibble(dplyr::collect(ds))
}
