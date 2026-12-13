# Fitting and predicting the zone model: the chance a pitch is in the strike
# zone, from the count, the game situation, the pitcher and the batter.
#
# Four kinds of model share one interface (fit_zone_model() and predict_zone())
# so they can be scored against each other on the same pitches. They differ in
# how they use the inputs: boosted trees (xgboost), a mixed model with random
# effects for pitchers and batters (mgcv::bam, an empirical-Bayes fit), a
# penalized regression (glmnet) and a plain logistic regression.

zone_feature_groups <- c("count", "situation", "hand", "pitcher", "batter")

#' Join each pitch to its pitcher's and batter's characteristics
#'
#' Adds the characteristics from [prior_characteristics()] for the pitch's
#' season, with the pitcher's columns prefixed `p_` and the batter's `b_`
#' (including `p_has_history` and `b_has_history`). Pitches whose pitcher or
#' batter has no characteristics for that season (all of the first season)
#' are dropped.
#'
#' @param pitches Pitches with `pitcher`, `batter` and `season`.
#' @param pitcher_chars,batter_chars Output of [prior_characteristics()] for
#'   pitchers and batters.
#' @return `pitches` with the characteristic columns added.
#' @export
zone_model_data <- function(pitches, pitcher_chars, batter_chars) {
  prefix <- function(chars, role, who) {
    keep <- setdiff(names(chars), c(role, "season", "n_prior"))
    names(chars)[match(keep, names(chars))] <- paste0(who, "_", keep)
    chars
  }
  p <- prefix(pitcher_chars, "pitcher", "p")
  b <- prefix(batter_chars, "batter", "b")
  out <- dplyr::inner_join(pitches, p, by = c("pitcher", "season"))
  dplyr::inner_join(out, b, by = c("batter", "season"))
}

#' Turn pitches into the numbers a zone model reads
#'
#' Builds a numeric matrix from the groups of inputs asked for:
#'
#' - `"count"`: the count as 0/1 columns, with 0-0 as the reference.
#' - `"situation"`: outs, runners on each base, score margin (clipped to
#'   +/-5), inning (at most 10), times through the order (1 to 4) and whether
#'   the pitcher is the home team.
#' - `"hand"`: batter and pitcher handedness.
#' - `"pitcher"`, `"batter"`: their characteristics from
#'   [zone_model_data()], and whether they have any history.
#'
#' Columns that aren't 0/1 are standardised (mean 0, standard deviation 1);
#' a missing value becomes the mean. Pass the `scaling` from the training data
#' to treat new data the same way.
#'
#' @param data Pitches from [zone_model_data()].
#' @param groups Which groups of inputs to build.
#' @param scaling The `scaling` returned for the training data, or `NULL` to
#'   work it out from `data`.
#' @return A list with `x` (the matrix) and `scaling` (a tibble of `name`,
#'   `mean` and `sd`).
#' @export
zone_features <- function(data, groups = zone_feature_groups, scaling = NULL) {
  bad <- setdiff(groups, zone_feature_groups)
  if (length(bad) > 0) stop("Unknown input groups: ", paste(bad, collapse = ", "), call. = FALSE)
  cols <- list()
  if ("count" %in% groups) {
    check_has_cols(data, "count_pre")
    for (cnt in count_states[-1]) cols[[paste0("count_", gsub("-", "_", cnt))]] <- as.numeric(data$count_pre == cnt)
  }
  if ("situation" %in% groups) {
    check_has_cols(data, c("bases_pre", "outs_pre", "score_margin", "inning", "n_thruorder_pitcher", "pitcher_home"))
    cols$outs_pre <- as.numeric(data$outs_pre)
    cols$on1 <- as.numeric(substr(data$bases_pre, 1, 1) == "1")
    cols$on2 <- as.numeric(substr(data$bases_pre, 2, 2) == "2")
    cols$on3 <- as.numeric(substr(data$bases_pre, 3, 3) == "3")
    cols$score_margin_c <- pmin(pmax(data$score_margin, -5), 5)
    cols$inning_c <- pmin(data$inning, 10)
    cols$thru_order_c <- pmin(pmax(data$n_thruorder_pitcher, 1), 4)
    cols$pitcher_home <- as.numeric(data$pitcher_home)
  }
  if ("hand" %in% groups) {
    check_has_cols(data, c("stand", "p_throws"))
    cols$stand_r <- as.numeric(data$stand == "R")
    cols$throws_r <- as.numeric(data$p_throws == "R")
  }
  for (role in intersect(c("pitcher", "batter"), groups)) {
    who <- if (role == "pitcher") "p" else "b"
    wanted <- paste0(who, "_", c(characteristic_names(role), "has_history"))
    check_has_cols(data, wanted)
    for (nm in wanted) cols[[nm]] <- as.numeric(data[[nm]])
  }
  x <- do.call(cbind, cols)
  if (is.null(x)) x <- matrix(numeric(0), nrow = nrow(data), ncol = 0)

  if (is.null(scaling)) {
    varied <- apply(x, 2, function(v) length(unique(v[!is.na(v)])) > 2)
    names_ <- colnames(x)[varied]
    scaling <- tibble::tibble(
      name = names_,
      mean = unname(colMeans(x[, names_, drop = FALSE], na.rm = TRUE)),
      sd = unname(apply(x[, names_, drop = FALSE], 2, stats::sd, na.rm = TRUE))
    )
    scaling$sd[is.na(scaling$sd) | scaling$sd == 0] <- 1
  }
  for (i in seq_len(nrow(scaling))) {
    nm <- scaling$name[i]
    if (!nm %in% colnames(x)) next
    v <- x[, nm]
    v[is.na(v)] <- scaling$mean[i]
    x[, nm] <- (v - scaling$mean[i]) / scaling$sd[i]
  }
  x[is.na(x)] <- 0
  list(x = x, scaling = scaling)
}

