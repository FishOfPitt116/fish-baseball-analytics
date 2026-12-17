# 3-0 count decisions, step 21: swings at strikes in every count, and a quality
# score for every hitter.
#
# Step 13 kept seven counts. This keeps swings at strikes from all twelve, with
# the batter's traits (step 14, from earlier seasons only), the result and what
# the result is worth on 3-0 in its state (step 13's prices).
#
# For scoring later it also keeps `value_expected`: a ball in play's worth from
# its expected wOBA (exit velocity and launch angle) rather than what happened,
# a less noisy target. A foul or miss is worth the same either way.
#
# Pitchers batting are flagged: fewer than 150 plate appearances in a season by
# someone who threw 100 or more pitches that season. (Two-way players like Ohtani
# bat far more than that.)
#
# Whoever pitched and never had a full season of plate appearances in the three
# seasons before (`b_was_pitcher`) is also an input, because most pitchers have
# almost no earlier swings for their traits to be measured on.
#
# The score (see hitter_quality()) is fitted here on every season, to describe
# the spread; step 22 refits it on earlier seasons only, for the tests.
#
# Run from anywhere in the repo, after steps 6, 13 and 14:
#   Rscript projects/3-0-count-decisions/21_hitter_quality.R
# Writes to output/ (git-ignored; rerun to recreate).

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
suppressMessages(library(tidyverse))

out_dir <- rprojroot::find_package_root_file("projects", "3-0-count-decisions", "output")
need <- c("all_pitches", "swing_result_values.csv", "batter_swing_traits.parquet")
missing <- need[!file.exists(file.path(out_dir, need))]
if (length(missing) > 0) stop("Missing ", paste(missing, collapse = ", "), " in output/. Run steps 06, 13 and 14 first.", call. = FALSE)

pitches <- arrow::open_dataset(file.path(out_dir, "all_pitches")) |>
  select(
    season, game_pk, at_bat_number, pitch_number, batter, pitcher, count_pre, state_pre, in_strike_zone,
    description, events, estimated_woba_using_speedangle
  ) |>
  collect()

# Who is a pitcher batting, by season.
plate_appearances <- pitches |> distinct(season, game_pk, at_bat_number, batter) |> count(season, batter, name = "pa")
thrown <- count(pitches, season, batter = pitcher, name = "thrown")
season_roles <- full_join(plate_appearances, thrown, by = c("season", "batter")) |>
  mutate(pa = coalesce(pa, 0L), thrown = coalesce(thrown, 0L))
pitcher_batting <- season_roles |>
  mutate(pitcher_batting = pa < 150 & thrown >= 100) |>
  select(season, batter, pitcher_batting)
# From the three seasons before: threw 100+ pitches, and no season of 150+ plate appearances.
was_pitcher <- map(2017:2025, function(s) {
  season_roles |>
    filter(season >= s - 3, season < s) |>
    summarise(was = sum(thrown) >= 100 & max(pa) < 150, .by = batter) |>
    filter(was) |>
    transmute(season = s, batter, b_was_pitcher = 1)
}) |> bind_rows()

swings <- pitches |>
  mutate(result = swing_result(description, events)) |>
  filter(!is.na(result), in_strike_zone %in% TRUE) |>
  select(-in_strike_zone, -description, -events)
rm(pitches)

prices <- read_csv(file.path(out_dir, "swing_result_values.csv"), show_col_types = FALSE)
swings <- swings |>
  mutate(result_name = as.character(result)) |>
  left_join(select(prices, state_pre = state, result_name = result, value), by = c("state_pre", "result_name")) |>
  select(-result_name)
stopifnot(!anyNA(swings$value))

# Expected value of a ball in play from its expected wOBA, state by state.
in_play <- !swings$result %in% "foul_or_miss" & !is.na(swings$estimated_woba_using_speedangle)
fit <- lm(value ~ 0 + state_pre + state_pre:estimated_woba_using_speedangle, data = swings[in_play, ])
swings$value_expected <- swings$value
swings$value_expected[in_play] <- predict(fit, swings[in_play, ])

