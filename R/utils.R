# Shared helpers: downloads and argument checks.

#' Download a file, retrying temporary failures
#'
#' A missing file (HTTP 404) fails at once with a clear message. Network
#' errors and server errors (HTTP 5xx or 429) are retried with a growing wait.
#'
#' @param url URL to download.
#' @param dest Where to save it.
#' @param what Description used in messages, for example
#'   `"Retrosheet plays for 2023"`.
#' @param tries Attempts before giving up.
#' @return `dest`, invisibly.
#' @keywords internal
fb_download <- function(url, dest, what = url, tries = 3) {
  for (attempt in seq_len(tries)) {
    res <- tryCatch(
      curl::curl_fetch_disk(url, dest),
      error = function(e) e
    )
    if (!inherits(res, "error")) {
      if (res$status_code == 200) {
        return(invisible(dest))
      }
      if (res$status_code == 404) {
        stop(what, " isn't available (", url, " was not found).", call. = FALSE)
      }
      if (res$status_code < 500 && res$status_code != 429) {
        stop(
          "Downloading ", what, " failed with HTTP ", res$status_code,
          " (", url, ").",
          call. = FALSE
        )
      }
      problem <- paste("HTTP", res$status_code)
    } else {
      problem <- conditionMessage(res)
    }
    if (attempt < tries) {
      Sys.sleep(2^attempt)
    }
  }
  stop(
    "Downloading ", what, " failed after ", tries, " tries: ", problem,
    call. = FALSE
  )
}

#' Check a seasons argument
#'
#' @param seasons Seasons requested by the user.
#' @param first Earliest season the source covers.
#' @param source Source name used in error messages.
#' @return The seasons as a sorted integer vector without duplicates.
#' @keywords internal
check_seasons <- function(seasons, first, source) {
  last <- as.integer(format(Sys.Date(), "%Y"))
  ok <- is.numeric(seasons) && length(seasons) > 0 && !anyNA(seasons) &&
    all(seasons == round(seasons))
  if (!ok) {
    stop("`seasons` must be whole years, for example 2023 or 2015:2024.",
      call. = FALSE
    )
  }
  bad <- seasons[seasons < first | seasons > last]
  if (length(bad) > 0) {
    stop(
      source, " covers ", first, " to ", last, ". Not available: ",
      paste(sort(unique(bad)), collapse = ", "),
      call. = FALSE
    )
  }
  sort(unique(as.integer(seasons)))
}

#' Convert text columns to integers, warning about values that aren't numbers
#'
#' Empty strings become `NA` silently. Any other value that isn't a whole
#' number also becomes `NA`, and the function warns about it, except in
#' `quiet_cols`, where that is expected.
#'
#' @param df A data frame.
#' @param cols Names of the columns to convert.
#' @param quiet_cols Columns where non-numbers are expected and dropped quietly.
#' @param what Description used in warnings.
#' @return `df` with `cols` converted.
#' @keywords internal
to_integer_cols <- function(df, cols, quiet_cols = character(), what = "data") {
  for (col in cols) {
    x <- df[[col]]
    x[!is.na(x) & x == ""] <- NA
    bad <- !is.na(x) & !grepl("^-?[0-9]+$", x)
    if (any(bad) && !(col %in% quiet_cols)) {
      warning(
        what, ": column `", col, "` has ", sum(bad),
        " value(s) that aren't whole numbers (for example \"",
        x[bad][1], "\"). They were set to NA.",
        call. = FALSE
      )
    }
    x[bad] <- NA
    df[[col]] <- as.integer(x)
  }
  df
}