#' Each player's rate with their own season left out
#'
#' For every pitch, the share of the outcome among the same player's pitches
#' in OTHER seasons, shrunk toward the overall rate, `(sum + k * overall) /
#' (n + k)`. A model trained on these can't see a pitch's own season in the
#' player's rate. With no other seasons, the overall rate.
#'
#' @param id The player of each pitch.
#' @param season The season of each pitch.
#' @param y `TRUE` or `FALSE` for each pitch.
#' @param k Pitches' worth of weight the overall rate gets.
#' @return A vector, one rate per pitch.
#' @export
season_loo_rate <- function(id, season, y, k = 100) {
  y <- as.numeric(y)
  overall <- mean(y, na.rm = TRUE)
  d <- tibble::tibble(id = id, season = season, y = y)
  by_id <- dplyr::summarise(d, id_sum = sum(.data$y, na.rm = TRUE), id_n = sum(!is.na(.data$y)), .by = "id")
  by_season <- dplyr::summarise(d, s_sum = sum(.data$y, na.rm = TRUE), s_n = sum(!is.na(.data$y)), .by = c("id", "season"))
  m <- dplyr::left_join(d, by_id, by = "id")
  m <- dplyr::left_join(m, by_season, by = c("id", "season"))
  num <- m$id_sum - m$s_sum
  n <- m$id_n - m$s_n
  rate <- (num + k * overall) / (n + k)
  rate[is.na(rate) | n + k == 0] <- overall
  rate
}

# A player's rate from the training pitches, for pitches in new data.
id_rate_table <- function(id, y) {
  d <- tibble::tibble(id = id, y = as.numeric(y))
  dplyr::summarise(d, sum = sum(.data$y, na.rm = TRUE), n = sum(!is.na(.data$y)), .by = "id")
}

id_rate <- function(table, id, overall, k) {
  m <- tibble::tibble(id = id) |> dplyr::left_join(table, by = "id")
  num <- ifelse(is.na(m$sum), 0, m$sum)
  n <- ifelse(is.na(m$n), 0, m$n)
  rate <- (num + k * overall) / (n + k)
  rate[n + k == 0] <- overall
  rate
}

pool_ids <- function(x, known) {
  x <- as.character(x)
  factor(ifelse(x %in% known, x, "other"), levels = c(known, "other"))
}

# Everything the model reads for `data`, as a matrix. `recipe` is what was
# worked out on the training data.
zone_x <- function(recipe, data) {
  x <- zone_features(data, recipe$groups, scaling = recipe$scaling)$x[, recipe$base_features, drop = FALSE]
  if (recipe$model == "xgboost" && recipe$id) {
    x <- cbind(
      x,
      p_id_rate = id_rate(recipe$id_tables$pitcher, data$pitcher, recipe$overall, recipe$k_id),
      b_id_rate = id_rate(recipe$id_tables$batter, data$batter, recipe$overall, recipe$k_id)
    )
  }
  if (recipe$count_interactions != "none") x <- cbind(x, count_interaction_cols(x, data$count_pre, recipe$count_interactions))
  x
}

