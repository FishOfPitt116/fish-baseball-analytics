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

test_that("game-state columns are right for a real season", {
  local_temp_cache()
  plays <- suppressMessages(retro_plays(2023, cols = c("gametype", game_state_columns))) |>
    dplyr::filter(gametype == "regular") |>
    add_base_out_state() |>
    add_runs_rest_of_inning()

  # In game order, innings never go backwards within a game.
  expect_true(all(dplyr::summarise(plays, ok = all(diff(inning) >= 0), .by = "gid")$ok))

  # Each game's half-inning runs add up to its final score in the game logs.
  games <- suppressMessages(retro_gamelogs(2023, cols = c("date", "game_num", "h_team", "h_score", "v_score")))
  half_innings <- dplyr::distinct(plays, gid, inning, top_bot, inning_runs)
  expect_equal(sum(half_innings$inning_runs), sum(games$h_score + games$v_score))

  # Almost every half-inning is complete; the rest are walk-offs and the like.
  complete <- dplyr::distinct(plays, gid, inning, top_bot, inning_complete)
  expect_gt(mean(complete$inning_complete), 0.99)

  # The run expectancy matrix lands where it's known to be: about half a run
  # with the bases empty and nobody out, about 2.2 with the bases loaded.
  re <- plays |>
    dplyr::filter(inning_complete, state_pre != "3 outs") |>
    dplyr::summarise(re = mean(runs_roi), .by = "state_pre")
  expect_setequal(re$state_pre, as.vector(outer(c("___", "1__", "_2_", "12_", "__3", "1_3", "_23", "123"), 0:2, paste)))
  expect_gt(re$re[re$state_pre == "___ 0"], 0.4)
  expect_lt(re$re[re$state_pre == "___ 0"], 0.6)
  expect_gt(re$re[re$state_pre == "123 0"], 1.9)
  expect_lt(re$re[re$state_pre == "123 0"], 2.6)
  expect_lt(re$re[re$state_pre == "___ 2"], 0.15)
})

test_that("the run expectancy matrix and run values are right for a real season", {
  local_temp_cache()
  plays <- suppressMessages(retro_plays(2019, cols = c("gametype", "event", game_state_columns))) |>
    dplyr::filter(gametype == "regular") |>
    add_base_out_state() |>
    add_runs_rest_of_inning()
  m <- re_matrix(plays)
  re <- function(state) m$re[m$state == state]

  # Every state is seen, and the values land where 2019's are known to be.
  expect_true(all(m$n > 300))
  expect_gt(re("___ 0"), 0.45)
  expect_lt(re("___ 0"), 0.58)
  expect_gt(re("123 0"), 2.1)
  expect_lt(re("123 0"), 2.6)
  expect_gt(re("__3 0"), 1.2)
  # More outs always means fewer expected runs.
  wide <- split(m$re, m$bases)
  expect_true(all(vapply(wide, function(x) all(diff(x) < 0), logical(1))))

  # Over a complete half-inning, run values telescope to runs scored minus the starting
  # expectancy, so a season sums to about zero (extra-inning placed runners aside).
  v <- add_run_values(dplyr::filter(plays, inning_complete), m)
  expect_lt(abs(mean(dplyr::summarise(v, s = sum(re24), .by = c("gid", "inning", "top_bot"))$s)), 0.02)

  # A home run with the bases empty adds exactly one run.
  hr_empty <- dplyr::filter(v, grepl("^HR", event), bases_pre == "___")
  expect_true(all(abs(hr_empty$re24 - 1) < 1e-9))
})

test_that("pitches and the count-aware matrix are right for a real season", {
  plays <- suppressMessages(retro_plays(2019, cols = c("gametype", "balls", "strikes", pitch_columns))) |>
    dplyr::filter(gametype == "regular") |>
    add_base_out_state() |>
    add_runs_rest_of_inning()
  x <- expand_pitches(plays)

  # About 3.9 pitches per plate appearance, and the count before each plate
  # appearance's last pitch matches Retrosheet's own count.
  expect_gt(nrow(x), 700000)
  expect_lt(nrow(x), 770000)
  last <- dplyr::filter(x, pa_end)
  expect_gt(nrow(last), 0.999 * sum(plays$pa == 1))
  expect_gt(mean(last$balls_pre == last$balls & last$strikes_pre == last$strikes), 0.999)

  m <- re_count_matrix(x)
  re <- function(state, count) m$re[m$state == state & m$count == count]
  # At 0-0 it's close to the base-out matrix; a hitter's count is worth more.
  base <- re_matrix(plays)
  expect_lt(abs(re("___ 0", "0-0") - base$re[base$state == "___ 0"]), 0.01)
  expect_gt(re("___ 0", "3-0"), re("___ 0", "0-0") + 0.15)
  expect_lt(re("___ 0", "0-2"), re("___ 0", "0-0") - 0.05)

  # Pitch values add up to each plate appearance's RE24 when nothing happened
  # during it.
  v <- add_pitch_run_values(x, m)
  per_pa <- v |>
    dplyr::filter(!is.na(pa_pn), inning_complete) |>
    dplyr::summarise(value = sum(run_value), plays = dplyr::n_distinct(pn), .by = c("gid", "pa_pn")) |>
    dplyr::filter(plays == 1) |>
    dplyr::inner_join(
      dplyr::select(add_run_values(dplyr::filter(plays, pa == 1), base), gid, pa_pn = pn, re24),
      by = c("gid", "pa_pn")
    )
  expect_lt(abs(mean(per_pa$value - per_pa$re24)), 0.005)
  expect_lt(mean(abs(per_pa$value - per_pa$re24)), 0.01)
})

