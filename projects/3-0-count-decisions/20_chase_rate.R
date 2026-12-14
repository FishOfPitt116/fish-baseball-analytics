# 3-0 count decisions, step 20: how often each batter might chase with a green light.
#
# q can't be measured on 3-0: most batters are told to take. Instead, how much
# more or less than the league a batter chases is measured in other counts, each
# weighted, and the level is set separately. The weights are the ones that best
# predict a batter's chase rate the next season on 2-0 and 3-1, the other counts
# where they're well ahead.
#
# For each season 2021-2025 the weights are chosen on earlier seasons only. 3-0
# is used only as a check on the ordering.
#
# Run from anywhere in the repo, after step 5:
#   Rscript projects/3-0-count-decisions/20_chase_rate.R
# Writes to output/ (git-ignored; rerun to recreate).

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
suppressMessages(library(tidyverse))

out_dir <- rprojroot::find_package_root_file("projects", "3-0-count-decisions", "output")
pitch_dir <- file.path(out_dir, "all_pitches")
if (!dir.exists(pitch_dir)) stop("Run step 05 first: ", pitch_dir, " is missing.", call. = FALSE)

groups <- list(
  hitter = c("3-1", "2-0"), earlier = c("2-1", "1-0", "0-0"), full = "3-2",
  other = c("0-1", "0-2", "1-1", "1-2", "2-2")
)
group_of <- setNames(rep(names(groups), lengths(groups)), unlist(groups))
test_seasons <- 2021:2025

balls <- arrow::open_dataset(pitch_dir) |>
  filter(!in_strike_zone) |>
  select(season, batter, count_pre, swing) |>
  collect() |>
  filter(!is.na(swing))

# Expected chases: the league's rate in that count and season.
by_count <- balls |>
  summarise(balls = n(), chases = sum(swing), .by = c(batter, season, count_pre)) |>
  mutate(rate = sum(chases) / sum(balls), .by = c(season, count_pre)) |>
  mutate(expected = balls * rate)
stats <- by_count |>
  filter(count_pre %in% names(group_of)) |>
  mutate(group = unname(group_of[count_pre])) |>
  summarise(across(c(balls, chases, expected), sum), .by = c(batter, season, group))

# What is predicted: chasing on 2-0 and 3-1, at the previous season's level.
target <- stats |> filter(group == "hitter") |> select(batter, season, balls, chases)
level <- function(s) with(filter(stats, group == "hitter", season == s - 1), sum(chases) / sum(balls))

grid <- expand.grid(
  earlier = c(0, 0.1, 0.3, 1), full = c(0, 0.1, 0.3, 1), other = c(0, 0.1, 0.3, 1),
  k = c(5, 10, 20, 40)
)
weights_of <- function(row) c(hitter = 1, unlist(row[c("earlier", "full", "other")]))
# Log loss of each target batter's balls in a season, under one setting.
season_loss <- function(s, weights, k) {
  r <- chase_ratio(stats, s, weights, k)
  t <- filter(target, season == s)
  ratio <- coalesce(r$ratio[match(t$batter, r$batter)], 1)
  q <- pmin(pmax(level(s) * ratio, 1e-4), 1 - 1e-4)
  tibble(batter = t$batter, season = s, balls = t$balls, q = q,
         loss = -(t$chases * log(q) + (t$balls - t$chases) * log(1 - q)))
}

# Total loss by season for every setting, once.
seasons <- 2017:max(test_seasons)
totals <- vapply(seq_len(nrow(grid)), function(i) {
  vapply(seasons, function(s) sum(season_loss(s, weights_of(grid[i, ]), grid$k[i])$loss), numeric(1))
}, numeric(length(seasons)))

versions <- list(
  "2-0 and 3-1 only" = which(grid$earlier == 0 & grid$full == 0 & grid$other == 0),
  "plus earlier counts" = which(grid$full == 0 & grid$other == 0),
  "plus full count" = which(grid$earlier == 0 & grid$other == 0),
  "plus other counts" = which(grid$earlier == 0 & grid$full == 0),
  "learned" = seq_len(nrow(grid))
)
rolling <- map(test_seasons, function(s) {
  map(names(versions), function(v) {
    rows <- versions[[v]]
    i <- rows[which.min(colSums(totals[seasons < s, rows, drop = FALSE]))]
    season_loss(s, weights_of(grid[i, ]), grid$k[i]) |> mutate(version = v, setting = i)
  }) |> list_rbind()
}) |> list_rbind()