# The players' columns (traits and handedness), each multiplied by the 3-0 flag
# or by the balls and the strikes, so their effects can change with the count.
count_interaction_cols <- function(x, count, kind) {
  traits <- x[, grep("^([pb]_|stand_r$|throws_r$)", colnames(x)), drop = FALSE]
  by <- if (kind == "3-0") {
    list("3_0" = as.numeric(count == "3-0"))
  } else {
    list(balls = as.numeric(substr(count, 1, 1)), strikes = as.numeric(substr(count, 3, 3)))
  }
  do.call(cbind, unname(Map(function(value, name) {
    out <- traits * value
    colnames(out) <- paste0(colnames(traits), ":", name)
    out
  }, by, names(by))))
}

at_3_0 <- function(data) as.numeric(data$count_pre == "3-0")

# Data frame for mgcv: the numbers plus the pooled pitcher and batter, and the 3-0 flag.
bam_frame <- function(x, data, known) {
  df <- as.data.frame(x)
  df$pitcher_f <- pool_ids(data$pitcher, known$pitcher)
  df$batter_f <- pool_ids(data$batter, known$batter)
  df$at_3_0 <- at_3_0(data)
  df
}

# Sparse 0/1 columns for each pitcher and batter, plus an "other" for each.
id_sparse <- function(data, known) {
  one_hot <- function(f, prefix) {
    m <- Matrix::sparseMatrix(i = seq_along(f), j = as.integer(f), x = 1, dims = c(length(f), nlevels(f)))
    colnames(m) <- paste0(prefix, "_", levels(f))
    m
  }
  Matrix::cbind2(
    one_hot(pool_ids(data$pitcher, known$pitcher), "pitcher"),
    one_hot(pool_ids(data$batter, known$batter), "batter")
  )
}

# Pitches in game order, when they carry the columns that identify them. Arrow
# returns rows in no fixed order, and the trees sample rows by position.
pitch_order <- function(data) {
  keys <- c("game_pk", "at_bat_number", "pitch_number")
  if (!all(keys %in% names(data))) return(data)
  data[order(data$game_pk, data$at_bat_number, data$pitch_number), ]
}

