test_that("spray_angle points up the middle, toward third and toward first", {
  expect_equal(spray_angle(125.42, 100), 0)
  expect_equal(spray_angle(125.42 - 50, 198.27 - 50), -45)
  expect_equal(spray_angle(125.42 + 50, 198.27 - 50), 45)
  expect_true(is.na(spray_angle(NA, 100)))
})

test_that("coord_distance is feet from home plate", {
  expect_equal(coord_distance(125.42, 198.27), 0)
  expect_equal(coord_distance(125.42, 198.27 - 100), 250)
  expect_equal(coord_distance(125.42 + 30, 198.27 - 40), 125)
})

test_that("hardness_label splits exit speed at the cutoffs", {
  expect_equal(
    hardness_label(c(60, 84.9, 85, 94.9, 95, 110, NA)),
    c("soft", "soft", "medium", "medium", "hard", "hard", NA)
  )
  expect_equal(hardness_label(90, cutoffs = c(medium = 70, hard = 90)), "hard")
})

test_that("no event is both an out and not an out", {
  expect_length(intersect(fielded_events$out, fielded_events$not_out), 0)
  expect_true("field_error" %in% fielded_events$not_out)
})
