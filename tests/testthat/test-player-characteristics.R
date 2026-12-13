# Made-up pitches. Pitcher "a" throws strikes (zone rate 0.8 in 2017, 0.6 in 2018);
# batter "x" chases (swings at half of out-of-zone pitches).
char_toy <- function(seasons = 2017:2019, per_season = 200, seed = 1) {
  set.seed(seed)
  lapply(seasons, function(s) {
    n <- per_season
    tibble::tibble(
      season = s,
      pitcher = rep(c("a", "b"), each = n / 2),
      batter = rep(c("x", "y"), times = n / 2),
      balls = sample(0:3, n, TRUE),
      strikes = sample(0:2, n, TRUE),
      in_strike_zone = c(stats::runif(n / 2) < if (s == 2017) 0.8 else 0.6, stats::runif(n / 2) < 0.4),
      description = "ball", events = NA_character_,
      pitch_type = sample(c("FF", "SL"), n, TRUE),
      release_speed = c(rep(95, n / 2), rep(85, n / 2)),
      zone = ifelse(in_strike_zone, 5L, 11L),
      sz_top = 3.5, sz_bot = 1.5,
      estimated_woba_using_speedangle = NA_real_
    ) |>
      dplyr::mutate(
        count_pre = paste(balls, strikes, sep = "-"),
        swing = dplyr::if_else(batter == "x" & !in_strike_zone, stats::runif(n) < 0.5, FALSE)
      )
  }) |> dplyr::bind_rows()
}

test_that("player_season_stats counts a pitcher's zone rate as a sum and a number of pitches", {
  x <- char_toy()
  st <- player_season_stats(x, "pitcher")
  a17 <- st[st$pitcher == "a" & st$season == 2017, ]
  expect_equal(a17$zone_rate_n, 100)
  expect_equal(a17$zone_rate_sum, sum(x$in_strike_zone[x$pitcher == "a" & x$season == 2017]))
  expect_equal(a17$velocity_sum / a17$velocity_n, 95)
})

test_that("conditional stats only count the pitches they apply to", {
  x <- char_toy()
  st <- player_season_stats(x, "pitcher")
  a17 <- st[st$pitcher == "a" & st$season == 2017, ]
  hitters <- x$pitcher == "a" & x$season == 2017 & x$balls > x$strikes
  expect_equal(a17$zone_rate_hitters_n, sum(hitters))
  expect_equal(a17$zone_rate_hitters_sum, sum(x$in_strike_zone[hitters]))
  first <- x$pitcher == "a" & x$season == 2017 & x$count_pre == "0-0"
  expect_equal(a17$first_pitch_zone_n, sum(first))
})

test_that("a batter's chase rate is the swing rate on pitches out of the zone", {
  x <- char_toy()
  st <- player_season_stats(x, "batter")
  x17 <- st[st$batter == "x" & st$season == 2017, ]
  out <- x$batter == "x" & x$season == 2017 & !x$in_strike_zone
  expect_equal(x17$chase_rate_n, sum(out))
  expect_equal(x17$chase_rate_sum, sum(x$swing[out]))
  y17 <- st[st$batter == "y" & st$season == 2017, ]
  expect_equal(y17$chase_rate_sum, 0)
})

test_that("walk and strikeout rates count plate appearances, which are the pitches that have an event", {
  x <- char_toy(seasons = 2017)
  x$events <- NA_character_
  x$events[x$pitcher == "a"][1:10] <- "walk"
  x$events[x$pitcher == "a"][11:30] <- "strikeout"
  x$events[x$pitcher == "a"][31:40] <- "single"
  st <- player_season_stats(x, "pitcher")
  a <- st[st$pitcher == "a", ]
  expect_equal(a$walk_rate_n, 40)
  expect_equal(a$walk_rate_sum, 10)
  expect_equal(a$strikeout_rate_sum, 20)
})

test_that("a stat with no pitches that qualify has a count of zero, not an error", {
  x <- char_toy(seasons = 2017)
  x$estimated_woba_using_speedangle <- NA_real_
  st <- player_season_stats(x, "batter")
  expect_true(all(st$contact_quality_n == 0))
})

