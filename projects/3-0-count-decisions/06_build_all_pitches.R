# 3-0 count decisions, step 6: every pitch, for the zone model.
#
# The next models need to know where pitchers throw (in the strike zone or not)
# for a given batter, pitcher and game situation. A 3-0 count has only ~70,000
# pitches, so this step keeps every regular-season pitch of 2016-2025 (about
# 7 million), which a model can use with the count as one of its inputs.
#
# One row per pitch, with what's known before the pitch (batter, pitcher,
# count, base-out state, score, inning) and what happened (location, swing or
# take, and the batted ball), so the swing model can use it too.
#
# Left out (counts printed below): intentional-walk plate appearances,
# automatic balls and strikes, pitchouts, and pitches with no location.
#
# Run from anywhere in the repo:
#   Rscript projects/3-0-count-decisions/06_build_all_pitches.R
# Writes output/all_pitches/season=<year>.parquet, one file per season
# (git-ignored; rerun to recreate). Read them all with
#   arrow::open_dataset("projects/3-0-count-decisions/output/all_pitches")

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
suppressMessages(library(tidyverse))

seasons <- 2016:2025

out_dir <- rprojroot::find_package_root_file("projects", "3-0-count-decisions", "output")
pitch_dir <- file.path(out_dir, "all_pitches")
dir.create(pitch_dir, recursive = TRUE, showWarnings = FALSE)
unlink(list.files(pitch_dir, full.names = TRUE))  # start clean: no stale seasons

pitch_cols <- c(
  "game_date", "home_team", "away_team", "fld_score", "batter", "pitcher", "stand", "p_throws",
  "n_thruorder_pitcher", "pitch_type", "release_speed", "pfx_x", "pfx_z",
  "plate_x", "plate_z", "sz_top", "sz_bot", "zone",
  "bb_type", "launch_speed", "launch_angle", "estimated_woba_using_speedangle", "woba_value"
)

# One season at a time: game state needs every pitch of a half-inning, and only one
# season of pitches is in memory.
per_season <- map(seasons, function(season) {
  pitches <- statcast_pitches(season, cols = union(pitch_cols, statcast_state_columns)) |>
    statcast_game_state()

  pitches$exclusion <- zone_model_exclusion(pitches)
  kept <- pitches |>
    filter(is.na(exclusion)) |>
    mutate(
      season = game_year,
      pitcher_home = inning_topbot == "Top",   # the home team is in the field in the top half
      score_margin = bat_score - fld_score,    # batting team's lead before the pitch
      in_zone = zone %in% 1:9,                 # Statcast's zone
      in_strike_zone = in_strike_zone(plate_x, plate_z, sz_bot, sz_top)  # any part of the ball touches the zone
    ) |>
    select(
      # Game and plate appearance
      season, game_date, game_pk, at_bat_number, pitch_number, home_team, away_team,
      inning, inning_topbot, pitcher_home, bat_score, fld_score, score_margin,
      # Players
      batter, stand, pitcher, p_throws, n_thruorder_pitcher,
      # Before the pitch
      balls, strikes, count_pre, outs_pre, bases_pre, state_pre,
      # The pitch and what happened
      swing, description, events, pitch_type, release_speed, pfx_x, pfx_z,
      plate_x, plate_z, sz_top, sz_bot, zone, in_zone, in_strike_zone,
      # Batted ball
      bb_type, launch_speed, launch_angle, estimated_woba_using_speedangle, woba_value
    )

  if (anyDuplicated(kept[c("game_pk", "at_bat_number", "pitch_number")]) > 0) {
    stop("Found two pitches with the same game, plate appearance and pitch number in ", season, ".", call. = FALSE)
  }
  arrow::write_parquet(kept, file.path(pitch_dir, paste0("season=", season, ".parquet")))

  list(
    season = season,
    thrown = nrow(pitches),
    excluded = count(filter(pitches, !is.na(exclusion)), exclusion, name = "pitches"),
    kept = nrow(kept)
  )
})

# Summary ----------------------------------------------------------------------

cat("\nPitches by season (thrown, kept):\n")
print(map_dfr(per_season, \(x) tibble(season = x$season, thrown = x$thrown, kept = x$kept)), n = Inf)

cat("\nLeft out, all seasons:\n")
map(per_season, "excluded") |> list_rbind() |> summarise(pitches = sum(pitches), .by = exclusion) |> arrange(desc(pitches)) |> print()

all_pitches <- arrow::open_dataset(pitch_dir)
cat("\nPitches kept:", nrow(all_pitches), "\n")

by_count <- all_pitches |>
  summarise(pitches = n(), in_strike_zone = mean(in_strike_zone), swing_rate = mean(as.integer(swing)), .by = count_pre) |>
  collect() |>
  mutate(across(c(in_strike_zone, swing_rate), \(x) round(x, 3))) |>
  arrange(count_pre)
cat("\nShare of pitches in the strike zone, and swung at, by count:\n")
print(by_count, n = Inf)

# Check against step 1: its 3-0 pitches, less pitchouts and pitches with no location.
three_oh_file <- file.path(out_dir, "three_oh_pitches.parquet")
if (file.exists(three_oh_file)) {
  step_1 <- nrow(arrow::read_parquet(three_oh_file, col_select = "game_pk"))
  here <- by_count$pitches[by_count$count_pre == "3-0"]
  cat("\n3-0 pitches: ", here, " here, ", step_1, " in step 1 (the difference is pitchouts and pitches with no location)\n", sep = "")
}

message("Saved ", length(seasons), " season files to ", pitch_dir)