#' Fit a zone model
#'
#' Fits one of four kinds of model to the chance a pitch is in the strike
#' zone, so they can be compared on the same pitches:
#'
#' - `"xgboost"`: boosted trees, with early stopping on `valid` if given. With
#'   `id = TRUE` it also gets each pitcher's and batter's overall rate in the
#'   training data, computed with the pitch's own season left out
#'   ([season_loo_rate()]).
#' - `"bam"`: a logistic mixed model ([mgcv::bam()]) with the inputs as fixed
#'   effects. With `id = TRUE` it adds a shrunk random effect for each pitcher
#'   and batter, and with `deviation_3_0 = TRUE` another that applies only at
#'   3-0, so a player can behave differently there.
#' - `"glmnet"`: an elastic-net logistic regression. With `id = TRUE` every
#'   pitcher and batter gets a penalized 0/1 column. The penalty is chosen on
#'   `valid` if given, otherwise by cross-validation.
#' - `"logistic"`: a plain logistic regression on the inputs. Pitcher and batter
#'   identity aren't used.
#'
#' Pitches with `game_pk`, `at_bat_number` and `pitch_number` are put in game
#' order first, so the same pitches and seed give the same model however the
#' rows arrived.
#'
#' Pitchers and batters with fewer than `min_pitches` training pitches share an
#' "other" level, which is also what players the model has never seen get.
#'
#' @param train Pitches from [zone_model_data()] with `in_strike_zone`.
#' @param model One of `"xgboost"`, `"bam"`, `"glmnet"`, `"logistic"`.
#' @param groups Which groups of inputs to use, see [zone_features()].
#' @param id Whether to use pitcher and batter identity.
#' @param keep Optional: use only these input columns, besides the count.
#' @param valid Optional pitches to choose the number of trees (xgboost) or the
#'   penalty (glmnet) on.
#' @param min_pitches Fewest training pitches for a player to have a level.
#' @param nthreads Threads to use.
#' @param params Extra xgboost parameters, such as `max_depth` and `eta`.
#' @param nrounds The most trees xgboost may grow.
#' @param deviation_3_0 Add the 3-0-only player effect (`"bam"` with `id`).
#' @param alpha The elastic-net mix for `"glmnet"` (1 is the lasso, 0 ridge).
#' @param count_interactions Let the effects of the pitcher's and batter's
#'   characteristics and handedness change with the count (`"glmnet"` and
#'   `"logistic"` only, with `"count"` among the `groups`): `"3-0"` adds a
#'   separate effect at 3-0, `"balls_strikes"` an effect per ball and per
#'   strike. The default, `"none"`, gives one effect for every count.
#' @param season_folds Without `valid`, choose the `"glmnet"` penalty by leaving
#'   one season out at a time instead of by random folds.
#' @return A fitted model for [predict_zone()].
#' @export
fit_zone_model <- function(train, model = c("xgboost", "bam", "glmnet", "logistic"), groups = zone_feature_groups,
                           id = FALSE, keep = NULL, valid = NULL, min_pitches = 200, nthreads = 4,
                           params = list(), nrounds = 500, deviation_3_0 = FALSE, alpha = 0.5,
                           count_interactions = c("none", "3-0", "balls_strikes"), season_folds = FALSE) {
  model <- match.arg(model)
  count_interactions <- match.arg(count_interactions)
  if (count_interactions != "none") {
    if (!model %in% c("glmnet", "logistic")) stop("count_interactions needs a glmnet or logistic model.", call. = FALSE)
    if (!"count" %in% groups) stop("count_interactions needs the count among the input groups.", call. = FALSE)
  }
  train <- pitch_order(train[!is.na(train$in_strike_zone), ])
  y <- as.numeric(train$in_strike_zone)

  f <- zone_features(train, groups)
  base <- colnames(f$x)
  if (!is.null(keep)) base <- base[base %in% c(keep, grep("^count_", base, value = TRUE))]
  base <- base[apply(f$x[, base, drop = FALSE], 2, function(v) length(unique(v)) > 1)]
  overall <- mean(y)
  recipe <- list(
    model = model, groups = groups, scaling = f$scaling, base_features = base, id = id,
    overall = overall, k_id = 100, count_interactions = count_interactions
  )
  known <- list()
  if (id && model != "logistic") {
    for (who in c("pitcher", "batter")) {
      counts <- table(train[[who]])
      known[[who]] <- sort(names(counts)[counts >= min_pitches])
      if (length(known[[who]]) == 0) {
        stop("No ", who, " has ", min_pitches, " pitches to get an effect of their own. Lower min_pitches.", call. = FALSE)
      }
    }
  }
  recipe$known <- known
  if (id && model == "xgboost") {
    recipe$id_tables <- list(pitcher = id_rate_table(train$pitcher, y), batter = id_rate_table(train$batter, y))
  }

  x <- zone_x(recipe, train)
  if (id && model == "xgboost") {
    x[, "p_id_rate"] <- season_loo_rate(train$pitcher, train$season, y, recipe$k_id)
    x[, "b_id_rate"] <- season_loo_rate(train$batter, train$season, y, recipe$k_id)
  }
  recipe$features <- colnames(x)
  recipe$nthreads <- nthreads
  fit <- c(recipe, list(deviation_3_0 = deviation_3_0))

  if (model == "xgboost") {
    dtrain <- xgboost::xgb.DMatrix(x, label = y)
    p <- utils::modifyList(list(
      objective = "binary:logistic", eval_metric = "logloss", max_depth = 6, eta = 0.1,
      subsample = 0.8, colsample_bytree = 0.8, min_child_weight = 50, nthread = nthreads
    ), params)
    evals <- NULL
    if (!is.null(valid)) {
      valid <- valid[!is.na(valid$in_strike_zone), ]
      evals <- list(valid = xgboost::xgb.DMatrix(zone_x(recipe, valid), label = as.numeric(valid$in_strike_zone)))
    }
    booster <- xgboost::xgb.train(
      p, dtrain, nrounds = nrounds, evals = evals,
      early_stopping_rounds = if (is.null(evals)) NULL else 30, verbose = 0
    )
    best <- attributes(booster)$early_stop$best_iteration
    fit$booster <- booster
    fit$best_round <- if (is.null(best)) xgboost::xgb.get.num.boosted.rounds(booster) else as.integer(best)
  } else if (model == "bam") {
    df <- bam_frame(x, train, known)
    df$y <- y
    rhs <- colnames(x)
    if (id) {
      rhs <- c(rhs, 's(pitcher_f, bs = "re")', 's(batter_f, bs = "re")')
      if (deviation_3_0) rhs <- c(rhs, 's(pitcher_f, bs = "re", by = at_3_0)', 's(batter_f, bs = "re", by = at_3_0)')
    }
    formula <- stats::as.formula(paste("y ~", paste(rhs, collapse = " + ")))
    # mgcv's fast "discrete" fitting needs at least one smooth, which only the random effects are.
    # (Some R builds have no OpenMP, so extra threads may not help; mgcv says so on every fit.)
    fit$bam <- withCallingHandlers(
      mgcv::bam(formula, data = df, family = stats::binomial(), method = "fREML", discrete = id, nthreads = nthreads),
      warning = function(w) {
        if (grepl("numerically 0 or 1|openMP not available", conditionMessage(w))) invokeRestart("muffleWarning")
      }
    )
  } else if (model == "glmnet") {
    xs <- Matrix::Matrix(x, sparse = TRUE)
    if (id) xs <- Matrix::cbind2(xs, id_sparse(train, known))
    if (is.null(valid)) {
      folds <- if (season_folds) list(foldid = as.integer(factor(train$season))) else list(nfolds = 3)
      cv <- do.call(glmnet::cv.glmnet, c(list(xs, y, family = "binomial", alpha = alpha, standardize = FALSE), folds))
      fit$glmnet <- cv$glmnet.fit
      fit$lambda <- cv$lambda.min
    } else {
      valid <- valid[!is.na(valid$in_strike_zone), ]
      vx <- Matrix::Matrix(zone_x(recipe, valid), sparse = TRUE)
      if (id) vx <- Matrix::cbind2(vx, id_sparse(valid, known))
      path <- glmnet::glmnet(xs, y, family = "binomial", alpha = alpha, nlambda = 25, lambda.min.ratio = 1e-5, standardize = FALSE)
      p_valid <- stats::predict(path, newx = vx, type = "response")
      losses <- apply(p_valid, 2, function(p) log_loss(valid$in_strike_zone, p))
      fit$glmnet <- path
      fit$lambda <- path$lambda[which.min(losses)]
    }
  } else {
    coefs <- stats::glm.fit(cbind(1, x), y, family = stats::binomial())$coefficients
    coefs[is.na(coefs)] <- 0
    fit$coefs <- coefs
  }
  structure(fit, class = "zone_model")
}

