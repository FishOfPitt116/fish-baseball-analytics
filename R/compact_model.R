# Choosing and reading a small zone model: which few inputs to keep, and which
# way (and how much) each one moves the chance of a pitch in the zone.

#' Pick inputs one at a time
#'
#' Starting from the `forced` inputs, adds whichever candidate most improves a
#' logistic regression of `in_strike_zone`, scored by leaving one season out at
#' a time: each season is predicted by a model fit on the others.
#'
#' @param data Pitches with `in_strike_zone`, `season` and a numeric column per
#'   input.
#' @param candidates Column names to choose from.
#' @param forced Column names to include first, whatever their score.
#' @param max_size The most inputs, counting the forced ones.
#' @return A tibble, one row per input in the order added: `size`, `feature` and
#'   `cv_log_loss`, the left-out-season log loss of the inputs up to that row.
#' @export
forward_select <- function(data, candidates, forced = character(), max_size = 7) {
  data <- data[!is.na(data$in_strike_zone), ]
  y <- as.numeric(data$in_strike_zone)
  x <- as.matrix(data[, unique(c(forced, candidates))])
  folds <- split(seq_along(y), data$season)

  cv_loss <- function(features) {
    p <- numeric(length(y))
    for (held in folds) {
      fit <- stats::glm.fit(cbind(1, x[-held, features, drop = FALSE]), y[-held], family = stats::binomial())
      coefs <- fit$coefficients
      coefs[is.na(coefs)] <- 0
      p[held] <- stats::plogis(cbind(1, x[held, features, drop = FALSE]) %*% coefs)
    }
    log_loss(data$in_strike_zone, p)
  }

  chosen <- character()
  losses <- numeric()
  for (size in seq_len(min(max_size, ncol(x)))) {
    pool <- if (size <= length(forced)) forced[size] else setdiff(candidates, chosen)
    if (length(pool) == 0) break
    scores <- vapply(pool, function(f) cv_loss(c(chosen, f)), numeric(1))
    chosen <- c(chosen, pool[which.min(scores)])
    losses <- c(losses, min(scores))
  }
  tibble::tibble(size = seq_along(chosen), feature = chosen, cv_log_loss = losses)
}

#' Which way and how much each input moves the zone chance
#'
#' Fits one logistic regression on the standardised inputs, with intervals from
#' resampling whole clusters (such as pitchers) with replacement.
#'
#' @param data Pitches with `in_strike_zone`, the inputs and the `cluster` column.
#' @param features Column names of the inputs.
#' @param cluster Name of the column to resample by.
#' @param n_boot Number of resamples.
#' @param seed Optional seed.
#' @param level Interval coverage.
#' @return A tibble with one row per input: `feature`; `estimate`, `low` and
#'   `high`, the change in log-odds per standard deviation; and `points`,
#'   `points_low`, `points_high`, the same as percentage points of zone chance
#'   for an average pitch.
#' @export
trait_effects <- function(data, features, cluster, n_boot = 1000, seed = NULL, level = 0.95) {
  if (!is.null(seed)) {
    old <- if (exists(".Random.seed", envir = globalenv())) get(".Random.seed", envir = globalenv()) else NULL
    on.exit(if (is.null(old)) rm(".Random.seed", envir = globalenv()) else assign(".Random.seed", old, envir = globalenv()))
    set.seed(seed)
  }
  data <- data[!is.na(data$in_strike_zone), ]
  y <- as.numeric(data$in_strike_zone)
  x <- cbind(1, scale(as.matrix(data[, features])))
  coefs <- function(rows) {
    stats::glm.fit(x[rows, , drop = FALSE], y[rows], family = stats::binomial())$coefficients[-1]
  }
  groups <- split(seq_along(y), data[[cluster]])
  boot <- vapply(seq_len(n_boot), function(i) {
    coefs(unlist(groups[sample.int(length(groups), replace = TRUE)], use.names = FALSE))
  }, numeric(length(features)))
  boot <- matrix(boot, nrow = length(features))
  alpha <- (1 - level) / 2
  estimate <- unname(coefs(seq_along(y)))
  low <- apply(boot, 1, stats::quantile, probs = alpha, names = FALSE)
  high <- apply(boot, 1, stats::quantile, probs = 1 - alpha, names = FALSE)
  # A change in log-odds moves the probability by p(1 - p) of it, at p.
  per_point <- 100 * mean(y) * (1 - mean(y))
  tibble::tibble(
    feature = features, estimate = estimate, low = low, high = high,
    points = estimate * per_point, points_low = low * per_point, points_high = high * per_point
  )
}
