# 3-0 count decisions, step 1: build the dataset.
#
# One row per 2016-2025 regular-season plate appearance that reached a 3-0
# count, with `swung_3_0`:
#   0 = the batter took the 3-0 pitch, 1 = the batter swung at it.
#
# Run from anywhere in the repo:
#   Rscript projects/3-0-count-decisions/01_build_dataset.R
# Writes output/three_oh_pas.parquet (git-ignored; rerun to recreate).

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
suppressMessages(library(tidyverse))

seasons <- 2016:2025

# How the 3-0 pitch is found -------------------------------------------------
#
# The shared expand_pitches() (R/count_state.R) turns each plate appearance's
# pitch string into one row per pitch, with the count before it and whether
# the batter swung or took. A plate appearance reached 3-0 when its third
# pitch was ball three with no strikes; the pitch thrown at 3-0 is the 3-0
# pitch.
#
# Swings: swinging strike, foul, foul tip, ball in play, and the bunt and
# pitchout versions. Takes: ball, called strike, intentional ball, pitchout,
# hit by pitch. Not a batter decision, so excluded: V (automatic ball, e.g. a
# pitch-clock violation by the pitcher), A (automatic strike, a pitch-clock
# violation by the batter), K (strike of unknown type).

# Data -------------------------------------------------------------------------

plays <- retro_plays(seasons, cols = union(c(
  "season", "date", "gametype", "score_v", "score_h",
  "batteam", "pitteam", "batter", "pitcher", "bathand", "pithand",
  "pa", "iw", "event", "pitches",
  "ab", "single", "double", "triple", "hr", "walk", "k", "hbp", "sh", "sf",
  "rbi"
), game_state_columns))

# Game state for every play (shared helpers in R/game_state.R): the base-out
# state before and after the play, and the runs scored from the play to the
# end of its half-inning. This needs every play of each half-inning, so it runs
# before filtering down to plate appearances.
plays <- plays |>
  add_base_out_state() |>
  add_runs_rest_of_inning()

# Every regular-season pitch, with its count and swing or take. Mid-plate-
# appearance plays (stolen bases, wild pitches) are needed to piece plate
# appearances together, so this runs before keeping only plate appearances.
pitches <- plays |>
  filter(gametype == "regular") |>
  select(all_of(c(pitch_columns, "state_pre", "state_post", "runs_roi"))) |>
  expand_pitches()

reached_3_0 <- pitches |>
  filter(balls_pre == 2, strikes_pre == 0, pitch %in% pitch_balls) |>
  distinct(gid, pa_pn)
pitch_at_3_0 <- pitches |>
  filter(count_pre == "3-0") |>
  transmute(gid, pa_pn, pitch_3_0 = pitch, swung_3_0 = as.integer(swing))

# Regular-season plate appearances, not counting intentional walks.
pas <- plays |>
  filter(gametype == "regular", pa == 1, iw == 0) |>
  select(-gametype, -pa, -iw) |>
  mutate(pitches_clean = str_remove_all(pitches, "[^A-Z]|N"))

three_oh_all <- pas |>
  semi_join(reached_3_0, by = c("gid", "pn" = "pa_pn")) |>
  left_join(pitch_at_3_0, by = c("gid", "pn" = "pa_pn"))

# Report what was excluded, then keep only clear take/swing decisions.
excluded <- three_oh_all |>
  filter(is.na(swung_3_0)) |>
  mutate(reason = if_else(is.na(pitch_3_0), "no 3-0 pitch thrown", paste("3-0 pitch code", pitch_3_0))) |>
  count(reason, name = "plate_appearances")

# Player names from Lahman, matched on Retrosheet ID.
people <- lahman_tbl("People", cols = c("retroID", "nameFirst", "nameLast")) |>
  filter(!is.na(retroID)) |>
  transmute(retroID, name = paste(nameFirst, nameLast))

three_oh <- three_oh_all |>
  filter(!is.na(swung_3_0)) |>
  left_join(rename(people, batter_name = name), by = c("batter" = "retroID")) |>
  left_join(rename(people, pitcher_name = name), by = c("pitcher" = "retroID")) |>
  relocate(gid, pn, inning, top_bot, .after = date) |>
  relocate(outs_pre:inning_complete, .after = score_h) |>
  relocate(runs, .before = runs_roi) |>
  relocate(batter_name, .after = batter) |>
  relocate(pitcher_name, .after = pitcher) |>
  relocate(pitch_3_0, swung_3_0, .after = pitches_clean) |>
  arrange(date, gid, pn)

out_dir <- rprojroot::find_package_root_file("projects", "3-0-count-decisions", "output")
dir.create(out_dir, showWarnings = FALSE)
out <- file.path(out_dir, "three_oh_pas.parquet")
arrow::write_parquet(three_oh, out)

# Summary ----------------------------------------------------------------------

cat("\nRegular-season plate appearances (excluding intentional walks):", nrow(pas), "\n")
cat("Reached 3-0:", nrow(three_oh_all), "\n")
cat("Excluded (no batter decision on the 3-0 pitch):\n")
print(excluded)
cat("\nDataset rows:", nrow(three_oh), "\n")
cat("Rows missing a batter name (players not yet in Lahman):", sum(is.na(three_oh$batter_name)), "\n\n")

three_oh |>
  summarise(
    pas_3_0 = n(),
    swing_rate = round(mean(swung_3_0), 3),
    .by = season
  ) |>
  print(n = Inf)

cat("\n3-0 pitch codes:\n")
print(count(three_oh, swung_3_0, pitch_3_0, sort = TRUE), n = Inf)

message("Saved ", out)
