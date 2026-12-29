# Step 1: every fieldable MLB ball in play, 2016-2025, with the inputs the minor
# leagues also record (coarse) and the extra Statcast measurements (rich).
# Writes output/balls_in_play.parquet.

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
library(tidyverse)

out_dir <- file.path(rprojroot::find_package_root_file(), "projects", "outs-above-expected", "output")
dir.create(out_dir, showWarnings = FALSE)

seasons <- 2016:2025
cols <- c(
  "game_pk", "game_date", "game_year", "at_bat_number", "pitch_number", "type", "events", "des",
  "bb_type", "hc_x", "hc_y", "launch_speed", "launch_angle", "hit_distance_sc",
  "if_fielding_alignment", "of_fielding_alignment", "home_team", "stand", "outs_when_up",
  "on_1b", "on_2b", "on_3b", "hit_location", "pitcher", paste0("fielder_", 2:9)
)

# One season at a time keeps memory down.
steps <- list()
balls <- map(seasons, function(s) {
  p <- statcast_pitches(s, cols = cols) |> filter(type == "X")
  n_all <- nrow(p)
  p <- filter(p, events != "home_run")
  n_no_hr <- nrow(p)
  p <- filter(p, !(events == "sac_bunt" | grepl("\\bbunt", des, ignore.case = TRUE)))
  n_no_bunt <- nrow(p)
  p <- filter(p, !is.na(hc_x), !is.na(hc_y))
  n_coords <- nrow(p)
  p <- filter(p, !is.na(bb_type))
  steps[[as.character(s)]] <<- tibble(
    season = s, balls_in_play = n_all, home_runs = n_all - n_no_hr,
    bunts = n_no_hr - n_no_bunt, no_coordinates = n_no_bunt - n_coords,
    no_ball_type = n_coords - nrow(p), kept = nrow(p)
  )
  p
}) |> list_rbind()

unknown <- setdiff(unique(balls$events), unlist(fielded_events))
if (length(unknown) > 0) {
  stop("Events not sorted into outs and not-outs: ", paste(unknown, collapse = ", "),
    ". Add them to `fielded_events` in R/batted_ball.R.", call. = FALSE)
}

balls <- balls |>
  transmute(
    game_pk, game_date, season = as.integer(game_year), at_bat_number, pitch_number,
    events, out = events %in% fielded_events$out,
    # Coarse inputs: what minor-league play-by-play also has.
    bb_type, spray_angle = spray_angle(hc_x, hc_y), distance = coord_distance(hc_x, hc_y),
    hardness = hardness_label(launch_speed), park = home_team, stand,
    outs = outs_when_up, on_1b = !is.na(on_1b), on_2b = !is.na(on_2b), on_3b = !is.na(on_3b),
    # Rich inputs: Statcast only.
    launch_speed, launch_angle, hit_distance_sc, if_fielding_alignment, of_fielding_alignment,
    # Who was on the field, and who touched the ball first.
    hit_location = as.integer(hit_location), pitcher, across(starts_with("fielder_"))
  )

arrow::write_parquet(balls, file.path(out_dir, "balls_in_play.parquet"))

cat("Balls in play kept, by season\n")
print(as.data.frame(list_rbind(steps)), row.names = FALSE)

cat("\nOut rate by season and ball type\n")
balls |>
  summarise(out_rate = round(mean(out), 3), .by = c(season, bb_type)) |>
  pivot_wider(names_from = bb_type, values_from = out_rate) |>
  arrange(season) |>
  as.data.frame() |>
  print(row.names = FALSE)

cat("\nEvents, all seasons\n")
print(count(balls, out, events, sort = TRUE) |> as.data.frame(), row.names = FALSE)

cat("\nMissing values among the inputs (share of balls)\n")
miss <- colMeans(is.na(select(balls, spray_angle, distance, hardness, outs, launch_speed, launch_angle,
  hit_distance_sc, if_fielding_alignment, of_fielding_alignment, hit_location, fielder_2:fielder_9)))
print(round(miss[miss > 0], 4))

# Check the distance scale: on caught fly balls, where the ball was caught should be
# close to Statcast's own distance.
fly <- filter(balls, bb_type == "fly_ball", out, !is.na(hit_distance_sc), hit_distance_sc > 200)
cat("\nCaught fly balls over 200 ft: coordinate distance minus Statcast distance (ft)\n")
print(round(quantile(fly$distance - fly$hit_distance_sc, c(.1, .25, .5, .75, .9)), 1))
cat("Correlation:", round(cor(fly$distance, fly$hit_distance_sc), 3), "\n")

cat("\nHardness label shares by season\n")
balls |>
  count(season, hardness) |>
  mutate(share = round(n / sum(n), 3), .by = season) |>
  select(-n) |>
  pivot_wider(names_from = hardness, values_from = share) |>
  as.data.frame() |>
  print(row.names = FALSE)
