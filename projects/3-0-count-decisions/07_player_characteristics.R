# 3-0 count decisions, step 7: pitcher and batter characteristics.
#
# For the zone model: measurable traits of each pitcher (zone rate, walk rate,
# velocity, ...) and batter (chase rate, contact rate, zone height, ...) that
# say WHY players differ, not only who they are.
#
# Each season's values come only from the player's EARLIER seasons (the previous
# three), shrunk toward the league average by how many pitches they rest on, so
# they never include the pitch being predicted. The first season (2016) has no
# earlier data, so it gets no rows. A player with no history gets the league
# average and `has_history = FALSE`.
#
# Run from anywhere in the repo, after step 6:
#   Rscript projects/3-0-count-decisions/07_player_characteristics.R
# Writes output/pitcher_characteristics.parquet and
# output/batter_characteristics.parquet (git-ignored; rerun to recreate).

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
suppressMessages(library(tidyverse))

out_dir <- rprojroot::find_package_root_file("projects", "3-0-count-decisions", "output")
pitch_dir <- file.path(out_dir, "all_pitches")
files <- list.files(pitch_dir, pattern = "^season=.*\\.parquet$", full.names = TRUE)
if (length(files) == 0) {
  stop("No season files in output/all_pitches/. Run step 06_build_all_pitches.R first.", call. = FALSE)
}

window <- 3   # earlier seasons to use
k <- 100      # pitches' worth of weight the league average gets

cols <- c(
  "season", "pitcher", "batter", "balls", "strikes", "count_pre", "in_strike_zone", "swing",
  "description", "events", "pitch_type", "release_speed", "zone", "sz_top", "sz_bot",
  "estimated_woba_using_speedangle"
)

# One season at a time, so only one season of pitches is in memory.
per_season <- map(files, function(file) {
  pitches <- arrow::read_parquet(file, col_select = all_of(cols))
  list(
    pitcher = player_season_stats(pitches, "pitcher"),
    batter = player_season_stats(pitches, "batter")
  )
})
stats <- list(
  pitcher = map(per_season, "pitcher") |> list_rbind(),
  batter = map(per_season, "batter") |> list_rbind()
)

prior <- imap(stats, \(x, role) prior_characteristics(x, role, window = window, k = k))
arrow::write_parquet(prior$pitcher, file.path(out_dir, "pitcher_characteristics.parquet"))
arrow::write_parquet(prior$batter, file.path(out_dir, "batter_characteristics.parquet"))

# Summary ----------------------------------------------------------------------

cat("\nPlayer-seasons with characteristics (pitchers, batters):", nrow(prior$pitcher), ",", nrow(prior$batter), "\n")
cat("Share with no earlier history:\n")
imap(prior, \(x, role) tibble(role = role, share_no_history = round(mean(!x$has_history), 3))) |> list_rbind() |> print()

# How many of the 3-0 pitches have a pitcher and batter with history?
pitch_ids <- map(files, \(f) {
  p <- arrow::read_parquet(f, col_select = c("season", "pitcher", "batter", "count_pre"))
  filter(p, count_pre == "3-0")
}) |> list_rbind()
coverage <- pitch_ids |>
  filter(season >= 2017) |>
  left_join(select(prior$pitcher, pitcher, season, pitcher_history = has_history), by = c("pitcher", "season")) |>
  left_join(select(prior$batter, batter, season, batter_history = has_history), by = c("batter", "season"))
cat("\n3-0 pitches since 2017 where the pitcher / the batter has earlier history:",
    round(mean(coverage$pitcher_history), 3), "/", round(mean(coverage$batter_history), 3), "\n")

# Does the past predict the present? Correlation between a player's characteristic
# from earlier seasons and the same characteristic that season (raw), for players
# with at least 300 qualifying pitches that season.
stability <- function(role, names_) {
  now <- stats[[role]]
  map(names_, function(name) {
    n_col <- paste0(name, "_n")
    sum_col <- paste0(name, "_sum")
    cur <- now |> filter(.data[[n_col]] >= 300) |> transmute(player = .data[[role]], season, actual = .data[[sum_col]] / .data[[n_col]])
    prev <- prior[[role]] |> filter(has_history, n_prior >= 300) |> transmute(player = .data[[role]], season, earlier = .data[[name]])
    both <- inner_join(cur, prev, by = c("player", "season"))
    tibble(role = role, characteristic = name, players = nrow(both), correlation = round(cor(both$actual, both$earlier), 3))
  }) |> list_rbind()
}
cat("\nYear-to-year stability (earlier seasons vs. this season, players with 300+ pitches):\n")
bind_rows(
  stability("pitcher", characteristic_names("pitcher")),
  stability("batter", characteristic_names("batter"))
) |> print(n = Inf)

message("Saved pitcher_characteristics.parquet and batter_characteristics.parquet to ", out_dir)