test_that("prior_characteristics uses only earlier seasons", {
  x <- char_toy()
  st <- player_season_stats(x, "pitcher")
  prior <- prior_characteristics(st, "pitcher", window = 3, k = 0)
  # Pitcher a in 2018 is what a did in 2017 alone.
  a18 <- prior[prior$pitcher == "a" & prior$season == 2018, ]
  expect_equal(a18$zone_rate, mean(x$in_strike_zone[x$pitcher == "a" & x$season == 2017]))
  # 2017 is the first season in the data, so it has no history and no row.
  expect_false(2017 %in% prior$season)
})

test_that("a season's characteristics don't change when that season's own pitches change", {
  x <- char_toy()
  before <- prior_characteristics(player_season_stats(x, "pitcher"), "pitcher")
  y <- x
  y$in_strike_zone[y$season == 2019] <- !y$in_strike_zone[y$season == 2019]
  y$release_speed[y$season == 2019] <- 50
  after <- prior_characteristics(player_season_stats(y, "pitcher"), "pitcher")
  expect_equal(before[before$season %in% 2018:2019, ], after[after$season %in% 2018:2019, ])
})

test_that("the window limits how far back history goes", {
  x <- char_toy(seasons = 2016:2019)
  st <- player_season_stats(x, "pitcher")
  w1 <- prior_characteristics(st, "pitcher", window = 1, k = 0)
  w3 <- prior_characteristics(st, "pitcher", window = 3, k = 0)
  a19_w1 <- w1[w1$pitcher == "a" & w1$season == 2019, ]
  a19_w3 <- w3[w3$pitcher == "a" & w3$season == 2019, ]
  expect_equal(a19_w1$n_prior, 100)
  expect_equal(a19_w3$n_prior, 300)
  expect_equal(a19_w1$zone_rate, mean(x$in_strike_zone[x$pitcher == "a" & x$season == 2018]))
})

test_that("shrinkage pulls a small sample toward the league average", {
  x <- char_toy(seasons = 2017:2018)
  # Pitcher "new" has just 4 pitches in 2017, all in the zone.
  extra <- x[1:4, ]
  extra$pitcher <- "new"
  extra$season <- 2017L
  extra$in_strike_zone <- TRUE
  x <- dplyr::bind_rows(x, extra)
  # And pitches again in 2018, so there's a row to give history to.
  extra18 <- extra
  extra18$season <- 2018L
  x <- dplyr::bind_rows(x, extra18)
  st <- player_season_stats(x, "pitcher")
  raw <- prior_characteristics(st, "pitcher", k = 0)
  shrunk <- prior_characteristics(st, "pitcher", k = 100)
  new_raw <- raw$zone_rate[raw$pitcher == "new" & raw$season == 2018]
  new_shrunk <- shrunk$zone_rate[shrunk$pitcher == "new" & shrunk$season == 2018]
  league <- sum(st$zone_rate_sum[st$season == 2017]) / sum(st$zone_rate_n[st$season == 2017])
  expect_equal(new_raw, 1)
  expect_gt(new_shrunk, league)
  expect_lt(new_shrunk, 0.8)
  expect_equal(new_shrunk, (4 + 100 * league) / (4 + 100))
})

test_that("a player with no history gets the league average and a flag", {
  x <- char_toy(seasons = 2017:2018)
  extra <- x[1:2, ]
  extra$pitcher <- "rookie"
  extra$season <- 2018L
  x <- dplyr::bind_rows(x, extra)
  prior <- prior_characteristics(player_season_stats(x, "pitcher"), "pitcher", k = 100)
  r <- prior[prior$pitcher == "rookie", ]
  a <- prior[prior$pitcher == "a" & prior$season == 2018, ]
  expect_false(r$has_history)
  expect_true(a$has_history)
  expect_equal(r$n_prior, 0)
  st <- player_season_stats(x, "pitcher")
  league <- sum(st$zone_rate_sum[st$season == 2017]) / sum(st$zone_rate_n[st$season == 2017])
  expect_equal(r$zone_rate, league)
})

