# Lahman database, from the CRAN `Lahman` package.
#
# The package already loads each table only when it's used and the whole
# database is a few MB, so these functions don't use the Parquet cache.

#' List the Lahman tables
#'
#' @return A character vector of table names, such as `"Batting"` and
#'   `"People"`.
#' @export
#' @examples
#' lahman_tables()
lahman_tables <- function() {
  sort(utils::data(package = "Lahman")$results[, "Item"])
}

#' Load one Lahman table
#'
#' @param table Table name, for example `"Batting"`, `"Pitching"` or
#'   `"People"`. See [lahman_tables()].
#' @param cols Columns to keep, or `NULL` for all of them.
#' @return A tibble.
#' @export
#' @examples
#' batting <- lahman_tbl("Batting", cols = c("playerID", "yearID", "HR"))
lahman_tbl <- function(table, cols = NULL) {
  if (!is.character(table) || length(table) != 1) {
    stop("`table` must be one table name, for example \"Batting\".",
      call. = FALSE
    )
  }
  available <- lahman_tables()
  if (!(table %in% available)) {
    stop(
      "\"", table, "\" isn't a Lahman table. Available tables: ",
      paste(available, collapse = ", "),
      call. = FALSE
    )
  }
  env <- new.env()
  utils::data(list = table, package = "Lahman", envir = env)
  df <- tibble::as_tibble(env[[table]])
  if (!is.null(cols)) {
    unknown <- setdiff(cols, names(df))
    if (length(unknown) > 0) {
      stop(
        "Unknown column(s) for Lahman ", table, ": ",
        paste(unknown, collapse = ", "),
        call. = FALSE
      )
    }
    df <- df[cols]
  }
  df
}
