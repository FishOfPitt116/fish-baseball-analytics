# 3-0 count decisions, step 16: traits for the swing model.
#
# Batters: contact rate, expected wOBA, home run rate and hard hit rate on balls
# in play. Pitchers: whiff rate and the same three, allowed. As in step 6, a
# season's values come only from the player's three earlier seasons, shrunk
# toward the league. They're kept apart from step 6's, so the zone model doesn't
# change.
#
# Run from anywhere in the repo, after step 5:
#   Rscript projects/3-0-count-decisions/16_swing_traits.R
# Writes to output/ (git-ignored; rerun to recreate).

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
suppressMessages(library(tidyverse))

out_dir <- rprojroot::find_package_root_file("projects", "3-0-count-decisions", "output")
pitch_dir <- file.path(out_dir, "all_pitches")
if (!dir.exists(pitch_dir)) stop("Run step 05 first: ", pitch_dir, " is missing.", call. = FALSE)

pitches <- arrow::open_dataset(pitch_dir) |>
  select(season, batter, pitcher, description, events, swing, launch_speed, estimated_woba_using_speedangle) |>
  collect()

min_pitches <- 300
for (role in c("batter", "pitcher")) {
  traits <- swing_characteristics(role)
  stats <- player_season_stats(pitches, role, traits = traits)
  prior <- prior_characteristics(stats, role, traits = traits)
  arrow::write_parquet(prior, file.path(out_dir, paste0(role, "_swing_traits.parquet")))

  # How well the earlier seasons predict the same season, players with enough pitches.
  same <- bind_cols(
    stats[c(role, "season", "pitches")],
    map(set_names(names(traits)), \(n) stats[[paste0(n, "_sum")]] / stats[[paste0(n, "_n")]]) |> as_tibble()
  )
  both <- inner_join(prior, same, by = c(role, "season"), suffix = c("", "_now")) |>
    filter(pitches >= min_pitches, has_history)
  cat("\n", role, "s: ", nrow(prior), " player-seasons, ", sprintf("%.0f%%", 100 * mean(prior$has_history)),
      " with history. Earlier seasons against the same season (", min_pitches, "+ pitches):\n", sep = "")
  for (name in names(traits)) {
    cat(sprintf("  %-16s %.2f\n", name, cor(both[[name]], both[[paste0(name, "_now")]], use = "complete.obs")))
  }
}
message("Saved batter_swing_traits.parquet and pitcher_swing_traits.parquet to ", out_dir)