traits <- arrow::read_parquet(file.path(out_dir, "batter_swing_traits.parquet"))
b_names <- names(swing_characteristics("batter"))
at <- match(paste(swings$batter, swings$season), paste(traits$batter, traits$season))
average <- map(set_names(b_names), \(n) tapply(traits[[n]], traits$season, mean))
for (n in b_names) {
  value <- traits[[n]][at]
  value[is.na(at)] <- average[[n]][as.character(swings$season[is.na(at)])]
  swings[[paste0("b_", n)]] <- as.numeric(value)
}
swings <- swings |>
  left_join(pitcher_batting, by = c("season", "batter")) |>
  left_join(was_pitcher, by = c("season", "batter")) |>
  mutate(pitcher_batting = coalesce(pitcher_batting, FALSE), b_was_pitcher = coalesce(b_was_pitcher, 0)) |>
  select(-estimated_woba_using_speedangle)
# 2016 has no earlier seasons, so no traits.
swings <- filter(swings, season >= 2017)
arrow::write_parquet(swings, file.path(out_dir, "swings_all_counts.parquet"))

cat("Swings at strikes, 2017-2025:", format(nrow(swings), big.mark = ","), "\n")
cat("  by hitters who used to be pitchers:", sum(swings$b_was_pitcher == 1), "\n")
cat("  3-0:", sum(swings$count_pre == "3-0"), " 2-0 and 3-1:", sum(swings$count_pre %in% c("2-0", "3-1")),
    " by pitchers batting:", sum(swings$pitcher_batting), "(3-0:", sum(swings$pitcher_batting & swings$count_pre == "3-0"), ")\n")

ref_value <- map_dbl(set_names(swing_results), \(r) {
  p <- prices[prices$result == r, ]
  mean(p$value[match(swings$state_pre, p$state)])
})
model <- fit_hitter_quality(swings, ref_value)
swings$quality <- hitter_quality(model, swings)

scores <- swings |>
  summarise(quality = first(quality), swings = n(), pitcher_batting = first(pitcher_batting), .by = c(batter, season))
arrow::write_parquet(scores, file.path(out_dir, "hitter_quality.parquet"))

cat("\nQuality score (runs a swing at a strike gains on 3-0 at league prices), batter-seasons with 50+ swings:\n")
regulars <- filter(scores, swings >= 50)
print(round(c(quantile(regulars$quality, c(0.01, 0.1, 0.5, 0.9, 0.99)), sd = sd(regulars$quality)), 4))
cat("\nPitchers batting:", round(mean(scores$quality[scores$pitcher_batting]), 4),
    " everyone else:", round(mean(scores$quality[!scores$pitcher_batting]), 4), "\n")
cat("Pitchers' best batter-season:", round(max(scores$quality[scores$pitcher_batting]), 4),
    " regulars' 1st percentile:", round(quantile(regulars$quality[!regulars$pitcher_batting], 0.01), 4), "\n")

known <- c(Ohtani = 660271, Soto = 665742, Judge = 592450, Trout = 545361, Skenes = 694973, Rogers = 669432)
cat("\nKnown players, score by season (percent rank among batter-seasons):\n")
scores |>
  filter(batter %in% known) |>
  mutate(player = names(known)[match(batter, known)], rank = round(100 * ecdf(regulars$quality)(quality))) |>
  select(player, season, quality, rank) |>
  arrange(player, season) |>
  mutate(quality = round(quality, 4)) |>
  print(n = 60)

both <- inner_join(
  select(regulars, batter, season, quality), mutate(select(regulars, batter, season, next_quality = quality), season = season - 1),
  by = c("batter", "season")
)
cat("\nA hitter's score against the next season's: correlation", round(cor(both$quality, both$next_quality), 2),
    "(", nrow(both), "batter-seasons )\n")
message("Saved swings_all_counts.parquet and hitter_quality.parquet to ", out_dir)
