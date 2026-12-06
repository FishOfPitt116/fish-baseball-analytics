test_that("check_seasons sorts, removes duplicates and returns integers", {
  expect_identical(check_seasons(c(2024, 2022, 2022), 1871, "X"), c(2022L, 2024L))
})

test_that("check_seasons rejects seasons out of range with a clear message", {
  expect_error(check_seasons(1850, 1871, "Retrosheet game logs"), "covers 1871 to")
  expect_error(check_seasons(2099, 1871, "Retrosheet game logs"), "Not available: 2099")
})

test_that("check_seasons rejects things that aren't years", {
  expect_error(check_seasons("2023", 1871, "X"), "whole years")
  expect_error(check_seasons(2023.5, 1871, "X"), "whole years")
  expect_error(check_seasons(integer(), 1871, "X"), "whole years")
  expect_error(check_seasons(NA, 1871, "X"), "whole years")
})

test_that("to_integer_cols converts numbers and blanks", {
  df <- data.frame(a = c("1", "", NA, "-2"), b = c("x", "y", "z", "w"))
  out <- to_integer_cols(df, "a")
  expect_identical(out$a, c(1L, NA, NA, -2L))
  expect_identical(out$b, df$b)
})

test_that("to_integer_cols warns about non-numbers unless told they're expected", {
  df <- data.frame(a = c("1", "?"), b = c("2", "?"))
  expect_warning(to_integer_cols(df, "a"), "aren't whole numbers")
  expect_no_warning(out <- to_integer_cols(df, "b", quiet_cols = "b"))
  expect_identical(out$b, c(2L, NA))
})

test_that("fb_download reports a missing file without retrying", {
  calls <- 0
  local_mocked_bindings(
    curl_fetch_disk = function(url, path, ...) {
      calls <<- calls + 1
      list(status_code = 404L)
    },
    .package = "curl"
  )
  expect_error(
    fb_download("https://example.com/x.zip", tempfile(), what = "Thing for 1901"),
    "Thing for 1901 isn't available"
  )
  expect_equal(calls, 1)
})

test_that("fb_download retries server errors, then gives up", {
  calls <- 0
  local_mocked_bindings(
    curl_fetch_disk = function(url, path, ...) {
      calls <<- calls + 1
      list(status_code = 503L)
    },
    .package = "curl"
  )
  local_mocked_bindings(Sys.sleep = function(time) NULL, .package = "base")
  expect_error(
    fb_download("https://example.com/x.zip", tempfile(), what = "Thing"),
    "failed after 3 tries: HTTP 503"
  )
  expect_equal(calls, 3)
})
