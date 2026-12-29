# Scores for judging predicted probabilities.

#' Log loss of predicted probabilities
#'
#' The average of `-log(p)` for the probability given to what actually
#' happened. Lower is better; a model that always says 50% scores `log(2)`.
#'
#' @param actual `TRUE` or `FALSE` for each pitch.
#' @param predicted The predicted probability that `actual` is `TRUE`.
#' @return The mean log loss.
#' @export
log_loss <- function(actual, predicted) {
  mean(pitch_log_loss(actual, predicted), na.rm = TRUE)
}

#' Each pitch's own log loss
#'
#' `-log(p)` for the probability given to what actually happened. Averaging
#' these gives [log_loss()]; keeping them per pitch lets two models be compared
#' on the same pitches (see [cluster_bootstrap_diff()]).
#'
#' @param actual `TRUE` or `FALSE` for each pitch.
#' @param predicted The predicted probability that `actual` is `TRUE`.
#' @return A vector, one loss per pitch.
#' @export
pitch_log_loss <- function(actual, predicted) {
  p <- pmin(pmax(predicted, 1e-15), 1 - 1e-15)
  -ifelse(actual, log(p), log(1 - p))
}

#' Compare predicted and actual rates in bins of the prediction
#'
#' @param actual `TRUE` or `FALSE` for each pitch.
#' @param predicted The predicted probability that `actual` is `TRUE`.
#' @param bins The number of equally sized bins, from the lowest prediction to
#'   the highest.
#' @return A tibble with `bin`, `n`, `predicted` (average) and `actual` (the
#'   share that were `TRUE`).
#' @export
calibration_table <- function(actual, predicted, bins = 10) {
  ok <- !is.na(predicted) & !is.na(actual)
  df <- tibble::tibble(actual = actual[ok], predicted = predicted[ok])
  df$bin <- dplyr::ntile(df$predicted, bins)
  dplyr::summarise(df, n = dplyr::n(), predicted = mean(.data$predicted), actual = mean(.data$actual), .by = "bin") |>
    dplyr::arrange(.data$bin)
}

#' Area under the ROC curve
#'
#' The chance that a pitch that was `TRUE` got a higher prediction than one
#' that was `FALSE`, with ties counting half. 0.5 is no better than guessing
#' and 1 is a perfect ranking.
#'
#' @param actual `TRUE` or `FALSE` for each pitch.
#' @param predicted The predicted probability that `actual` is `TRUE`.
#' @return A number, or `NA` if `actual` has only one outcome.
#' @export
auc <- function(actual, predicted) {
  ok <- !is.na(actual) & !is.na(predicted)
  actual <- actual[ok]
  predicted <- predicted[ok]
  n_pos <- as.numeric(sum(actual))
  n_neg <- as.numeric(sum(!actual))
  if (n_pos == 0 || n_neg == 0) return(NA_real_)
  ranks <- rank(predicted)
  (sum(ranks[actual]) - n_pos * (n_pos + 1) / 2) / (n_pos * n_neg)
}

#' Calibration slope and intercept
#'
#' Regresses what happened on the predicted log-odds. A well-calibrated model
#' has a slope of 1 and an intercept of 0. A slope under 1 means the
#' predictions are too extreme; above 1, too timid. A non-zero intercept means
#' they are too high or too low on average.
#'
#' @param actual `TRUE` or `FALSE` for each pitch.
#' @param predicted The predicted probability that `actual` is `TRUE`.
#' @return A one-row tibble with `intercept` and `slope`.
#' @export
calibration_fit <- function(actual, predicted) {
  ok <- !is.na(actual) & !is.na(predicted)
  p <- pmin(pmax(predicted[ok], 1e-6), 1 - 1e-6)
  fit <- stats::glm(actual[ok] ~ stats::qlogis(p), family = stats::binomial())
  tibble::tibble(intercept = unname(stats::coef(fit)[1]), slope = unname(stats::coef(fit)[2]))
}

