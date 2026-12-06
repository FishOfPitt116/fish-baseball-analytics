test_that("lahman_tables lists the main tables", {
  expect_true(all(c("Batting", "Pitching", "Fielding", "People", "Teams") %in% lahman_tables()))
})

test_that("lahman_tbl returns a tibble with the expected columns", {
  batting <- lahman_tbl("Batting")
  expect_s3_class(batting, "tbl_df")
  expect_true(all(c("playerID", "yearID", "teamID", "AB", "H", "HR") %in% names(batting)))
  expect_gt(nrow(batting), 100000)

  people <- lahman_tbl("People")
  expect_true(all(c("playerID", "retroID", "nameFirst", "nameLast") %in% names(people)))
})

test_that("lahman_tbl keeps only the requested columns", {
  out <- lahman_tbl("Batting", cols = c("playerID", "HR"))
  expect_named(out, c("playerID", "HR"))
  expect_error(lahman_tbl("Batting", cols = "nope"), "Unknown column")
})

test_that("lahman_tbl explains an unknown table", {
  expect_error(lahman_tbl("Battin"), "isn't a Lahman table")
  expect_error(lahman_tbl(c("Batting", "People")), "one table name")
})
