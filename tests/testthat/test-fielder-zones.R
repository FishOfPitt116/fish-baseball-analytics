test_that("zone_id bins spray angle, and distance except for grounders", {
  z <- zone_id(c(-12, -12, 3, 60, -80, 10), c(100, 175, 300, 200, 90, 500), c("ground_ball", "line_drive", "fly_ball", "popup", "ground_ball", "fly_ball"))
  expect_equal(z, c("s-15", "s-15|r150", "s0|r300", "s40|r180", "s-45", "s10|r420"))
  expect_true(is.na(zone_id(NA, 100, "fly_ball")))
  expect_true(is.na(zone_id(10, NA, "fly_ball")))
  expect_equal(zone_id(10, NA, "ground_ball"), "s10")
  expect_equal(zone_spray(c("s-15|r150", "s5")), c("s-15", "s5"))
})

test_that("fielders_long gives one row per position with the pitcher at 1", {
  balls <- tibble::tibble(game_pk = 1L, at_bat_number = 2L, pitch_number = 3L, pitcher = 101L, fielder_2 = 102L, fielder_3 = 103L, fielder_4 = 104L, fielder_5 = 105L, fielder_6 = 106L, fielder_7 = 107L, fielder_8 = 108L, fielder_9 = 109L)
  long <- fielders_long(balls)
  expect_equal(long$position, 1:9)
  expect_equal(long$fielder_id, 101:109)
})

# Made-up outs: zone A is a shortstop's (70%) and third baseman's (30%), with plenty
# of outs; zone B has only a few outs in one season, so it borrows from wider groups.
fake_outs <- function() {
  a <- tibble::tibble(season = 2024L, stand = "R", bb_type = "ground_ball", zone = "s-20", hit_location = c(rep(6L, 70), rep(5L, 30)))
  b24 <- tibble::tibble(season = 2024L, stand = "R", bb_type = "line_drive", zone = "s0|r240", hit_location = c(8L, 8L, 8L, 9L))
  b23 <- tibble::tibble(season = 2023L, stand = "R", bb_type = "line_drive", zone = "s0|r240", hit_location = c(rep(8L, 20), rep(7L, 20)))
  dplyr::bind_rows(a, b24, b23)
}

test_that("zone_shares uses the season's own outs when there are enough, and borrows otherwise", {
  sh <- zone_shares(fake_outs(), min_outs = 30)
  a <- sh[sh$zone == "s-20", ]
  expect_equal(a$level, c("season", "season"))
  expect_equal(sort(a$share), c(0.3, 0.7))
  # 2024's zone B has 4 outs, so it uses both seasons: 23 of 44 by the center fielder.
  b24 <- sh[sh$zone == "s0|r240" & sh$season == 2024L, ]
  expect_equal(unique(b24$level), "all_seasons")
  expect_equal(b24$share[b24$position == 8L], 23 / 44)
  expect_equal(b24$share[b24$position == 9L], 1 / 44)
  # 2023's zone B has 40 outs of its own.
  b23 <- sh[sh$zone == "s0|r240" & sh$season == 2023L, ]
  expect_equal(unique(b23$level), "season")
  # Every cell's shares sum to 1.
  sums <- dplyr::summarise(sh, s = sum(share), .by = c(season, stand, bb_type, zone))
  expect_equal(sums$s, rep(1, nrow(sums)))
})

test_that("zone_shares falls back to the spray bin when even the widest zone group is thin", {
  outs <- tibble::tibble(season = 2024L, stand = c("R", "L", "L"), bb_type = "fly_ball", zone = c("s10|r300", "s10|r330", "s10|r330"), hit_location = c(8L, 9L, 9L))
  sh <- zone_shares(outs, min_outs = 30)
  expect_equal(unique(sh$level), "spray_bin")
  r <- sh[sh$stand == "R", ]
  expect_equal(r$share[r$position == 9L], 2 / 3)
})

test_that("zone_shares covers cells where no out was made, from wider groups", {
  hits <- tibble::tibble(season = 2022L, stand = "L", bb_type = "ground_ball", zone = "s-20", hit_location = 7L)
  sh <- zone_shares(fake_outs(), balls = dplyr::bind_rows(fake_outs(), hits))
  new <- sh[sh$season == 2022L, ]
  expect_equal(unique(new$level), "both_hands")
  expect_equal(new$share[new$position == 6L], 0.7)
})

test_that("ball_opportunities credits outs and errors to the fielder and splits hits by zone", {
  shares <- zone_shares(fake_outs())
  balls <- tibble::tibble(
    game_pk = 1L, at_bat_number = 1:5, pitch_number = 1L, season = 2024L, stand = "R",
    bb_type = "ground_ball", zone = "s-20",
    events = c("field_out", "single", "field_error", "fielders_choice", "single"),
    out = c(TRUE, FALSE, FALSE, FALSE, FALSE),
    hit_location = c(6L, 7L, 5L, 6L, NA)
  )
  opp <- ball_opportunities(balls, shares)
  expect_equal(opp$position[opp$at_bat_number == 1], 6L)
  expect_equal(opp$kind[opp$at_bat_number == 1], "out")
  expect_equal(opp$position[opp$at_bat_number == 3], 5L)
  expect_equal(opp$kind[opp$at_bat_number == 3], "touched")
  expect_equal(opp$kind[opp$at_bat_number == 4], "touched")
  # The single picked up by the left fielder belongs to the infielders of its zone.
  hit <- opp[opp$at_bat_number == 2, ]
  expect_setequal(hit$position, c(5L, 6L))
  expect_equal(sum(hit$share), 1)
  expect_equal(hit$share[hit$position == 6L], 0.7)
  expect_equal(sum(opp$share[opp$at_bat_number == 5]), 1)
})
