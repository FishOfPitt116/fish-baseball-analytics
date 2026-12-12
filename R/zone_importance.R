# What a fitted zone model relies on, and which way each trait moves it.

#' How much worse a model gets when a group of inputs is shuffled
#'
#' Shuffles each group's columns across the pitches (together, so they stay
#' consistent with each other), and measures the rise in log loss. The
#' interval resamples whole clusters, such as batters.
#'
#' @param data Pitches with `in_strike_zone` and the columns in `groups`.
#' @param predict A function from pitches to the chance each is in the zone.
#' @param groups Named list of column names to shuffle together.
#' @param cluster The cluster of each pitch.
#' @param n_repeat Shuffles to average over.
#' @param seed Optional seed.
#' @param n_boot Resamples for the interval.
#' @return A tibble, one row per group, most important first: `group`,
#'   `estimate`, `low`, `high` (rise in log loss).
#' @export
permutation_importance <- function(data, predict, groups, cluster, n_repeat = 20, seed = NULL, n_boot = 1000) {
  if (!is.null(seed)) {
    old <- if (exists(".Random.seed", envir = globalenv())) get(".Random.seed", envir = globalenv()) else NULL
    on.exit(if (is.null(old)) rm(".Random.seed", envir = globalenv()) else assign(".Random.seed", old, envir = globalenv()))
    set.seed(seed)
  }
  base <- pitch_log_loss(data$in_strike_zone, predict(data))
  rows <- lapply(names(groups), function(name) {
    total <- 0
    for (i in seq_len(n_repeat)) {
      shuffled <- data
      shuffled[groups[[name]]] <- data[sample.int(nrow(data)), groups[[name]]]
      total <- total + pitch_log_loss(data$in_strike_zone, predict(shuffled))
    }
    diff <- cluster_bootstrap_diff(total / n_repeat, base, cluster, n_boot = n_boot)
    tibble::tibble(group = name, estimate = diff$estimate, low = diff$low, high = diff$high)
  })
  out <- dplyr::bind_rows(rows)
  out[order(-out$estimate), ]
}

#' The change in the predicted chance from a low to a high value of a trait
#'
#' Sets the trait to its low and then its high quantile for every pitch,
#' leaving the other inputs as they are, and averages the difference.
#'
#' @param data Pitches.
#' @param predict A function from pitches to the chance each is in the zone.
#' @param features Column names of the traits.
#' @param probs The low and high quantiles.
#' @return A tibble with `feature`, `low_value`, `high_value` and `points` (the
#'   change in percentage points).
#' @export
trait_range_effect <- function(data, predict, features, probs = c(0.1, 0.9)) {
  dplyr::bind_rows(lapply(features, function(name) {
    values <- unname(stats::quantile(data[[name]], probs, na.rm = TRUE))
    at <- function(value) {
      changed <- data
      changed[[name]] <- value
      mean(predict(changed))
    }
    tibble::tibble(feature = name, low_value = values[1], high_value = values[2], points = 100 * (at(values[2]) - at(values[1])))
  }))
}
