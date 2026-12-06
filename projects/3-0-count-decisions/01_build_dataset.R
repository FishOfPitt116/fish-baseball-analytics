# 3-0 count decisions, step 1: build the dataset.
#
# One row per 2016-2025 regular-season 3-0 pitch, from Statcast, with
# `swung_3_0`: 0 = the batter took it, 1 = the batter swung. Each plate
# appearance that reached 3-0 has exactly one 3-0 pitch, so this is also one
# row per plate appearance that reached 3-0.
#
# Run from anywhere in the repo:
#   Rscript projects/3-0-count-decisions/01_build_dataset.R
# Writes output/three_oh_pitches.parquet (git-ignored; rerun to recreate).

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
suppressMessages(library(tidyverse))

seasons <- 2016:2025

# How the 3-0 pitch is found -------------------------------------------------
#
# Statcast's `balls` and `strikes` are the count before each pitch, so the 3-0
# pitch is the one thrown with balls = 3 and strikes = 0. The shared
# statcast_game_state() (R/statcast_state.R) adds the base-out state, the
# count, swing or take, and the runs to the end of the inning. It needs every
# pitch of each half-inning, so it runs on whole seasons before filtering.
#
# Swings: swinging strike, foul, foul tip, ball in play, and the bunt and
# pitchout versions. Takes: ball, called strike, hit by pitch, pitchout.
# Left out:
# - Intentional walks (`events == "intent_walk"`). From 2023 they are four
#   automatic balls, so they pass through 3-0.
# - 3-0 pitches with no batter decision: automatic balls and strikes from
#   pitch-clock violations.

# Columns kept for each 3-0 pitch, besides the game state.
pitch_cols <- c(
  "game_date", "home_team", "away_team", "fld_score", "batter", "pitcher", "stand", "p_throws",
  "pitch_type", "pitch_name", "release_speed", "release_spin_rate", "pfx_x", "pfx_z",
  "plate_x", "plate_z", "sz_top", "sz_bot", "zone",
  "bb_type", "launch_speed", "launch_angle", "hit_distance_sc",
  "estimated_ba_using_speedangle", "estimated_woba_using_speedangle", "woba_value",
  "delta_run_exp", "n_thruorder_pitcher"
)

# Data -------------------------------------------------------------------------

# One season at a time, so only one season of every pitch is in memory.
per_season <- map(seasons, function(season) {
  pitches <- statcast_pitches(season, cols = union(pitch_cols, statcast_state_columns)) |>
    statcast_game_state()

  # How each plate appearance ended.
  pa_results <- pitches |>
    filter(pa_end) |>
    transmute(game_pk, at_bat_number, pa_event = events)

  at_3_0 <- pitches |>
    filter(count_pre == "3-0") |>
    left_join(pa_results, by = c("game_pk", "at_bat_number"))

  list(
    plate_appearances = n_distinct(pitches$game_pk, pitches$at_bat_number) -
      sum(pa_results$pa_event %in% "intent_walk"),
    at_3_0 = at_3_0
  )
})

all_3_0 <- map(per_season, "at_3_0") |> list_rbind()
pas_total <- sum(map_int(per_season, "plate_appearances"))

# Report what was left out, then keep only clear take/swing decisions.
excluded <- all_3_0 |>
  filter(pa_event %in% "intent_walk" | is.na(swing)) |>
  mutate(reason = if_else(pa_event %in% "intent_walk", "intentional walk", paste("3-0 pitch:", description))) |>
  count(reason, name = "plate_appearances")

# Player names (and Retrosheet IDs, for checking against Retrosheet in step 4)
# from the Chadwick Bureau register, matched on MLB ID.
ids <- player_ids(cols = c("mlbam_id", "retro_id", "name"))

three_oh <- all_3_0 |>
  filter(!pa_event %in% "intent_walk", !is.na(swing)) |>
  mutate(
    season = game_year,
    swung_3_0 = as.integer(swing),
    pitch_result = statcast_pitch_result(description),
    in_zone = zone %in% 1:9,
    batting_team = if_else(inning_topbot == "Top", away_team, home_team),
    fielding_team = if_else(inning_topbot == "Top", home_team, away_team)
  ) |>
  left_join(rename(ids, batter_name = name, batter_retro_id = retro_id), by = c("batter" = "mlbam_id")) |>
  left_join(rename(ids, pitcher_name = name, pitcher_retro_id = retro_id), by = c("pitcher" = "mlbam_id")) |>
  select(
    # Game and plate appearance
    season, game_date, game_pk, at_bat_number, pitch_number, home_team, away_team,
    inning, inning_topbot, batting_team, fielding_team, bat_score, fld_score,
    # Players
    batter, batter_name, batter_retro_id, stand, pitcher, pitcher_name, pitcher_retro_id, p_throws,
    n_thruorder_pitcher,
    # The decision and what happened
    swung_3_0, description, pitch_result, pa_end, pa_event,
    # The pitch
    pitch_type, pitch_name, release_speed, release_spin_rate, pfx_x, pfx_z,
    plate_x, plate_z, sz_top, sz_bot, zone, in_zone,
    # Batted ball
    bb_type, launch_speed, launch_angle, hit_distance_sc,
    estimated_ba_using_speedangle, estimated_woba_using_speedangle, woba_value, delta_run_exp,
    # Game state
    on1_pre, on2_pre, on3_pre, bases_pre, outs_pre, state_pre, count_pre, count_post, state_post,
    runs, runs_roi, inning_runs, inning_complete
  ) |>
  arrange(game_date, game_pk, at_bat_number)

if (anyDuplicated(three_oh[c("game_pk", "at_bat_number")]) > 0) {
  stop("Found two 3-0 pitches in one plate appearance.", call. = FALSE)
}

out_dir <- rprojroot::find_package_root_file("projects", "3-0-count-decisions", "output")
dir.create(out_dir, showWarnings = FALSE)
out <- file.path(out_dir, "three_oh_pitches.parquet")
arrow::write_parquet(three_oh, out)

# Summary ----------------------------------------------------------------------

cat("\nRegular-season plate appearances (excluding intentional walks):", pas_total, "\n")
cat("Pitches thrown at 3-0 (including intentional walks):", nrow(all_3_0), "\n")
cat("Left out:\n")
print(excluded)
cat("\nDataset rows:", nrow(three_oh), "\n")
cat("Rows missing a batter name:", sum(is.na(three_oh$batter_name)), "\n")
cat("Rows missing pitch location:", sum(is.na(three_oh$plate_x)), "\n\n")

three_oh |>
  summarise(
    pas_3_0 = n(),
    swing_rate = round(mean(swung_3_0), 3),
    in_zone = round(mean(in_zone), 3),
    .by = season
  ) |>
  print(n = Inf)

cat("\n3-0 pitch results:\n")
print(count(three_oh, swung_3_0, pitch_result, sort = TRUE), n = Inf)

message("Saved ", out)
