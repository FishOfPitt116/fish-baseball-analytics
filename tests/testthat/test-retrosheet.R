test_that("game logs parse with the documented columns and types", {
  g <- read_retro_gamelogs(fixture("gamelogs_2023_sample.zip"), 2023)
  expect_equal(nrow(g), 5)
  expect_equal(ncol(g), 162)
  expect_equal(names(g)[1:4], c("season", "date", "game_num", "day_of_week"))
  expect_s3_class(g$date, "Date")
  expect_type(g$h_score, "integer")
  expect_type(g$attendance, "integer")
  expect_type(g$h_bat1_pos, "integer")
  expect_type(g$h_team, "character")
  expect_equal(g$date[1], as.Date("2023-03-30"))
  expect_equal(g$h_team[1], "CHN")
  expect_equal(g$h_score[1], 4L)
})

test_that("play-by-play parses with IDs as text and counts as integers", {
  p <- read_retro_plays(fixture("plays_2023_sample.zip"), 2023)
  expect_equal(nrow(p), 25)
  expect_equal(names(p)[1:2], c("season", "gid"))
  expect_s3_class(p$date, "Date")
  for (col in c("gid", "event", "batter", "pitcher", "l1", "f2", "pitches")) {
    expect_type(p[[col]], "character")
  }
  for (col in c("inning", "outs_pre", "hr", "balls", "strikes", "runs")) {
    expect_type(p[[col]], "integer")
  }
  expect_true(all(p$season == 2023L))
})

test_that("retro_plays downloads a season once, then reads it from the cache", {
  dir <- local_temp_cache()
  downloads <- local_fake_downloads()

  expect_message(first <- retro_plays(2023), "Downloading Retrosheet play-by-play for 2023")
  expect_equal(nrow(first), 25)
  expect_equal(downloads$urls, "https://www.retrosheet.org/downloads/plays/2023plays.zip")
  expect_true(file.exists(file.path(dir, "retrosheet", "plays", "season=2023.parquet")))

  expect_no_message(second <- retro_plays(2023))
  expect_length(downloads$urls, 1)
  expect_equal(second, first)
})

test_that("refresh = TRUE downloads again", {
  local_temp_cache()
  downloads <- local_fake_downloads()
  suppressMessages(retro_plays(2023))
  suppressMessages(retro_plays(2023, refresh = TRUE))
  expect_length(downloads$urls, 2)
})

test_that("only missing seasons are downloaded", {
  local_temp_cache()
  downloads <- local_fake_downloads()
  suppressMessages(retro_gamelogs(2023))
  suppressMessages(retro_gamelogs(2022:2023))
  expect_equal(downloads$urls, c(
    "https://www.retrosheet.org/gamelogs/gl2023.zip",
    "https://www.retrosheet.org/gamelogs/gl2022.zip"
  ))
})

test_that("cols keeps only the requested columns", {
  local_temp_cache()
  local_fake_downloads()
  out <- suppressMessages(retro_gamelogs(2023, cols = c("date", "h_team", "h_score")))
  expect_named(out, c("date", "h_team", "h_score"))
  expect_error(suppressMessages(retro_plays(2023, cols = "nope")), "Unknown column")
})

test_that("a failed download leaves nothing in the cache", {
  dir <- local_temp_cache()
  local_mocked_bindings(fb_download = function(...) stop("network down"))
  expect_error(suppressMessages(retro_plays(2023)), "network down")
  expect_length(list.files(dir, recursive = TRUE), 0)
})
