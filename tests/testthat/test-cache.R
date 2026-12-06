test_that("FISHBALL_DATA_DIR sets the cache folder", {
  dir <- local_temp_cache()
  expect_equal(fishball_data_dir(), dir)
  expect_equal(
    cache_path("retrosheet", "plays", 2023),
    file.path(dir, "retrosheet", "plays", "season=2023.parquet")
  )
})

test_that("the cache defaults to data/ at the repository root", {
  withr::local_envvar(FISHBALL_DATA_DIR = NA)
  root <- tryCatch(rprojroot::find_package_root_file(), error = function(e) NULL)
  skip_if(is.null(root), "Not running inside the repository (for example, under R CMD check)")
  expect_equal(fishball_data_dir(), file.path(root, "data"))
})

test_that("cached seasons read back unchanged, and can be combined", {
  local_temp_cache()
  a <- tibble::tibble(season = 2022L, x = 1:3, y = c("a", "b", "c"))
  b <- tibble::tibble(season = 2023L, x = 4:5, y = c("d", "e"))
  expect_false(cache_exists("src", "ds", 2022))
  cache_write(a, "src", "ds", 2022)
  cache_write(b, "src", "ds", 2023)
  expect_true(cache_exists("src", "ds", 2022))

  one <- cache_read("src", "ds", 2022)
  expect_equal(one, a)

  both <- cache_read("src", "ds", c(2022, 2023))
  both <- both[order(both$season, both$x), ]
  expect_equal(both, dplyr::bind_rows(a, b))
})

test_that("cache_read keeps only the requested columns", {
  local_temp_cache()
  cache_write(tibble::tibble(a = 1L, b = 2L, c = 3L), "src", "ds", 2023)
  expect_named(cache_read("src", "ds", 2023, cols = c("c", "a")), c("c", "a"))
  expect_error(cache_read("src", "ds", 2023, cols = "nope"), "Unknown column")
})

test_that("cache_write leaves no temporary file behind", {
  dir <- local_temp_cache()
  cache_write(tibble::tibble(a = 1L), "src", "ds", 2023)
  files <- list.files(dir, recursive = TRUE)
  expect_equal(files, file.path("src", "ds", "season=2023.parquet"))
})