league <- map(test_seasons, function(s) {
  t <- filter(target, season == s)
  q <- level(s)
  t |> mutate(loss = -(chases * log(q) + (balls - chases) * log(1 - q)), version = "league average")
}) |> list_rbind()

n_balls <- sum(league$balls)
plain <- filter(rolling, version == "2-0 and 3-1 only") |> arrange(season, batter)
scores <- map(names(versions), function(v) {
  rows <- filter(rolling, version == v) |> arrange(season, batter)
  base <- arrange(league, season, batter)
  # Per batter-season differences, resampling batters, per ball.
  d <- cluster_bootstrap_diff(base$loss, rows$loss, rows$batter, n_boot = 2000, seed = 1)
  against <- cluster_bootstrap_diff(plain$loss, rows$loss, rows$batter, n_boot = 2000, seed = 1)
  per_ball <- nrow(rows) / n_balls
  tibble(
    version = v, gain = d$estimate * per_ball, low = d$low * per_ball, high = d$high * per_ball,
    over_plain = against$estimate * per_ball, plain_low = against$low * per_ball, plain_high = against$high * per_ball
  )
}) |> list_rbind()
write_csv(scores, file.path(out_dir, "chase_rate_scores.csv"))
cat("Predicting next season's chase rate on 2-0 and 3-1 (", n_balls, " balls, 2021-2025).\n", sep = "")
cat("Log loss gain per ball over the league average, and over using 2-0 and 3-1 alone:\n")
print(as.data.frame(mutate(scores, across(where(is.double), \(x) signif(x, 2)))), row.names = FALSE)

# The setting to use from here: best over every season.
best <- which.min(colSums(totals))
chosen <- grid[best, ]
cat("\nChosen weights (2-0 and 3-1 count 1):\n")
print(chosen, row.names = FALSE)

# Each batter's ratio for every season that has history, and the two levels.
ratios <- map(seasons, function(s) chase_ratio(stats, s, weights_of(chosen), chosen$k) |> mutate(season = s)) |>
  list_rbind()
hitter_level <- level(max(seasons) + 1)
three_oh_level <- with(filter(by_count, count_pre == "3-0"), sum(chases) / sum(balls))
ratios <- mutate(ratios, q_free = pmin(ratio * hitter_level, 1), q_observed_3_0 = pmin(ratio * three_oh_level, 1))
arrow::write_parquet(ratios, file.path(out_dir, "batter_chase_rates.parquet"))

recent <- filter(ratios, season == max(seasons))
cat("\n", max(seasons), " batters: chase rate if swinging as on 2-0 and 3-1, percentiles:\n", sep = "")
print(round(quantile(recent$q_free, c(0.05, 0.25, 0.5, 0.75, 0.95)), 3))
cat("League level on 2-0 and 3-1:", sprintf("%.1f%%", 100 * hitter_level),
    " on 3-0:", sprintf("%.1f%%", 100 * three_oh_level), "\n")
cat("Share below 15% (step 14's break-even):", sprintf("%.0f%%", 100 * mean(recent$q_free < 0.15)), "\n")

# Does the ordering hold on 3-0? Fifths of batters by their ratio.
cat("\nBalls thrown on 3-0, by fifth of the batter's chase ratio:\n")
filter(balls, count_pre == "3-0") |>
  inner_join(ratios, by = c("batter", "season")) |>
  mutate(fifth = ntile(ratio, 5)) |>
  summarise(balls = n(), ratio = mean(ratio), chased_on_3_0 = mean(swing), .by = fifth) |>
  arrange(fifth) |>
  mutate(across(c(ratio, chased_on_3_0), \(x) round(x, 3))) |>
  print()
message("Saved batter_chase_rates.parquet and chase_rate_scores.csv to ", out_dir)
