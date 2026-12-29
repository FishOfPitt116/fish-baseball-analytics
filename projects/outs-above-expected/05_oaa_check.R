# Step 5: does the coarse rating match Savant's Outs Above Average? Applies the pass
# rule in the README, written before any comparison was run.
# Writes output/oaa_check.csv (every correlation) and output/oaa_check_players.parquet
# (the joined ratings, for the charts).
#
# Details the rule leaves open, fixed here before the results were seen:
# - Centering: a rating minus opportunities x its position's average per
#   opportunity, within position and season. OAE uses all of our players; OAA all of
#   Savant's, with Savant's opportunity counts. This removes the position-level
#   offsets (center fielders above zero in OAA, middle infielders in OAE) without
#   penalizing players for playing more.
# - Naive baseline: outs minus opportunities x the position-season out rate per
#   opportunity, i.e. outs above an average fielder at the position, no model.
# - Sample: player-season-positions with 150+ Savant opportunities there.
# - Correlation: Pearson weighted by Savant opportunities (the rule), plus unweighted
#   Spearman. 90% intervals from 500 bootstrap draws of players (a player's seasons
#   are drawn together).

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
library(tidyverse)

out_dir <- file.path(rprojroot::find_package_root_file(), "projects", "outs-above-expected", "output")
need <- c(oae_ratings = "04_fielder_ratings.R", opportunities = "02_fielder_zones.R", out_probability = "03_out_model.R", balls_in_play = "01_balls_in_play.R")
for (f in names(need)) {
  if (!file.exists(file.path(out_dir, paste0(f, ".parquet")))) stop("Run ", need[[f]], " first.", call. = FALSE)
}

positions <- c("1B", "2B", "3B", "SS", "LF", "CF", "RF")
rule_positions <- c("2B", "3B", "SS", "LF", "CF", "RF")
min_opps <- 150
threshold <- 0.70

center <- function(value, opps, by) {
  rate <- tapply(value, by, sum) / tapply(opps, by, sum)
  value - opps * unname(rate[as.character(by)])
}

ratings <- arrow::read_parquet(file.path(out_dir, "oae_ratings.parquet")) |>
  mutate(
    cell = paste(season, position),
    naive = outs - opportunities * unname((tapply(outs, cell, sum) / tapply(opportunities, cell, sum))[cell]),
    c_coarse = center(oae_coarse, opportunities, cell),
    c_rich = center(oae_rich, opportunities, cell),
    c_baseline = center(oae_baseline, opportunities, cell)
  )

oaa <- oaa_leaderboard(2016:2025, position = positions, cols = c("season", "player_id", "position", "opportunities", "oaa")) |>
  rename(savant_opps = opportunities) |>
  mutate(cell = paste(season, position), c_oaa = center(oaa, savant_opps, cell))

joined <- inner_join(oaa, select(ratings, -cell), by = c("player_id" = "fielder_id", "season", "position"))
cat("Savant player-season-positions:", nrow(oaa), "; matched to our ratings:", nrow(joined),
  sprintf("(%.1f%%)", 100 * nrow(joined) / nrow(oaa)), "\n")
cat("With", min_opps, "+ Savant opportunities:", sum(joined$savant_opps >= min_opps), "\n")

wcor <- function(x, y, w) {
  w <- w / sum(w)
  mx <- sum(w * x)
  my <- sum(w * y)
  sum(w * (x - mx) * (y - my)) / sqrt(sum(w * (x - mx)^2) * sum(w * (y - my)^2))
}

ratings_cols <- c(coarse = "c_coarse", rich = "c_rich", naive = "naive", baseline_model = "c_baseline")

# Weighted correlation with a player-clustered bootstrap interval.
set.seed(20261230)
cor_table <- function(df, label) {
  map(split(df, df$position), function(d) {
    players <- unique(d$player_id)
    rows_by_player <- split(seq_len(nrow(d)), d$player_id)
    draws <- replicate(500, {
      pick <- unlist(rows_by_player[as.character(sample(players, replace = TRUE))], use.names = FALSE)
      sapply(ratings_cols, function(col) wcor(d[[col]][pick], d$c_oaa[pick], d$savant_opps[pick]))
    })
    map(names(ratings_cols), function(m) {
      col <- ratings_cols[[m]]
      tibble(
        sample = label, position = d$position[1], rating = m, n = nrow(d), players = length(players),
        r = wcor(d[[col]], d$c_oaa, d$savant_opps),
        r_lo = quantile(draws[m, ], 0.05), r_hi = quantile(draws[m, ], 0.95),
        spearman = cor(d[[col]], d$c_oaa, method = "spearman")
      )
    }) |> list_rbind()
  }) |> list_rbind()
}

main <- filter(joined, savant_opps >= min_opps)
results <- bind_rows(
  cor_table(main, "2016-2025"),
  cor_table(filter(main, season <= 2022), "2016-2022"),
  cor_table(filter(main, season >= 2023), "2023-2025")
)