test_that("a Statcast season loads from the release files and matches Retrosheet", {
  local_temp_cache()
  pitches <- suppressMessages(statcast_pitches(2023, from = "release"))

  # A full regular season, every pitch once, with fixed types.
  expect_equal(dplyr::n_distinct(pitches$game_pk), 2430)
  expect_gt(nrow(pitches), 700000)
  expect_equal(anyDuplicated(pitches[c("game_pk", "at_bat_number", "pitch_number")]), 0)
  expect_true(all(pitches$game_type == "R"))
  expect_s3_class(pitches$game_date, "Date")
  expect_type(pitches$balls, "integer")
  expect_true(all(pitches$balls <= 3 & pitches$strikes <= 2))

  # The same number of plate appearances reach 3-0 as in Retrosheet, leaving out
  # intentional walks (from 2023, Statcast records one as four automatic balls).
  plays <- suppressMessages(retro_plays(2023, cols = c("gametype", "pa", "iw", "pitches"))) |>
    dplyr::filter(gametype == "regular", pa == 1, iw == 0)
  retro_3_0 <- sum(grepl("^[BIPV]{3}", gsub("[^A-Z]|N", "", plays$pitches)))
  ibb <- dplyr::distinct(dplyr::filter(pitches, events == "intent_walk"), game_pk, at_bat_number)
  savant_3_0 <- dplyr::filter(pitches, balls == 3, strikes == 0) |>
    dplyr::distinct(game_pk, at_bat_number) |>
    dplyr::anti_join(ibb, by = c("game_pk", "at_bat_number")) |>
    nrow()
  expect_lt(abs(savant_3_0 / retro_3_0 - 1), 0.005)

  # Read again from the cache, with only some columns.
  again <- statcast_pitches(2023, cols = c("game_pk", "zone"))
  expect_equal(names(again), c("game_pk", "zone"))
  expect_equal(nrow(again), nrow(pitches))
})

test_that("Statcast game state gives the same count-aware matrix as Retrosheet", {
  sc <- suppressMessages(statcast_pitches(2019, cols = statcast_state_columns)) |>
    statcast_game_state()
  plays <- suppressMessages(retro_plays(2019, cols = c("gametype", pitch_columns))) |>
    dplyr::filter(gametype == "regular") |>
    add_base_out_state() |>
    add_runs_rest_of_inning()
  both <- dplyr::inner_join(
    re_count_matrix(sc), re_count_matrix(expand_pitches(plays)),
    by = c("state", "count"), suffix = c("_sc", "_rs")
  )
  well_seen <- both$n_rs >= 500
  expect_gt(sum(well_seen), 150)
  expect_lt(max(abs(both$re_sc - both$re_rs)[well_seen]), 0.01)
  expect_lt(max(abs(both$n_sc / both$n_rs - 1)[well_seen]), 0.01)

  # Walk-offs and the like: a few hundred unfinished half-innings, as in Retrosheet.
  incomplete_sc <- dplyr::n_distinct(dplyr::filter(sc, !inning_complete)[c("game_pk", "inning", "inning_topbot")])
  incomplete_rs <- dplyr::n_distinct(dplyr::filter(plays, !inning_complete)[c("gid", "inning", "top_bot")])
  expect_lt(abs(incomplete_sc - incomplete_rs), 5)
})

test_that("player_ids names every Statcast batter and pitcher", {
  local_temp_cache()
  ids <- suppressMessages(player_ids(cols = c("mlbam_id", "retro_id", "name")))
  expect_gt(nrow(ids), 20000)
  expect_equal(anyDuplicated(stats::na.omit(ids$mlbam_id)), 0)
  sc <- suppressMessages(statcast_pitches(2023, cols = c("batter", "pitcher")))
  players <- unique(c(sc$batter, sc$pitcher))
  expect_gt(mean(players %in% ids$mlbam_id), 0.995)
  expect_equal(ids$name[match(660271L, ids$mlbam_id)], "Shohei Ohtani")
})

test_that("Savant's 2024 Outs Above Average downloads with every position", {
  local_temp_cache()
  oaa <- suppressMessages(oaa_leaderboard(2024, position = names(oaa_positions)))
  all <- oaa[oaa$position == "all", ]
  ss <- oaa[oaa$position == "SS", ]
  expect_gt(nrow(all), 500)
  expect_gt(nrow(ss), 100)
  expect_setequal(unique(oaa$position), names(oaa_positions))
  expect_true(682928L %in% ss$player_id) # CJ Abrams
  expect_false(anyNA(oaa$opportunities))
  # OAA is measured against league-wide expected outs, so the total across
  # every fielder is close to zero; a large sum would mean missing rows.
  expect_lt(abs(sum(all$oaa)), 60)
  # A player's opportunities at each position add up to his total.
  by_pos <- dplyr::summarise(oaa[oaa$position != "all", ], n = sum(opportunities), .by = "player_id")
  joined <- merge(by_pos, all[, c("player_id", "opportunities")], by = "player_id")
  expect_gt(mean(joined$n == joined$opportunities), 0.95)
  expect_true(all(all$player_id %in% player_ids(cols = "mlbam_id")$mlbam_id))
})
