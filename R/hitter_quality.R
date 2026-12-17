# A score for how good a hitter's swings at strikes are expected to be, from the
# traits step 14 measures (shrunk toward the league, from earlier seasons).

hitter_quality_traits <- c("b_contact_rate", "b_contact_quality", "b_home_run_rate", "b_hard_hit_rate", "b_was_pitcher")

# Chances of each swing result for a design matrix, as a matrix with one column
# per result. A result that never happened in training gets chance 0.
fit_result_chances <- function(x, result, lambda = 1e-5) {
  present <- swing_results[swing_results %in% as.character(result)]
  y <- factor(as.character(result), levels = present)
  family <- if (length(present) > 2) "multinomial" else "binomial"
  fit <- glmnet::glmnet(x, y, family = family, alpha = 0, lambda = lambda, standardize = FALSE)
  list(fit = fit, present = present, family = family)
}

predict_result_chances <- function(model, x) {
  p <- stats::predict(model$fit, x, type = "response", s = model$fit$lambda[1])
  if (model$family == "multinomial") {
    p <- p[, , 1, drop = TRUE]
    if (is.null(dim(p))) p <- matrix(p, nrow = 1, dimnames = list(NULL, names(p)))
  } else {
    p <- cbind(1 - as.numeric(p), as.numeric(p))
  }
  out <- matrix(0, nrow(x), length(swing_results), dimnames = list(NULL, swing_results))
  out[, model$present] <- p
  out
}

quality_matrix <- function(model, traits) {
  check_has_cols(traits, hitter_quality_traits)
  x <- as.matrix(traits[hitter_quality_traits])
  if (anyNA(x)) stop("Some hitters' traits are missing; fill them in before scoring.", call. = FALSE)
  sweep(sweep(x, 2, model$center), 2, model$scale, "/")
}

#' Fit the hitter-quality score
#'
#' A multinomial regression of a swing's result on the batter's traits, with a
#' level for each count, so the score isn't muddied by which counts a hitter
#' swings in.
#'
#' @param swings Swings at strikes with `result` (see [swing_result()]),
#'   `count_pre` and the batter traits `b_contact_rate`, `b_contact_quality`,
#'   `b_home_run_rate`, `b_hard_hit_rate` (from [swing_model_data()]) and
#'   `b_was_pitcher` (1 if the batter pitched, and never had a full season of
#'   plate appearances, in the seasons before; 0 otherwise).
#' @param values What each result is worth, a numeric vector named by
#'   [swing_results] (for example the league average price of each result).
#' @return A model for [hitter_quality()].
#' @export
fit_hitter_quality <- function(swings, values) {
  if (!all(swing_results %in% names(values))) stop("Give `values` for every result in swing_results.", call. = FALSE)
  check_has_cols(swings, c("result", "count_pre", hitter_quality_traits))
  x <- as.matrix(swings[hitter_quality_traits])
  center <- colMeans(x)
  scale <- apply(x, 2, stats::sd)
  counts <- sort(setdiff(unique(swings$count_pre), "3-0"))
  model <- list(center = center, scale = scale, counts = counts, values = values[swing_results])
  z <- quality_matrix(model, swings)
  design <- cbind(z, count_dummies(swings$count_pre, counts))
  model$chances <- fit_result_chances(design, swings$result)
  model
}

count_dummies <- function(count_pre, counts) {
  out <- vapply(counts, function(c) as.numeric(count_pre == c), numeric(length(count_pre)))
  matrix(out, nrow = length(count_pre), dimnames = list(NULL, paste0("count_", counts)))
}

#' A hitter's quality score
#'
#' The runs a swing at a strike is expected to gain on 3-0, from the hitter's
#' traits alone, at the model's league prices. Higher is better.
#'
#' @param model From [fit_hitter_quality()].
#' @param traits Rows with the batter traits, one per swing or per batter.
#' @return One number per row of `traits`.
#' @export
hitter_quality <- function(model, traits) {
  z <- quality_matrix(model, traits)
  design <- cbind(z, matrix(0, nrow(z), length(model$counts), dimnames = list(NULL, paste0("count_", model$counts))))
  chances <- predict_result_chances(model$chances, design)
  as.numeric(chances %*% model$values)
}