# Reference: how well OAA agrees with itself from one season to the next (same player
# and position, both seasons 150+). A rating can't be expected to beat the noise.
yoy <- function(df, col) {
  a <- select(df, player_id, position, season, v = all_of(col))
  inner_join(a, mutate(a, season = season - 1L), by = c("player_id", "position", "season"), suffix = c("", "_next")) |>
    summarise(pairs = n(), r = cor(v, v_next), .by = position)
}
reference <- yoy(main, "c_oaa") |> rename(oaa_year_to_year = r) |>
  left_join(yoy(main, "c_coarse") |> select(position, coarse_year_to_year = r), by = "position")

# Sensitivity: 2016-2022 infielders with shifted plays left out of OAE.
balls <- arrow::read_parquet(file.path(out_dir, "balls_in_play.parquet"), col_select = c("game_pk", "at_bat_number", "pitch_number", "if_fielding_alignment"))
key <- c("game_pk", "at_bat_number", "pitch_number")
noshift <- arrow::read_parquet(file.path(out_dir, "opportunities.parquet")) |>
  filter(position %in% 3:6, season <= 2022) |>
  left_join(balls, by = key) |>
  filter(is.na(if_fielding_alignment) | if_fielding_alignment != "Infield shift") |>
  left_join(arrow::read_parquet(file.path(out_dir, "out_probability.parquet"), col_select = c(all_of(key), "p_coarse")), by = key) |>
  summarise(opportunities = sum(share), oae = sum(share * (out - p_coarse)), .by = c(fielder_id, season, position)) |>
  mutate(position = c(`3` = "1B", `4` = "2B", `5` = "3B", `6` = "SS")[as.character(position)], cell = paste(season, position),
    c_noshift = center(oae, opportunities, cell))
shift_check <- main |>
  filter(season <= 2022, position %in% c("1B", "2B", "3B", "SS")) |>
  inner_join(select(noshift, fielder_id, season, position, c_noshift), by = c("player_id" = "fielder_id", "season", "position")) |>
  summarise(n = n(), all_plays = wcor(c_coarse, c_oaa, savant_opps), no_shifted_plays = wcor(c_noshift, c_oaa, savant_opps), .by = position)

write_csv(results, file.path(out_dir, "oaa_check.csv"))
arrow::write_parquet(joined, file.path(out_dir, "oaa_check_players.parquet"))

show <- function(df) print(as.data.frame(mutate(df, across(where(is.double), ~ round(.x, 3)))), row.names = FALSE)

cat("\nWeighted correlation with centered OAA, 2016-2025, players with", min_opps, "+ opportunities (90% interval)\n")
results |>
  filter(sample == "2016-2025") |>
  mutate(value = sprintf("%.2f (%.2f-%.2f)", r, r_lo, r_hi)) |>
  select(position, n, rating, value) |>
  pivot_wider(names_from = rating, values_from = value) |>
  arrange(match(position, positions)) |>
  as.data.frame() |>
  print(row.names = FALSE)

cat("\nBy era, weighted correlation\n")
results |>
  filter(rating %in% c("coarse", "rich", "naive")) |>
  select(sample, position, rating, r) |>
  pivot_wider(names_from = c(rating, sample), values_from = r) |>
  arrange(match(position, positions)) |>
  show()

cat("\nSpearman (unweighted), 2016-2025\n")
results |>
  filter(sample == "2016-2025") |>
  select(position, rating, spearman) |>
  pivot_wider(names_from = rating, values_from = spearman) |>
  arrange(match(position, positions)) |>
  show()

cat("\nReference: year-to-year correlation of centered OAA, and of coarse OAE (consecutive seasons, both 150+)\n")
show(arrange(reference, match(position, positions)))

cat("\nShift sensitivity, infield 2016-2022: coarse OAE with all plays against with shifted plays left out\n")
show(arrange(shift_check, match(position, positions)))

verdict <- results |>
  filter(sample == "2016-2025", position %in% rule_positions) |>
  select(position, rating, r) |>
  pivot_wider(names_from = rating, values_from = r) |>
  mutate(at_least_0.70 = coarse >= threshold, beats_naive = coarse > naive, passes = at_least_0.70 & beats_naive) |>
  arrange(match(position, positions))
cat("\nPass rule: coarse r >= 0.70 and above the naive baseline at each of 2B, 3B, SS, LF, CF, RF\n")
show(select(verdict, position, coarse, naive, at_least_0.70, beats_naive, passes))
cat("\nVerdict:", if (all(verdict$passes)) "PASS" else paste0("FAIL (", sum(verdict$passes), " of ", nrow(verdict), " positions pass: ",
  paste(verdict$position[verdict$passes], collapse = ", "), ")"), "\n")