test_that("the league average for a season comes from earlier seasons only", {
  x <- char_toy(seasons = 2017:2019)
  extra <- x[1:2, ]
  extra$pitcher <- "rookie"
  extra$season <- 2019L
  x_changed <- x
  x_changed$in_strike_zone[x_changed$season == 2019] <- TRUE
  p1 <- prior_characteristics(player_season_stats(dplyr::bind_rows(x, extra), "pitcher"), "pitcher")
  extra$in_strike_zone <- TRUE
  p2 <- prior_characteristics(player_season_stats(dplyr::bind_rows(x_changed, extra), "pitcher"), "pitcher")
  expect_equal(p1$zone_rate[p1$pitcher == "rookie"], p2$zone_rate[p2$pitcher == "rookie"])
})

test_that("a player who disappears for a year still has history from earlier years", {
  x <- char_toy(seasons = 2016:2019)
  x <- x[!(x$pitcher == "a" & x$season == 2018), ]
  prior <- prior_characteristics(player_season_stats(x, "pitcher"), "pitcher", window = 3, k = 0)
  a19 <- prior[prior$pitcher == "a" & prior$season == 2019, ]
  expect_equal(a19$n_prior, 200)  # 2016 and 2017, nothing in 2018
})

test_that("characteristic_names lists what is measured for each role", {
  expect_true(all(c("zone_rate", "walk_rate", "velocity") %in% characteristic_names("pitcher")))
  expect_true(all(c("chase_rate", "zone_contact_rate", "zone_height") %in% characteristic_names("batter")))
  expect_error(characteristic_names("umpire"))
  # Every name has a column in the output of prior_characteristics().
  x <- char_toy()
  prior <- prior_characteristics(player_season_stats(x, "pitcher"), "pitcher")
  expect_true(all(characteristic_names("pitcher") %in% names(prior)))
})

test_that("swing traits are measured on swings and balls in play", {
  x <- tibble::tibble(
    season = 2017, batter = "x", pitcher = "a",
    description = c("swinging_strike", "foul", "hit_into_play", "hit_into_play", "ball"),
    events = c(NA, NA, "home_run", "field_out", NA),
    swing = c(TRUE, TRUE, TRUE, TRUE, FALSE),
    launch_speed = c(NA, 99, 105, 80, NA),
    estimated_woba_using_speedangle = c(NA, NA, 1.8, 0.2, 0.7)
  )
  for (role in c("batter", "pitcher")) {
    traits <- swing_characteristics(role)
    st <- player_season_stats(x, role, traits = traits)
    expect_equal(st$home_run_rate_sum / st$home_run_rate_n, 0.5)
    expect_equal(st$hard_hit_rate_sum / st$hard_hit_rate_n, 0.5)  # the foul doesn't count
    expect_equal(st$contact_quality_sum / st$contact_quality_n, 1)
  }
  batter <- player_season_stats(x, "batter", traits = swing_characteristics("batter"))
  expect_equal(batter$contact_rate_sum / batter$contact_rate_n, 3 / 4)
  pitcher <- player_season_stats(x, "pitcher", traits = swing_characteristics("pitcher"))
  expect_equal(pitcher$whiff_rate_sum / pitcher$whiff_rate_n, 1 / 4)
})

test_that("swing traits also come only from earlier seasons", {
  x <- tibble::tibble(
    season = rep(2017:2018, each = 4), batter = "x", pitcher = "a",
    description = "hit_into_play", events = c(rep("home_run", 4), rep("single", 4)),
    swing = TRUE, launch_speed = 100, estimated_woba_using_speedangle = 1
  )
  traits <- swing_characteristics("batter")
  st <- player_season_stats(x, "batter", traits = traits)
  prior <- prior_characteristics(st, "batter", k = 0, traits = traits)
  expect_equal(prior$season, 2018)
  expect_equal(prior$home_run_rate, 1)
})
