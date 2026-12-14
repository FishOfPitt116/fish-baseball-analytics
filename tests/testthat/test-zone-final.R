# Made-up 3-0 pitches: pitchers with a high zone rate find the zone more.
final_toy <- function(n = 4000, seed = 1) {
  set.seed(seed)
  season <- sample(2017:2022, n, TRUE)
  pitcher <- sample(paste0("p", 1:40), n, TRUE)
  batter <- sample(paste0("b", 1:40), n, TRUE)
  d <- tibble::tibble(
    season = season, pitcher = pitcher, batter = batter, count_pre = "3-0",
    game_pk = seq_len(n), at_bat_number = 1L, pitch_number = 4L,
    bases_pre = sample(c("___", "_2_", "1__"), n, TRUE), outs_pre = sample(0:2, n, TRUE),
    score_margin = sample(-3:3, n, TRUE), inning = sample(1:9, n, TRUE),
    n_thruorder_pitcher = sample(1:3, n, TRUE), pitcher_home = sample(c(TRUE, FALSE), n, TRUE),
    stand = ifelse(as.integer(sub("b", "", batter)) <= 20, "L", "R"),
    p_throws = ifelse(as.integer(sub("p", "", pitcher)) <= 10, "L", "R")
  )
  d
}
with_traits <- function(d) {
  pitchers <- expand.grid(pitcher = paste0("p", 1:40), season = 2017:2023, stringsAsFactors = FALSE)
  batters <- expand.grid(batter = paste0("b", 1:40), season = 2017:2023, stringsAsFactors = FALSE)
  set.seed(9)
  for (nm in characteristic_names("pitcher")) pitchers[[nm]] <- stats::runif(nrow(pitchers), 0.3, 0.7)
  for (nm in characteristic_names("batter")) batters[[nm]] <- stats::runif(nrow(batters), 0.3, 0.7)
  pitchers$n_prior <- batters$n_prior <- 500
  pitchers$has_history <- batters$has_history <- TRUE
  # p40 never pitched before: league average, no history.
  none <- pitchers$pitcher == "p40"
  pitchers[none, characteristic_names("pitcher")] <- 0.5
  pitchers$has_history[none] <- FALSE
  pitchers <- tibble::as_tibble(pitchers)
  batters <- tibble::as_tibble(batters)
  data <- zone_model_data(d, pitchers, batters)
  data$in_strike_zone <- stats::runif(nrow(data)) < stats::plogis(0.4 + 6 * (data$p_zone_rate - 0.5))
  list(data = data, pitchers = pitchers, batters = batters)
}

test_that("fit_zone_model can choose the penalty by leaving a season out", {
  t <- with_traits(final_toy())
  groups <- c("situation", "hand", "pitcher", "batter")
  a <- fit_zone_model(t$data, "glmnet", groups, season_folds = TRUE)
  b <- fit_zone_model(t$data, "glmnet", groups, season_folds = TRUE)
  # Season folds involve no random draw, so the penalty is the same every time.
  expect_identical(a$lambda, b$lambda)
})

test_that("rolling_zone_test predicts each season from the earlier ones only", {
  t <- with_traits(final_toy())
  r <- rolling_zone_test(t$data, 2021:2022, n_boot = 100, seed = 1)
  expect_equal(r$scores$season, c("2021", "2022", "all"))
  expect_equal(r$scores$train_pitches[1], sum(t$data$season < 2021))
  expect_equal(r$scores$train_pitches[2], sum(t$data$season < 2022))
  expect_gt(r$scores$low[3], 0)
  expect_equal(nrow(r$predictions), sum(t$data$season %in% 2021:2022))
  # Changing 2022's outcomes can't change what is predicted for 2022.
  changed <- t$data
  changed$in_strike_zone[changed$season == 2022] <- TRUE
  expect_equal(rolling_zone_test(changed, 2022, n_boot = 10)$predictions$p,
               r$predictions$p[r$predictions$season == 2022])
})

test_that("rolling_zone_test says which pitch each prediction is for", {
  t <- with_traits(final_toy())
  t$data$game_pk <- seq_len(nrow(t$data))
  t$data$at_bat_number <- 1L
  t$data$pitch_number <- 4L
  r <- rolling_zone_test(t$data, 2021, n_boot = 10)
  expect_equal(r$predictions$game_pk, t$data$game_pk[t$data$season == 2021])
  expect_true(all(c("at_bat_number", "pitch_number") %in% names(r$predictions)))
})

test_that("zone_chance gives a chance and an interval for any matchup", {
  t <- with_traits(final_toy())
  model <- zone_final_model(t$data, t$pitchers, t$batters, n_boot = 30, seed = 1)
  best <- t$pitchers[t$pitchers$season == 2023 & t$pitchers$pitcher != "p40", ]
  best <- best$pitcher[order(best$zone_rate)]
  matchups <- tibble::tibble(pitcher = c(best[1], best[length(best)], "p40", "nobody"), batter = "b1", season = 2023L)
  out <- zone_chance(model, matchups)
  expect_equal(out[c("pitcher", "batter")], matchups[c("pitcher", "batter")])
  expect_gt(out$p[2], out$p[1] + 0.2)
  expect_true(all(out$low <= out$p & out$p <= out$high))
  expect_equal(out$pitcher_history, c(TRUE, TRUE, FALSE, FALSE))
  expect_equal(out$p[3], out$p[4])
  # The situation defaults to bases empty, and can be set per matchup.
  set <- zone_chance(model, dplyr::mutate(matchups[1, ], bases_pre = "___"))
  expect_equal(set$p, out$p[1])
})

test_that("zone_chance can skip the intervals for large tables", {
  t <- with_traits(final_toy())
  model <- zone_final_model(t$data, t$pitchers, t$batters, n_boot = 5, seed = 1)
  matchups <- tibble::tibble(pitcher = "p1", batter = c("b1", "b2"), season = 2023L)
  quick <- zone_chance(model, matchups, level = NULL)
  expect_equal(quick$p, zone_chance(model, matchups)$p)
  expect_false(any(c("low", "high") %in% names(quick)))
})

test_that("zone_chance matches predict_zone on a real pitch", {
  t <- with_traits(final_toy())
  model <- zone_final_model(t$data, t$pitchers, t$batters, n_boot = 5, seed = 1)
  pitch <- t$data[t$data$season == 2022, ][1:5, ]
  cols <- c("pitcher", "batter", "season", "bases_pre", "outs_pre", "score_margin", "inning",
            "n_thruorder_pitcher", "pitcher_home", "stand", "p_throws")
  expect_equal(zone_chance(model, pitch[cols])$p, predict_zone(model$fit, pitch))
})
