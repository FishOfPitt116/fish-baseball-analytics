test_that("in_strike_zone counts any part of the ball touching the zone", {
  # Zone from 1.5 to 3.5 ft. The plate's edge is 0.708 ft from the middle and a
  # ball's radius is about 0.12 ft.
  x <- c(0, 0.8, 0.85, -0.8, -0.85, 0, 0, 0, 0)
  z <- c(2.5, 2.5, 2.5, 2.5, 2.5, 3.55, 3.7, 1.45, 1.3)
  expect_equal(
    in_strike_zone(x, z, sz_bot = 1.5, sz_top = 3.5),
    c(TRUE, TRUE, FALSE, TRUE, FALSE, TRUE, FALSE, TRUE, FALSE)
  )
})

test_that("in_strike_zone is NA when the location or the zone is missing", {
  expect_equal(
    in_strike_zone(c(NA, 0, 0, 0), c(2.5, NA, 2.5, 2.5), c(1.5, 1.5, NA, 1.5), c(3.5, 3.5, 3.5, NA)),
    rep(NA, 4)
  )
})

test_that("a missing value is unknown even when the other numbers say the pitch missed", {
  expect_equal(in_strike_zone(NA, 9, 1.5, 3.5), NA)
  expect_equal(in_strike_zone(5, NA, 1.5, 3.5), NA)
})

test_that("a different ball radius moves the edge", {
  expect_true(in_strike_zone(0.80, 2.5, 1.5, 3.5, ball_radius = 0.12))
  expect_false(in_strike_zone(0.80, 2.5, 1.5, 3.5, ball_radius = 0.05))
})

zone_toy <- function() {
  tibble::tibble(
    game_pk = c(1, 1, 1, 1, 2, 2, 2, 3, 3, 4),
    at_bat_number = c(1, 1, 1, 1, 1, 1, 1, 1, 1, 1),
    description = c(
      "ball", "called_strike", "foul", "hit_into_play",   # a normal plate appearance
      "ball", "ball", "ball",                             # an intentional walk thrown as real pitches
      "pitchout", "swinging_pitchout",                    # pitchouts
      "automatic_ball"                                    # pitch clock
    ),
    events = c(NA, NA, NA, "single", NA, NA, "intent_walk", NA, NA, NA),
    swing = c(FALSE, FALSE, TRUE, TRUE, FALSE, FALSE, FALSE, FALSE, TRUE, NA),
    plate_x = 0, plate_z = 2.5, sz_bot = 1.5, sz_top = 3.5
  )
}

test_that("zone_model_exclusion marks pitches the pitcher wasn't aiming for the zone", {
  x <- zone_toy()
  expect_equal(
    zone_model_exclusion(x),
    c(rep(NA, 4), rep("intentional walk", 3), "pitchout", "pitchout", "no batter decision")
  )
})

test_that("a pitch with no location is excluded last", {
  x <- zone_toy()
  x$plate_x[c(1, 5, 10)] <- NA
  ex <- zone_model_exclusion(x)
  expect_equal(ex[1], "no location")
  expect_equal(ex[5], "intentional walk")
  expect_equal(ex[10], "no batter decision")
})

test_that("an intentional walk excludes every pitch of its plate appearance, not only the last", {
  x <- zone_toy()
  expect_true(all(zone_model_exclusion(x)[5:7] == "intentional walk"))
  # The same at-bat number in another game is unaffected.
  expect_true(all(is.na(zone_model_exclusion(x)[1:4])))
})