#' Bootstrap the difference between two models' losses, by cluster
#'
#' Resamples whole clusters (for example, batters) with replacement, because
#' pitches from one batter aren't independent, and recomputes the mean
#' difference in loss each time. A positive difference means model `b` has the
#' lower loss.
#'
#' @param loss_a,loss_b Each pitch's loss under models `a` and `b`, for the
#'   same pitches in the same order (see [pitch_log_loss()]).
#' @param cluster The cluster each pitch belongs to.
#' @param n_boot The number of resamples.
#' @param seed Optional seed, to repeat a result without changing the caller's
#'   random numbers.
#' @param level The width of the interval.
#' @return A one-row tibble: `estimate` (mean of `loss_a - loss_b`), `low`,
#'   `high` and `n_clusters`.
#' @export
cluster_bootstrap_diff <- function(loss_a, loss_b, cluster, n_boot = 1000, seed = NULL, level = 0.95) {
  if (!is.null(seed)) {
    old <- if (exists(".Random.seed", envir = globalenv())) get(".Random.seed", envir = globalenv()) else NULL
    on.exit(if (is.null(old)) rm(".Random.seed", envir = globalenv()) else assign(".Random.seed", old, envir = globalenv()))
    set.seed(seed)
  }
  d <- loss_a - loss_b
  ok <- !is.na(d) & !is.na(cluster)
  d <- d[ok]
  cluster <- cluster[ok]
  sums <- as.numeric(tapply(d, cluster, sum))
  counts <- as.numeric(tapply(d, cluster, length))
  n_clusters <- length(sums)
  boot <- vapply(seq_len(n_boot), function(i) {
    idx <- sample.int(n_clusters, n_clusters, replace = TRUE)
    sum(sums[idx]) / sum(counts[idx])
  }, numeric(1))
  alpha <- (1 - level) / 2
  tibble::tibble(
    estimate = sum(sums) / sum(counts),
    low = unname(stats::quantile(boot, alpha)),
    high = unname(stats::quantile(boot, 1 - alpha)),
    n_clusters = n_clusters
  )
}

#' Bootstrap the slope of `y` on `x` (through the origin), by cluster
#'
#' For checking that a predicted gap `x` is the right size: `y` is what
#' happened. A slope near 1 means the size is right, near 0 means no signal.
#' Resamples whole clusters (for example, batters) with replacement.
#'
#' @param x,y Numbers, one pair per swing, ideally both measured from the same
#'   baseline.
#' @param cluster The cluster each pair belongs to.
#' @param n_boot,seed,level As in [cluster_bootstrap_diff()].
#' @return A one-row tibble: `estimate` (sum of `x * y` over sum of `x^2`),
#'   `low`, `high` and `n_clusters`.
#' @export
cluster_bootstrap_slope <- function(x, y, cluster, n_boot = 1000, seed = NULL, level = 0.95) {
  if (!is.null(seed)) {
    old <- if (exists(".Random.seed", envir = globalenv())) get(".Random.seed", envir = globalenv()) else NULL
    on.exit(if (is.null(old)) rm(".Random.seed", envir = globalenv()) else assign(".Random.seed", old, envir = globalenv()))
    set.seed(seed)
  }
  ok <- !is.na(x) & !is.na(y) & !is.na(cluster)
  xy <- as.numeric(tapply(x[ok] * y[ok], cluster[ok], sum))
  xx <- as.numeric(tapply(x[ok]^2, cluster[ok], sum))
  n_clusters <- length(xy)
  boot <- vapply(seq_len(n_boot), function(i) {
    idx <- sample.int(n_clusters, n_clusters, replace = TRUE)
    sum(xy[idx]) / sum(xx[idx])
  }, numeric(1))
  alpha <- (1 - level) / 2
  tibble::tibble(
    estimate = sum(xy) / sum(xx),
    low = unname(stats::quantile(boot, alpha)),
    high = unname(stats::quantile(boot, 1 - alpha)),
    n_clusters = n_clusters
  )
}
