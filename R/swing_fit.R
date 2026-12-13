# Models of what a swing at a strike produces, for the value of swinging on 3-0.
#
# Two kinds, both elastic net regressions on the batter's and pitcher's traits,
# the situation and the count:
# - "outcome": the chance of each result (ball in play or not, then which);
# - "direct": the runs gained over a foul or miss, in one regression.
# Swings from other counts can join with less weight. Each count has its own
# level (not penalized), so they only teach how hitters differ, and predictions
# are read off at 3-0.

swing_count_groups <- list(hitter = c("3-1", "2-0"), earlier = c("2-1", "1-0", "0-0"), full = "3-2")
swing_trait_columns <- c(
  "b_contact_rate", "b_contact_quality", "b_home_run_rate", "b_hard_hit_rate",
  "p_whiff_rate", "p_contact_quality", "p_home_run_rate", "p_hard_hit_rate"
)
swing_alpha <- 0.5
swing_lambdas <- list(
  binary = exp(seq(log(0.1), log(1e-5), length.out = 20)),
  multi = exp(seq(log(0.1), log(1e-5), length.out = 20)),
  gain = exp(seq(log(0.1), log(1e-5), length.out = 20))
)

#' Swings ready for a swing model
#'
#' @param swings Swings with `season`, `batter`, `pitcher`, `state_pre` and
#'   `value` (the result priced on 3-0).
#' @param batter_traits,pitcher_traits Output of [prior_characteristics()] with
#'   [swing_characteristics()].
#' @param prices Output of [price_swing_results()].
#' @return `swings` with the traits (`b_`, `p_`) and `gain`, the runs over a
#'   foul or miss in the same state. A player without traits gets the season's
#'   average.
#' @export
swing_model_data <- function(swings, batter_traits, pitcher_traits, prices) {
  add <- function(data, traits, role, who) {
    names_ <- names(swing_characteristics(role))
    at <- match(paste(data[[role]], data$season), paste(traits[[role]], traits$season))
    for (name in names_) {
      value <- traits[[name]][at]
      average <- tapply(traits[[name]], traits$season, mean)
      value[is.na(at)] <- average[as.character(data$season[is.na(at)])]
      data[[paste0(who, "_", name)]] <- as.numeric(value)
    }
    data
  }
  swings <- add(swings, batter_traits, "batter", "b")
  swings <- add(swings, pitcher_traits, "pitcher", "p")
  strike <- prices[prices$result == "foul_or_miss", ]
  swings$gain <- swings$value - strike$value[match(swings$state_pre, strike$state)]
  swings
}

#' How much each swing counts when fitting a swing model
#'
#' @param count_pre The count before each swing.
#' @param weights Named weights for the groups `hitter` (3-1, 2-0), `earlier`
#'   (2-1, 1-0, 0-0) and `full` (3-2). 3-0 swings count 1, other counts 0.
#' @return A numeric vector.
#' @export
swing_weights <- function(count_pre, weights) {
  out <- ifelse(count_pre == "3-0", 1, 0)
  for (group in names(swing_count_groups)) {
    out[count_pre %in% swing_count_groups[[group]]] <- weights[[group]]
  }
  out
}

#' The inputs of a swing model, as a matrix
#'
#' @param data Swings with the traits from [swing_characteristics()] (prefixed
#'   `b_` and `p_`), `stand`, `p_throws`, `outs_pre`, `bases_pre`, `inning`,
#'   `score_margin`, `n_thruorder_pitcher`, `pitcher_home` and `count_pre`.
#' @return A numeric matrix, one row per swing.
#' @export
swing_inputs <- function(data) {
  situation <- cbind(
    same_hand = data$stand == data$p_throws, outs = data$outs_pre,
    on1 = substr(data$bases_pre, 1, 1) == "1", on2 = substr(data$bases_pre, 2, 2) == "2",
    on3 = substr(data$bases_pre, 3, 3) == "3", inning = data$inning, score_margin = data$score_margin,
    times_through = data$n_thruorder_pitcher, pitcher_home = data$pitcher_home
  )
  counts <- unlist(swing_count_groups, use.names = FALSE)
  count <- vapply(counts, function(c) as.numeric(data$count_pre == c), numeric(nrow(data)))
  count <- matrix(count, nrow = nrow(data), dimnames = list(NULL, paste0("count_", counts)))
  x <- cbind(as.matrix(data[swing_trait_columns]), situation, count)
  storage.mode(x) <- "double"
  x
}

# One penalty path of one regression; inputs that never vary are left out.
swing_path <- function(x, y, w, family, lambda) {
  cols <- colnames(x)[apply(x, 2, function(v) any(v != v[1]))]
  old <- glmnet::glmnet.control()
  on.exit(do.call(glmnet::glmnet.control, old))
  glmnet::glmnet.control(fdev = 0, devmax = 1)
  fit <- glmnet::glmnet(
    x[, cols], y, weights = w, family = family, alpha = swing_alpha, lambda = lambda,
    penalty.factor = as.numeric(!startsWith(cols, "count_"))
  )
  list(fit = fit, cols = cols, lambda = lambda)
}

