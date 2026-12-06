# Downloads real data from Retrosheet. Run with:
#   FISHBALL_ONLINE_TESTS=true Rscript -e 'devtools::test()'

skip_if_not(
  identical(Sys.getenv("FISHBALL_ONLINE_TESTS"), "true"),
  "Set FISHBALL_ONLINE_TESTS=true to run tests that download from Retrosheet"
)

test_that("2023 game logs and play-by-play download, cache and reload", {
  dir <- local_temp_cache()

  games <- suppressMessages(retro_gamelogs(2023))
  expect_equal(nrow(games), 2430)
  expect_equal(sum(games$h_score > games$v_score) + sum(games$h_score < games$v_score), 2430)

  plays <- suppressMessages(retro_plays(2023))
  expect_gt(nrow(plays), 180000)
  expect_lt(nrow(plays), 210000)
  expect_true(all(c("regular", "worldseries") %in% plays$gametype))

  # The regular-season plays cover every game in the game logs, and their
  # runs add up to the game logs' final scores.
  regular <- plays[plays$gametype == "regular", ]
  expect_equal(length(unique(regular$gid)), 2430)
  expect_equal(sum(regular$runs), sum(games$h_score + games$v_score))

  # A second load comes from the cache, with no download.
  local_mocked_bindings(fb_download = function(...) stop("should not download"))
  expect_equal(nrow(retro_plays(2023, cols = "gid")), nrow(plays))
})
