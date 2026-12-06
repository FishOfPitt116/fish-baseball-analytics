fixture <- function(name) testthat::test_path("fixtures", name)

# Point the cache at a new temporary folder for the calling test.
local_temp_cache <- function(env = parent.frame()) {
  dir <- withr::local_tempdir(.local_envir = env)
  withr::local_envvar(FISHBALL_DATA_DIR = dir, .local_envir = env)
  dir
}

# Replace downloads with copies of the sample files and count the calls.
local_fake_downloads <- function(env = parent.frame()) {
  calls <- new.env()
  calls$urls <- character()
  testthat::local_mocked_bindings(
    fb_download = function(url, dest, what = url, tries = 3) {
      calls$urls <- c(calls$urls, url)
      src <- if (grepl("gamelogs", url)) {
        fixture("gamelogs_2023_sample.zip")
      } else {
        fixture("plays_2023_sample.zip")
      }
      file.copy(src, dest, overwrite = TRUE)
      invisible(dest)
    },
    .env = env
  )
  calls
}
