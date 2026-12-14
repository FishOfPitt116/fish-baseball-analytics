# The final zone model: how it does on seasons it hasn't seen, the fit on every
# season, and the chance for any 3-0 matchup.

final_zone_groups <- c("situation", "hand", "pitcher", "batter")

# The situation a matchup gets unless it says otherwise.
neutral_situation <- list(
  bases_pre = "___", outs_pre = 0L, score_margin = 0L, inning = 1L,
  n_thruorder_pitcher = 1L, pitcher_home = TRUE
)

fit_final_form <- function(train) {
  fit_zone_model(train, "glmnet", final_zone_groups, season_folds = TRUE)
}

#' Test the zone model on one season after another
#'
#' For each test season, fits the final form of the model (a penalized
#' regression on 3-0 pitches, penalty chosen by leaving a season out) on the
#' seasons before it, and scores that season.
#'
#' @param data 3-0 pitches from [zone_model_data()].
#' @param test_seasons Seasons to score.
#' @param n_boot,seed For the intervals, which resample batters.
#' @return A list: `scores` (one row per season and one for `"all"`, with the
#'   log loss gain over the earlier seasons' zone rate) and `predictions` (each
#'   scored pitch with `season`, `batter`, `p`, `in_strike_zone` and
#'   `pitcher_history`, plus `game_pk`, `at_bat_number` and `pitch_number` when
#'   `data` has them).
#' @export
rolling_zone_test <- function(data, test_seasons, n_boot = 1000, seed = NULL) {
  data <- data[!is.na(data$in_strike_zone), ]
  keys <- intersect(c("game_pk", "at_bat_number", "pitch_number"), names(data))
  results <- lapply(test_seasons, function(s) {
    train <- data[data$season < s, ]
    test <- data[data$season == s, ]
    p <- predict_zone(fit_final_form(train), test)
    tibble::tibble(
      test[keys], season = test$season, batter = test$batter, in_strike_zone = test$in_strike_zone, p = p,
      pitcher_history = test$p_has_history,
      rate = mean(train$in_strike_zone), train_pitches = nrow(train)
    )
  })
  score <- function(rows, label, train_pitches) {
    diff <- cluster_bootstrap_diff(
      pitch_log_loss(rows$in_strike_zone, rows$rate), pitch_log_loss(rows$in_strike_zone, rows$p),
      rows$batter, n_boot = n_boot, seed = seed
    )
    tibble::tibble(
      season = label, train_pitches = train_pitches, pitches = nrow(rows),
      zone_rate = mean(rows$in_strike_zone), auc = auc(rows$in_strike_zone, rows$p),
      gain = diff$estimate, low = diff$low, high = diff$high
    )
  }
  scores <- dplyr::bind_rows(lapply(results, function(r) score(r, as.character(r$season[1]), r$train_pitches[1])))
  all <- dplyr::bind_rows(results)
  list(
    scores = dplyr::bind_rows(scores, score(all, "all", NA_integer_)),
    predictions = all[c(keys, "season", "batter", "in_strike_zone", "p", "pitcher_history")]
  )
}

# The most common value of `value` for each `key`.
most_common <- function(key, value) {
  counts <- table(key, value)
  stats::setNames(colnames(counts)[max.col(counts, ties.method = "first")], rownames(counts))
}

#' Fit the final zone model on every season
#'
#' Fits the final form of the model on all the pitches, then refits it on
#' resampled pitchers to measure how uncertain its chances are.
#'
#' @param data 3-0 pitches from [zone_model_data()].
#' @param pitcher_chars,batter_chars Output of [prior_characteristics()], kept
#'   with the model so matchups can be looked up.
#' @param n_boot Refits on resampled pitchers.
#' @param seed Optional seed.
#' @return A model for [zone_chance()].
#' @export
zone_final_model <- function(data, pitcher_chars, batter_chars, n_boot = 200, seed = NULL) {
  if (!is.null(seed)) {
    old <- if (exists(".Random.seed", envir = globalenv())) get(".Random.seed", envir = globalenv()) else NULL
    on.exit(if (is.null(old)) rm(".Random.seed", envir = globalenv()) else assign(".Random.seed", old, envir = globalenv()))
    set.seed(seed)
  }
  data <- pitch_order(data[!is.na(data$in_strike_zone), ])
  fit <- fit_final_form(data)
  x <- zone_x(fit, data)
  y <- as.numeric(data$in_strike_zone)
  groups <- split(seq_along(y), data$pitcher)
  # Follow the penalty path down to the chosen value, which glmnet fits reliably.
  path <- fit$glmnet$lambda[fit$glmnet$lambda >= fit$lambda]
  boot <- vapply(seq_len(n_boot), function(i) {
    rows <- unlist(groups[sample.int(length(groups), replace = TRUE)], use.names = FALSE)
    refit <- glmnet::glmnet(x[rows, ], y[rows], family = "binomial", alpha = 0.5, lambda = path, standardize = FALSE)
    as.numeric(as.matrix(stats::coef(refit, s = fit$lambda)))
  }, numeric(ncol(x) + 1))
  hands <- data[c("pitcher", "batter", "stand", "p_throws")]
  list(
    fit = fit, boot = boot, pitcher_chars = pitcher_chars, batter_chars = batter_chars,
    throws = most_common(hands$pitcher, hands$p_throws),
    # A switch hitter's side depends on the pitcher's hand.
    stands = most_common(paste(hands$batter, hands$p_throws), hands$stand)
  )
}

