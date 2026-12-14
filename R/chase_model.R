# The chance a batter swings at a pitch outside the zone, on the premise that a
# 3-0 green light looks like batting at 2-0 or 3-1.
#
# An elastic net logistic regression on the batter's and pitcher's traits, the
# situation and the count. Other counts can join with less weight. Each count
# has its own level (not penalized), so predictions are read off at 2-0 or 3-1.

chase_count_groups <- list(
  earlier = c("0-0", "1-0", "2-1"), full = "3-2", other = c("0-1", "0-2", "1-1", "1-2", "2-2")
)
chase_trait_columns <- c(
  "b_chase_rate", "b_zone_swing_rate", "b_swing_rate_hitters", "b_zone_contact_rate", "b_contact_quality",
  "b_walk_rate", "b_strikeout_rate", "p_zone_rate", "p_walk_rate", "p_strikeout_rate", "p_velocity",
  "p_fastball_share", "p_heart_share"
)

# 2-0 and 3-1 count 1; 3-0 is never used.
chase_weights <- function(count_pre, weights) {
  out <- ifelse(count_pre %in% c("2-0", "3-1"), 1, 0)
  for (group in names(chase_count_groups)) out[count_pre %in% chase_count_groups[[group]]] <- weights[[group]]
  out
}

# Adds `ratio` (step 20's chase ratio, 1 if unknown) and the traits, prefixed
# `b_` and `p_`. A player without a trait gets the season's average.
chase_model_data <- function(balls, ratios, batter_chars, pitcher_chars) {
  at <- match(paste(balls$batter, balls$season), paste(ratios$batter, ratios$season))
  balls$ratio <- ratios$ratio[at]
  balls$ratio[is.na(balls$ratio)] <- 1
  for (column in chase_trait_columns) {
    role <- if (startsWith(column, "b_")) "batter" else "pitcher"
    chars <- if (role == "batter") batter_chars else pitcher_chars
    name <- substring(column, 3)
    value <- chars[[name]][match(paste(balls[[role]], balls$season), paste(chars[[role]], chars$season))]
    average <- tapply(chars[[name]], chars$season, mean, na.rm = TRUE)
    value[is.na(value)] <- average[as.character(balls$season[is.na(value)])]
    balls[[column]] <- as.numeric(value)
  }
  balls
}

# 2-0 is the reference count: it has no input of its own.
chase_inputs <- function(data) {
  situation <- cbind(
    same_hand = data$stand == data$p_throws, outs = data$outs_pre,
    on1 = substr(data$bases_pre, 1, 1) == "1", on2 = substr(data$bases_pre, 2, 2) == "2",
    on3 = substr(data$bases_pre, 3, 3) == "3", inning = data$inning, score_margin = data$score_margin,
    times_through = data$n_thruorder_pitcher, pitcher_home = data$pitcher_home
  )
  counts <- c("3-1", unlist(chase_count_groups, use.names = FALSE))
  count <- matrix(0, nrow(data), length(counts), dimnames = list(NULL, paste0("count_", counts)))
  for (i in seq_along(counts)) count[, i] <- data$count_pre == counts[i]
  x <- cbind(log_ratio = log(pmax(data$ratio, 0.05)), as.matrix(data[chase_trait_columns]), situation, count)
  storage.mode(x) <- "double"
  x
}

fit_chase_model <- function(train, weights, lambda, x = chase_inputs(train)) {
  w <- chase_weights(train$count_pre, weights)
  keep <- w > 0
  x <- x[keep, , drop = FALSE]
  cols <- colnames(x)[apply(x, 2, function(v) any(v != v[1]))]
  old <- glmnet::glmnet.control()
  on.exit(do.call(glmnet::glmnet.control, old))
  glmnet::glmnet.control(fdev = 0, devmax = 1)
  fit <- glmnet::glmnet(
    x[, cols], as.numeric(train$swing[keep]), weights = w[keep], family = "binomial", alpha = 0.5,
    lambda = sort(lambda, decreasing = TRUE), penalty.factor = as.numeric(!startsWith(cols, "count_"))
  )
  list(fit = fit, cols = cols, lambda = sort(lambda, decreasing = TRUE))
}

# One column per penalty. `count` is the count to read off; by default each
# row's own.
predict_chase_model <- function(model, newdata, count = NULL) {
  if (!is.null(count)) newdata$count_pre <- rep(count, nrow(newdata))
  p <- stats::predict(model$fit, chase_inputs(newdata)[, model$cols, drop = FALSE], type = "response")
  p[, pmin(seq_along(model$lambda), ncol(p)), drop = FALSE]
}

chase_log_loss <- function(swing, p) {
  p <- pmin(pmax(p, 1e-12), 1 - 1e-12)
  -(swing * log(p) + (1 - swing) * log(1 - p))
}

# Weights and penalty chosen on the last training season's 2-0 and 3-1 balls,
# fitting on the seasons before it.
search_chase_weights <- function(train, grid, cores = 1, lambdas) {
  last <- max(train$season)
  fit_on <- train[train$season < last, ]
  held <- train[train$season == last & train$count_pre %in% c("2-0", "3-1"), ]
  x <- chase_inputs(fit_on)
  runs <- parallel::mclapply(seq_len(nrow(grid)), function(i) {
    model <- fit_chase_model(fit_on, unlist(grid[i, ]), lambdas, x = x)
    loss <- chase_log_loss(held$swing, predict_chase_model(model, held))
    best <- which.min(colMeans(loss))
    list(loss = loss[, best], lambda = model$lambda[best])
  }, mc.cores = cores)
  failed <- vapply(runs, inherits, logical(1), "try-error")
  if (any(failed)) stop(runs[failed][[1]], call. = FALSE)
  losses <- do.call(cbind, lapply(runs, `[[`, "loss"))
  i <- choose_swing_weights(losses, grid)
  tibble::tibble(grid[i, , drop = FALSE], lambda = runs[[i]]$lambda, loss = mean(losses[, i]))
}
