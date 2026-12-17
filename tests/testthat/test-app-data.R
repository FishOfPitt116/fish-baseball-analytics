# The demo app: the data it loads, and the math it repeats in JavaScript. The
# code that builds the data lives with the app, not in the package.

build <- rprojroot::find_package_root_file("projects", "3-0-count-decisions", "app", "build_data.R")
if (file.exists(build)) source(build, local = TRUE)

states <- tibble::tibble(
  state = c("___ 0", "___ 1"),
  value_if_strike = c(-0.07, -0.04), value_if_ball = c(0.16, 0.11),
  gain = c(-0.02, 0.01), cost = c(-0.27, -0.18)
)

decisions <- local({
  x <- expand.grid(
    scenario = c("as_3_0", "as_2_0", "as_3_1"), state = states$state, batter = c(2L, 1L),
    stringsAsFactors = FALSE
  )
  x$batter_name <- ifelse(x$batter == 1L, "Zed Alpha", "Amy Beta")
  x$has_history <- x$batter == 1L
  x$p <- ifelse(x$batter == 1L, 0.6, 0.5) + (x$state == "___ 1") * 0.01
  x$q <- match(x$scenario, c("as_3_0", "as_2_0", "as_3_1")) / 10
  x$low <- -x$q
  x$high <- x$q
  x[sample.int(nrow(x)), ]
})

test_that("build_app_data lays batters out by state and scenario, sorted by name", {
  skip_if_not(file.exists(build), "the app folder is not available")
  x <- build_app_data(decisions, states)
  expect_equal(x$scenarios, c("as_3_0", "as_2_0", "as_3_1"))
  expect_equal(x$states$state, states$state)
  expect_equal(vapply(x$batters, `[[`, "", "name"), c("Amy Beta", "Zed Alpha"))
  amy <- x$batters[[1]]
  expect_equal(amy$id, 2L)
  expect_false(amy$has_history)
  expect_equal(amy$p, c(0.5, 0.51), ignore_attr = TRUE)
  expect_equal(amy$q, c(0.1, 0.2, 0.3), ignore_attr = TRUE)
  expect_equal(amy$low[[2]], c(-0.2, -0.2), ignore_attr = TRUE)
  expect_equal(amy$high[[3]], c(0.3, 0.3), ignore_attr = TRUE)
})

test_that("site_batters keeps batters with history and regulars without it, not pitchers", {
  skip_if_not(file.exists(build), "the app folder is not available")
  d <- data.frame(
    batter = c(1L, 1L, 2L, 3L, 4L, 5L),
    has_history = c(TRUE, TRUE, FALSE, FALSE, FALSE, FALSE)
  )
  # 1 has history; 2 is a rookie regular; 3 a rookie who barely played;
  # 4 a pitcher who batted a lot; 5 never batted this season.
  pitches <- data.frame(
    batter = c(rep(1L, 10), rep(2L, 500), rep(3L, 50), rep(4L, 450), rep(9L, 900)),
    pitcher = c(rep(9L, 960), rep(4L, 950))
  )
  expect_equal(site_batters(d, pitches), c(1L, 2L))
  expect_equal(site_batters(d, pitches, min_seen = 40), c(1L, 2L, 3L))
})

test_that("build_app_data stops when a batter is missing a state", {
  skip_if_not(file.exists(build), "the app folder is not available")
  short <- decisions[!(decisions$batter == 1L & decisions$state == "___ 1"), ]
  expect_error(build_app_data(short, states), "every state and scenario")
})

test_that("compare_decisions matches the cases the app's JavaScript is checked against", {
  path <- rprojroot::find_package_root_file("projects", "3-0-count-decisions", "app", "formula_cases.json")
  skip_if_not(file.exists(path), "the app folder is not available")
  cases <- jsonlite::fromJSON(path)
  x <- compare_decisions(
    cases$p, cases$value_if_strike, cases$value_if_ball,
    cases$swing_value, cases$chase_rate, cases$chase_value
  )
  expect_equal(x$take, cases$take)
  expect_equal(x$green_light, cases$green_light)
  expect_equal(x$difference, cases$difference)
  expect_equal(
    break_even_chase(cases$p, cases$swing_value - cases$value_if_strike, cases$chase_value - cases$value_if_ball),
    cases$break_even_chase
  )
})