# Predictions at 3-0 for every penalty in the path: the count inputs are off.
# A path that stopped early repeats its last penalty's predictions.
path_predict <- function(path, x) {
  x[, startsWith(colnames(x), "count_")] <- 0
  p <- stats::predict(path$fit, x[, path$cols, drop = FALSE], type = "response")
  last <- if (length(dim(p)) == 3) dim(p)[3] else ncol(p)
  at <- pmin(seq_along(path$lambda), last)
  if (length(dim(p)) == 3) p[, , at, drop = FALSE] else p[, at, drop = FALSE]
}

swing_fit_paths <- function(x, data, w, kind, lambdas) {
  keep <- w > 0
  if (kind == "direct") {
    return(list(gain = swing_path(x[keep, ], data$gain[keep], w[keep], "gaussian", lambdas$gain)))
  }
  in_play <- data$result != "foul_or_miss"
  keep_play <- keep & in_play
  list(
    binary = swing_path(x[keep, ], as.numeric(in_play[keep]), w[keep], "binomial", lambdas$binary),
    multi = swing_path(x[keep_play, ], droplevels(data$result[keep_play]), w[keep_play], "multinomial", lambdas$multi)
  )
}

#' Fit a swing model
#'
#' @param train Swings as for [swing_inputs()], with `result` (from
#'   [swing_result()]) and, for the direct model, `gain` (runs over a foul or
#'   miss).
#' @param kind `"outcome"` or `"direct"`.
#' @param weights Group weights, as in [swing_weights()].
#' @param lambda Penalties: `c(binary =, multi =)` or `c(gain =)`.
#' @return A model for [predict_swing_model()].
#' @export
fit_swing_model <- function(train, kind = c("outcome", "direct"), weights, lambda) {
  kind <- match.arg(kind)
  paths <- swing_fit_paths(swing_inputs(train), train, swing_weights(train$count_pre, weights), kind, as.list(lambda))
  list(kind = kind, weights = weights, paths = paths)
}

#' Predict swings as if they were on 3-0
#'
#' @param model From [fit_swing_model()].
#' @param newdata Swings or matchups as for [swing_inputs()].
#' @return For an outcome model, a matrix with one column per [swing_results]
#'   (chances adding to one); for a direct model, the runs gained over a foul or
#'   miss.
#' @export
predict_swing_model <- function(model, newdata) {
  x <- swing_inputs(newdata)
  if (model$kind == "direct") return(unname(path_predict(model$paths$gain, x)[, 1]))
  in_play <- path_predict(model$paths$binary, x)[, 1]
  which <- path_predict(model$paths$multi, x)[, , 1, drop = FALSE]
  out <- matrix(0, nrow(x), length(swing_results), dimnames = list(NULL, swing_results))
  out[, "foul_or_miss"] <- 1 - in_play
  classes <- dimnames(which)[[2]]
  out[, classes] <- in_play * matrix(which, nrow = nrow(x))
  out
}

# Losses on 3-0 swings, one column per penalty, for each part of the model.
swing_losses <- function(paths, x, data, kind) {
  if (kind == "direct") return(list(gain = (data$gain - path_predict(paths$gain, x))^2))
  clip <- function(p) pmax(p, 1e-12)
  in_play <- data$result != "foul_or_miss"
  p <- path_predict(paths$binary, x)
  # Arithmetic, not ifelse(), which would keep only the first penalty.
  binary <- -log(clip(p * in_play + (1 - p) * !in_play))
  multi <- matrix(0, nrow(x), length(paths$multi$lambda))
  if (any(in_play)) {
    q <- path_predict(paths$multi, x[in_play, , drop = FALSE])
    at <- cbind(seq_len(sum(in_play)), match(as.character(data$result[in_play]), dimnames(q)[[2]]))
    multi[in_play, ] <- vapply(seq_len(dim(q)[3]), function(k) {
      -log(clip(matrix(q[, , k], nrow = sum(in_play))[at]))
    }, numeric(sum(in_play)))
  }
  list(binary = binary, multi = multi)
}

# Leave one training season out at a time, scoring its 3-0 swings; then take the
# penalty that did best on them.
swing_cv <- function(x, data, weights, kind) {
  w <- swing_weights(data$count_pre, weights)
  target <- which(data$count_pre == "3-0")
  parts <- NULL
  for (s in sort(unique(data$season))) {
    held <- target[data$season[target] == s]
    if (length(held) == 0) next
    out <- data$season != s
    paths <- swing_fit_paths(x[out, ], data[out, ], w[out], kind, swing_lambdas)
    loss <- swing_losses(paths, x[held, , drop = FALSE], data[held, ], kind)
    if (is.null(parts)) parts <- lapply(loss, function(l) matrix(0, length(target), ncol(l)))
    for (name in names(loss)) parts[[name]][match(held, target), ] <- loss[[name]]
  }
  best <- lapply(parts, function(l) which.min(colMeans(l)))
  list(
    loss = Reduce(`+`, Map(function(l, b) l[, b], parts, best)),
    lambda = vapply(names(parts), function(n) swing_lambdas[[n]][best[[n]]], numeric(1))
  )
}