# Each matchup's characteristics for its season; a player without any gets the
# league average, which is what a player with no history carries.
characteristics_of <- function(chars, role, who, players, seasons) {
  at <- match(paste(players, seasons), paste(chars[[role]], chars$season))
  average <- which(!chars$has_history)
  fallback <- average[match(seasons[is.na(at)], chars$season[average])]
  if (anyNA(fallback)) {
    stop("No league-average ", role, " for season(s) ", paste(unique(seasons[is.na(at)][is.na(fallback)]), collapse = ", "), ".", call. = FALSE)
  }
  at[is.na(at)] <- fallback
  keep <- c(characteristic_names(role), "has_history")
  out <- chars[at, keep]
  names(out) <- paste0(who, "_", keep)
  out
}

#' The chance a 3-0 pitch is in the zone, for any matchup
#'
#' @param model A model from [zone_final_model()].
#' @param matchups Data frame with `pitcher` and `batter` (MLB IDs) and
#'   `season` (whose characteristics to use, built from the seasons before it).
#'   Optional situation columns: `bases_pre` (such as `"_2_"`), `outs_pre`,
#'   `score_margin` (the pitcher's team's lead), `inning`,
#'   `n_thruorder_pitcher` and `pitcher_home`; by default bases empty, nobody
#'   out, tied in the first, first time through, pitcher at home. Optional
#'   `stand` and `p_throws` override the players' usual sides (right-handed if
#'   unknown).
#' @param level Coverage of the interval, or `NULL` to skip it (much faster for
#'   large tables).
#' @return `matchups` with `p`, `low`, `high` (uncertainty about the model's
#'   chance, not about one pitch), `pitcher_history` and `batter_history`.
#' @export
zone_chance <- function(model, matchups, level = 0.95) {
  data <- tibble::as_tibble(matchups)
  for (name in names(neutral_situation)) {
    if (!name %in% names(data)) data[[name]] <- rep(neutral_situation[[name]], nrow(data))
  }
  if (!"p_throws" %in% names(data)) {
    data$p_throws <- unname(model$throws[as.character(data$pitcher)])
    data$p_throws[is.na(data$p_throws)] <- "R"
  }
  if (!"stand" %in% names(data)) {
    data$stand <- unname(model$stands[paste(data$batter, data$p_throws)])
    data$stand[is.na(data$stand)] <- "R"
  }
  data$count_pre <- rep("3-0", nrow(data))
  data <- dplyr::bind_cols(
    data,
    characteristics_of(model$pitcher_chars, "pitcher", "p", data$pitcher, data$season),
    characteristics_of(model$batter_chars, "batter", "b", data$batter, data$season)
  )
  p <- predict_zone(model$fit, data)
  out <- tibble::as_tibble(matchups)
  out$p <- p
  if (!is.null(level)) {
    eta <- cbind(1, zone_x(model$fit, data)) %*% model$boot
    alpha <- (1 - level) / 2
    interval <- apply(stats::plogis(eta), 1, stats::quantile, probs = c(alpha, 1 - alpha), names = FALSE)
    # The resamples' middle can sit just off the full fit; keep the estimate inside.
    out$low <- pmin(interval[1, ], p)
    out$high <- pmax(interval[2, ], p)
  }
  out$pitcher_history <- data$p_has_history
  out$batter_history <- data$b_has_history
  out
}