test_that("latest_team is the team each player last played for", {
  skip_if_not(file.exists(build), "the app folder is not available")
  pitches <- tibble::tibble(
    batter = c(1L, 1L, 2L),
    game_date = as.Date(c("2025-08-01", "2025-04-01", "2025-05-01")),
    game_pk = c(30L, 10L, 20L),
    home_team = c("NYY", "BOS", "SEA"), away_team = c("SD", "TB", "KC"),
    inning_topbot = c("Top", "Bot", "Bot")
  )
  expect_equal(latest_team(pitches, "batter"), c("1" = "SD", "2" = "SEA"))
  pitches$pitcher <- c(7L, 7L, 8L)
  expect_equal(latest_team(pitches, "pitcher"), c("7" = "NYY", "8" = "KC"))
})

test_that("build_app_data gives each batter a team, or none when unknown", {
  skip_if_not(file.exists(build), "the app folder is not available")
  x <- build_app_data(decisions, states, teams = c("1" = "SD"))
  expect_equal(x$batters[[2]]$team, "SD")
  expect_equal(x$batters[[1]]$team, "")
})

test_that("zone_parts splits a matchup's chance into pieces that add back up", {
  skip_if_not(file.exists(build), "the app folder is not available")
  # A made-up additive model.
  chance <- function(m) {
    batter <- c("1" = 0.3, "2" = -0.2)[as.character(m$batter)]
    pitcher <- c("7" = 0.25, "8" = -0.4)[as.character(m$pitcher)]
    stats::plogis(unname(batter + pitcher) + 0.1 * (m$stand == "R") - 0.05 * (m$p_throws == "R") +
                    0.2 * m$outs_pre - 0.15 * (substr(m$bases_pre, 2, 2) == "2") + 0.02 * m$inning)
  }
  pitchers <- tibble::tibble(pitcher = c("7", "8"), p_throws = c("R", "L"))
  stands <- function(batter, p_throws) ifelse(batter == "2" & p_throws == "R", "L", "R")
  states <- c("___ 0", "_2_ 1")
  x <- zone_parts(chance, batters = c("2", "1"), pitchers, states, stands, situation = list(inning = 4.5))

  every <- expand.grid(batter = c("2", "1"), k = 1:2, s = 1:2, stringsAsFactors = FALSE)
  every$pitcher <- pitchers$pitcher[every$k]
  every$p_throws <- pitchers$p_throws[every$k]
  every$stand <- stands(every$batter, every$p_throws)
  every$bases_pre <- substr(states[every$s], 1, 3)
  every$outs_pre <- as.integer(substr(states[every$s], 5, 5))
  every$inning <- 4.5
  hand <- ifelse(every$p_throws == "L", 1, 2)
  rebuilt <- x$batter[cbind(match(every$batter, c("2", "1")), hand)] + x$state[every$s] + x$pitcher[every$k]
  expect_equal(unname(stats::plogis(rebuilt)), chance(every))
})

test_that("build_app_data adds pitchers and the pieces of the strike chance", {
  skip_if_not(file.exists(build), "the app folder is not available")
  zone <- list(
    batter = matrix(c(0.1, 0.2, 0.3, 0.4), 2, dimnames = list(c("1", "2"), c("L", "R"))),
    state = c(0, -0.25), pitcher = c(0.5, -0.5)
  )
  pitchers <- tibble::tibble(
    pitcher = c("8", "7"), name = c("Lefty", "Ace"), p_throws = c("L", "R"), team = c("SD", NA)
  )
  x <- build_app_data(decisions, states, zone = zone, pitchers = pitchers)
  expect_equal(as.numeric(x$zone_state), c(0, -0.25))
  expect_equal(as.numeric(x$batters[[1]]$zone), c(0.2, 0.4)) # Amy Beta is batter 2: against a lefty, a righty
  expect_equal(vapply(x$pitchers, `[[`, "", "name"), c("Ace", "Lefty"))
  expect_equal(x$pitchers[[1]], list(id = 7L, name = "Ace", team = "", hand = 1L, zone = -0.5))
})
