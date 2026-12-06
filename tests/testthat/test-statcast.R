# Made-up pitches in Statcast's layout (a few of its columns). No real Statcast
# rows are kept in this repo.
fake_statcast <- function(n = 6, date = "2023-06-14", game_type = "R") {
  tibble::tibble(
    pitch_type = "FF",
    game_date = as.Date(date),
    release_speed = seq(90, by = 0.5, length.out = n),
    batter = 1L, pitcher = 2L, game_pk = 700000L,
    description = "ball", game_type = game_type,
    balls = 0L, strikes = 0L, at_bat_number = 1L, pitch_number = seq_len(n),
    bat_speed = NA_real_
  )
}

# Replace the GitHub release files with a fake release built from `parts`
# (file name -> data frame). Counts the files downloaded.
local_fake_release <- function(parts, season = 2023, env = parent.frame(), corrupt = NULL) {
  dir <- withr::local_tempdir(.local_envir = env)
  files <- list()
  for (name in names(parts)) {
    path <- file.path(dir, name)
    arrow::write_parquet(parts[[name]], path)
    sha <- paste(as.character(unclass(openssl::sha256(file(path)))), collapse = "")
    if (identical(name, corrupt)) sha <- strrep("0", 64)
    files[[length(files) + 1]] <- list(file = name, rows = nrow(parts[[name]]), sha256 = sha)
  }
  manifest <- list(season = season, rows = sum(vapply(parts, nrow, 1L)), files = files)
  jsonlite::write_json(manifest, file.path(dir, "manifest.json"), auto_unbox = TRUE)
  names_all <- c("manifest.json", names(parts))
  calls <- new.env()
  calls$assets <- character()
  testthat::local_mocked_bindings(
    github_get_json = function(path) {
      if (!grepl(paste0("statcast-", season, "$"), path)) return(NULL)
      list(assets = lapply(seq_along(names_all), function(i) list(id = i, name = names_all[[i]])))
    },
    github_download_asset = function(asset_id, dest) {
      name <- names_all[[as.integer(asset_id)]]
      calls$assets <- c(calls$assets, name)
      file.copy(file.path(dir, name), dest, overwrite = TRUE)
      invisible(dest)
    },
    .env = env
  )
  calls
}

test_that("statcast_pitches reads a season from the release files and caches it", {
  local_temp_cache()
  calls <- local_fake_release(list(
    "statcast-2023-04.parquet" = fake_statcast(4, "2023-04-02"),
    "statcast-2023-05.parquet" = fake_statcast(3, "2023-05-02")
  ))
  first <- suppressMessages(statcast_pitches(2023))
  expect_equal(nrow(first), 7)
  expect_equal(sort(unique(format(first$game_date, "%m"))), c("04", "05"))
  expect_true(cache_exists("statcast", "pitches", 2023))
  expect_length(calls$assets, 3)

  # The second time it comes from the cache.
  again <- statcast_pitches(2023, cols = c("game_date", "release_speed"))
  expect_equal(names(again), c("game_date", "release_speed"))
  expect_length(calls$assets, 3)
})

test_that("a file that doesn't match its checksum stops the download", {
  local_temp_cache()
  local_fake_release(list("statcast-2023-04.parquet" = fake_statcast()), corrupt = "statcast-2023-04.parquet")
  expect_error(suppressMessages(statcast_pitches(2023)), "checksum")
  expect_false(cache_exists("statcast", "pitches", 2023))
})

test_that("without release files, auto falls back to Savant and release-only stops", {
  local_temp_cache()
  local_fake_release(list("statcast-2023-04.parquet" = fake_statcast()), season = 2023)
  savant_calls <- 0
  local_mocked_bindings(statcast_from_savant = function(season, ...) {
    savant_calls <<- savant_calls + 1
    fake_statcast(2, sprintf("%d-06-01", season))
  })
  expect_message(out <- statcast_pitches(2022), "Baseball Savant")
  expect_equal(nrow(out), 2)
  expect_equal(savant_calls, 1)
  expect_error(suppressMessages(statcast_pitches(2021, from = "release")), "isn't in the release files")
  expect_equal(savant_calls, 1)
})

test_that("seasons before 2015 are refused", {
  expect_error(statcast_pitches(2014), "2015")
})

test_that("a Savant answer at the row cap is split and asked for again", {
  asked <- character()
  local_mocked_bindings(savant_fetch = function(from, to, ...) {
    asked <<- c(asked, paste(format(from), format(to)))
    days <- as.numeric(to - from) + 1
    if (days > 1) fake_statcast(savant_row_cap) else fake_statcast(10, format(from))
  })
  out <- savant_range(as.Date("2023-06-01"), as.Date("2023-06-03"), pause = 0)
  expect_equal(nrow(out), 30)
  expect_equal(asked[1], "2023-06-01 2023-06-03")
  expect_true(all(c("2023-06-01 2023-06-01", "2023-06-03 2023-06-03") %in% asked))
})

test_that("statcast_from_savant keeps regular-season pitches once each", {
  skip_if_not_installed("baseballr")
  local_mocked_bindings(savant_range = function(from, to, pause) {
    if (from == as.Date("2023-06-01")) {
      dplyr::bind_rows(fake_statcast(3, "2023-06-01"), fake_statcast(3, "2023-06-01"), fake_statcast(2, "2023-06-01", "S"))
    } else {
      tibble::tibble()
    }
  })
  out <- suppressMessages(statcast_from_savant(2023, pause = 0))
  expect_equal(nrow(out), 3)
  expect_true(all(out$game_type == "R"))
})

test_that("statcast_fix_types gives fixed column types", {
  raw <- data.frame(
    game_date = "2023-06-14", batter = 5.0, balls = "3", bat_speed = NA,
    sv_id = NA, umpire = NA, plate_x = 0.5, new_text = "x", stringsAsFactors = FALSE
  )
  out <- statcast_fix_types(raw)
  expect_s3_class(out$game_date, "Date")
  expect_type(out$batter, "integer")
  expect_type(out$balls, "integer")
  expect_type(out$bat_speed, "double")
  expect_type(out$sv_id, "character")
  expect_type(out$plate_x, "double")
  expect_type(out$new_text, "character")
})