#' Which count weights to use
#'
#' The least total weight among those scoring within one standard error of the
#' best, comparing the same 3-0 swings, so other counts only join when they
#' clearly help.
#'
#' @param losses Matrix of losses, one row per 3-0 swing and one column per row
#'   of `grid`.
#' @param grid Data frame of group weights.
#' @return The chosen row of `grid`.
#' @export
choose_swing_weights <- function(losses, grid) {
  best <- which.min(colMeans(losses))
  d <- losses - losses[, best]
  close <- which(colMeans(d) <= apply(d, 2, stats::sd) / sqrt(nrow(d)))
  unname(close[order(rowSums(grid[close, , drop = FALSE]), colMeans(losses)[close])][1])
}

#' Search the count weights on a set of training seasons
#'
#' @param train Swings as for [fit_swing_model()].
#' @param kind `"outcome"` or `"direct"`.
#' @param grid Data frame of group weights to try; it must include all zeros.
#' @param cores Combinations to fit at once.
#' @return A tibble with one row per version: `"3-0 only"`, `"plus <group>"`
#'   (the best weight for that group alone) and `"learned"` (from
#'   [choose_swing_weights()]), with the weights, penalties and mean loss.
#' @export
search_swing_weights <- function(train, kind, grid, cores = 1) {
  x <- swing_inputs(train)
  runs <- parallel::mclapply(seq_len(nrow(grid)), function(i) swing_cv(x, train, unlist(grid[i, ]), kind), mc.cores = cores)
  failed <- vapply(runs, inherits, logical(1), "try-error")
  if (any(failed)) stop(runs[failed][[1]], call. = FALSE)
  losses <- do.call(cbind, lapply(runs, `[[`, "loss"))
  means <- colMeans(losses)
  used <- as.matrix(grid) > 0
  picks <- list("3-0 only" = which(rowSums(used) == 0)[1])
  for (group in colnames(grid)) {
    alone <- which(used[, group] & rowSums(used) == 1)
    if (length(alone) > 0) picks[[paste("plus", group)]] <- alone[which.min(means[alone])]
  }
  picks$learned <- choose_swing_weights(losses, grid)
  dplyr::bind_rows(lapply(names(picks), function(v) {
    i <- picks[[v]]
    tibble::tibble(version = v, grid[i, , drop = FALSE], !!!as.list(runs[[i]]$lambda), cv_loss = means[[i]])
  }))
}

#' Test a swing model on one season after another
#'
#' For each test season, searches the count weights and penalties on the earlier
#' seasons only, then predicts that season's 3-0 swings with each version.
#'
#' @inheritParams search_swing_weights
#' @param data Swings from every season, as for [fit_swing_model()].
#' @param test_seasons Seasons to predict.
#' @return A list: `predictions` (the test season's 3-0 swings with `version`
#'   and the chance of each result, or `gain_hat`) and `choices` (weights and
#'   penalties by `season` and `version`).
#' @export
rolling_swing_test <- function(data, kind, test_seasons, grid, cores = 1) {
  keys <- intersect(c("game_pk", "at_bat_number", "pitch_number", "batter", "pitcher", "state_pre", "result", "gain"), names(data))
  results <- lapply(test_seasons, function(s) {
    train <- data[data$season < s, ]
    test <- data[data$season == s & data$count_pre == "3-0", ]
    message("Season ", s, " (", match(s, test_seasons), " of ", length(test_seasons), "): searching the weights...")
    choices <- search_swing_weights(train, kind, grid, cores)
    predictions <- dplyr::bind_rows(lapply(seq_len(nrow(choices)), function(i) {
      row <- choices[i, ]
      lambda <- unlist(row[intersect(names(swing_lambdas), names(row))])
      model <- fit_swing_model(train, kind, unlist(row[names(swing_count_groups)]), lambda)
      p <- predict_swing_model(model, test)
      p <- if (kind == "direct") tibble::tibble(gain_hat = p) else tibble::as_tibble(p)
      dplyr::bind_cols(tibble::tibble(season = test$season, version = row$version), test[keys], p)
    }))
    list(predictions = predictions, choices = dplyr::bind_cols(tibble::tibble(season = s), choices))
  })
  list(
    predictions = dplyr::bind_rows(lapply(results, `[[`, "predictions")),
    choices = dplyr::bind_rows(lapply(results, `[[`, "choices"))
  )
}
