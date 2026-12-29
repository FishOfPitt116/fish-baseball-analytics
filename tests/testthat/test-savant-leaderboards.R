# Made-up players in the layout of Savant's leaderboard page. Never real rows.
fake_oaa_record <- function(id, name, team = "Otters", n_teams = 1, pos = "SS", oaa = 3) {
  list(
    display_team_name = team, team_id = "999", entity_id = as.character(id), entity_name = name,
    primary_pos = "6", year = "2024", n = "120", n_teams = as.character(n_teams),
    fielding_runs_prevented = "2", n_infront = "50", n_lateral = "40", n_behind = "30",
    n_lateral_toward3bline = "15", n_lateral_toward1bline = "25", n_lhh = "45", n_rhh = "75",
    actual_success_rate = "0.812", adj_estimated_success_rate = "0.790", diff_success_rate = "0.022",
    outs_above_average = oaa, outs_above_average_infront = 1L, outs_above_average_lateral = 2L,
    outs_above_average_behind = 0L, outs_above_average_lateral_toward3bline = 1L,
    outs_above_average_lateral_toward1bline = 1L, outs_above_average_lhh = -1L,
    outs_above_average_rhh = 4L, outs_above_average_role3 = NULL, primary_pos_formatted = pos,
    href = "<a href=\"/visuals/x?a=1&b=2\" target=\"_blank\">x</a>"
  )
}

fake_oaa_page <- function(records) {
  json <- jsonlite::toJSON(records, auto_unbox = TRUE, null = "null")
  paste0(
    "<html><head></head><body><div class=\"article-template\"><script>\n",
    "    var data = ", json, ";\n",
    "    var other = [1, 2];\n</script></body></html>\n"
  )
}

fake_oaa_records <- list(
  fake_oaa_record(900001, "Fakerson, Pat"),
  fake_oaa_record(900002, "Núñez Jr., José", team = "---", n_teams = 2, pos = "2B", oaa = -5L),
  fake_oaa_record(900003, "Madeup", pos = "CF", oaa = 0L)
)

# Replace downloads with a fake page, optionally a different one per position.
local_fake_savant <- function(page = function(url) fake_oaa_page(fake_oaa_records), env = parent.frame()) {
  calls <- new.env()
  calls$urls <- character()
  testthat::local_mocked_bindings(
    fb_download = function(url, dest, what = url, tries = 3) {
      calls$urls <- c(calls$urls, url)
      writeLines(enc2utf8(page(url)), dest, useBytes = TRUE)
      invisible(dest)
    },
    .env = env
  )
  withr::local_options(fishball.savant_pause = 0, .local_envir = env)
  calls
}

test_that("oaa_leaderboard fetches every position once, tidies the columns and caches", {
  local_temp_cache()
  calls <- local_fake_savant()
  out <- suppressMessages(oaa_leaderboard(2024))

  expect_length(calls$urls, 8)
  expect_true(all(grepl("year=2024", calls$urls)))
  expect_true(all(grepl("min=0", calls$urls)))
  expect_setequal(sub(".*pos=([0-9]*).*", "\\1", calls$urls), c("", as.character(3:9)))

  expect_equal(unique(out$position), "all")
  expect_equal(nrow(out), 3)
  pat <- out[out$player_id == 900001L, ]
  expect_equal(pat$name, "Pat Fakerson")
  expect_equal(pat$team, "Otters")
  expect_identical(pat$oaa, 3L)
  expect_identical(pat$opportunities, 120L)
  expect_identical(pat$n_toward_1b, 25L)
  expect_identical(pat$oaa_vs_rhh, 4L)
  expect_equal(pat$success_rate, 0.812)
  expect_equal(pat$success_rate_diff, 0.022)
  expect_s3_class(pat$downloaded, "Date")
  expect_identical(pat$season, 2024L)

  # A comma inside the last name, an accent, and a player with two teams.
  jose <- out[out$player_id == 900002L, ]
  expect_equal(jose$name_last, "Núñez Jr.")
  expect_equal(jose$name_first, "José")
  expect_equal(jose$name, "José Núñez Jr.")
  expect_true(is.na(jose$team))
  expect_identical(jose$n_teams, 2L)
  expect_identical(jose$oaa, -5L)

  # A name with no first name.
  expect_equal(out$name[out$player_id == 900003L], "Madeup")

  # Read again from the cache with no download.
  again <- oaa_leaderboard(2024, position = c("SS", "CF"), cols = c("player_id", "position", "oaa"))
  expect_length(calls$urls, 8)
  expect_equal(names(again), c("player_id", "position", "oaa"))
  expect_setequal(again$position, c("SS", "CF"))
  expect_equal(nrow(again), 6)
})

test_that("each position's rows come from that position's page", {
  local_temp_cache()
  local_fake_savant(function(url) {
    if (grepl("pos=6&", url)) {
      fake_oaa_page(list(fake_oaa_record(900010, "Short, Stop", oaa = 7L)))
    } else {
      fake_oaa_page(fake_oaa_records)
    }
  })
  ss <- suppressMessages(oaa_leaderboard(2024, position = "SS"))
  expect_equal(ss$player_id, 900010L)
  expect_identical(ss$oaa, 7L)
  expect_equal(nrow(oaa_leaderboard(2024, position = "1B")), 3)
})

test_that("refresh = TRUE downloads again", {
  local_temp_cache()
  calls <- local_fake_savant()
  suppressMessages(oaa_leaderboard(2024))
  suppressMessages(oaa_leaderboard(2024, refresh = TRUE))
  expect_length(calls$urls, 16)
})

test_that("bad arguments give clear errors", {
  local_temp_cache()
  calls <- local_fake_savant()
  expect_error(oaa_leaderboard(2015), "2016")
  expect_error(oaa_leaderboard(2024, position = "C"), "Not available: C")
  expect_length(calls$urls, 0)
  suppressMessages(oaa_leaderboard(2024))
  expect_error(oaa_leaderboard(2024, cols = c("oaa", "range")), "Unknown column.*range")
})

test_that("a page without data, a missing field or an empty position fails clearly", {
  local_temp_cache()
  local_fake_savant(function(url) "<html><body>Something went wrong</body></html>")
  expect_error(suppressMessages(oaa_leaderboard(2024)), "no leaderboard data")

  local_fake_savant(function(url) {
    rec <- fake_oaa_record(900001, "Fakerson, Pat")
    rec$n <- NULL
    fake_oaa_page(list(rec))
  })
  expect_error(suppressMessages(oaa_leaderboard(2024)), "missing field\\(s\\) n\\b")

  local_fake_savant(function(url) {
    if (grepl("pos=9&", url)) "<script>\n    var data = [];\n</script>" else fake_oaa_page(fake_oaa_records)
  })
  expect_error(suppressMessages(oaa_leaderboard(2024)), "\\(RF\\) came back with no players")
  # Nothing half-finished is cached.
  expect_false(cache_exists("savant", "oaa", 2024))
})