#' Predict the chance a pitch is in the strike zone
#'
#' @param fit A model from [fit_zone_model()].
#' @param newdata Pitches from [zone_model_data()].
#' @param count Optional count to plug in for every pitch, such as `"3-0"`, in
#'   place of the pitch's own. Everything else stays as it was.
#' @return A vector of probabilities, one per pitch.
#' @export
predict_zone <- function(fit, newdata, count = NULL) {
  if (!is.null(count)) {
    newdata$count_pre <- count
    newdata$balls <- as.integer(substr(count, 1, 1))
    newdata$strikes <- as.integer(substr(count, 3, 3))
  }
  x <- zone_x(fit, newdata)
  if (fit$model == "xgboost") {
    return(as.numeric(stats::predict(fit$booster, xgboost::xgb.DMatrix(x), iterationrange = c(1L, fit$best_round))))
  }
  if (fit$model == "bam") {
    df <- bam_frame(x, newdata, fit$known)
    return(as.numeric(withCallingHandlers(
      stats::predict(fit$bam, newdata = df, type = "response", newdata.guaranteed = TRUE, discrete = FALSE),
      warning = function(w) if (grepl("factor levels", conditionMessage(w))) invokeRestart("muffleWarning")
    )))
  }
  if (fit$model == "glmnet") {
    xs <- Matrix::Matrix(x, sparse = TRUE)
    if (fit$id) xs <- Matrix::cbind2(xs, id_sparse(newdata, fit$known))
    return(as.numeric(stats::predict(fit$glmnet, newx = xs, s = fit$lambda, type = "response")))
  }
  as.numeric(stats::plogis(cbind(1, x) %*% fit$coefs))
}

#' The inputs a boosted-tree model leans on most
#'
#' Ranks the inputs by their gain (how much they improve the model's splits),
#' leaving out the count dummies and the players' own rates. Used to pick a
#' short list of inputs for a simpler model.
#'
#' @param fit An `"xgboost"` model from [fit_zone_model()].
#' @param k How many to return.
#' @param exclude A pattern of input names to leave out.
#' @return A character vector of the top `k` input names.
#' @export
top_features <- function(fit, k = 10, exclude = "^count_|_id_rate$") {
  if (fit$model != "xgboost") stop("top_features() needs an xgboost model.", call. = FALSE)
  imp <- xgboost::xgb.importance(model = fit$booster)
  imp <- imp[order(-imp$Gain), ]
  feats <- imp$Feature[!grepl(exclude, imp$Feature)]
  utils::head(feats, k)
}
