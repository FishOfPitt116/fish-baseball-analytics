# 3-0 count decisions, step 23: does the hitter adjustment to S work?
#
# Scores step 22's held-out predictions against the league baseline (the same
# count's league result rates, priced by state), on the pass rule in the README.
# The target is a swing's expected value, `value_expected` (step 21). Three test
# sets, each cut into tenths of hitter quality: 2-0 and 3-1 swings, pitchers'
# swings, 3-0 swings (pooled over seasons). Every interval resamples batters.
#
# Run from anywhere in the repo, after step 22:
#   Rscript projects/3-0-count-decisions/23_swing_adjustment_tests.R
# Writes to output/ (git-ignored; rerun to recreate).

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
suppressMessages(library(tidyverse))

out_dir <- rprojroot::find_package_root_file("projects", "3-0-count-decisions", "output")
need <- c("swing_adjustment_predictions.parquet", "swing_adjustment_permuted.csv")
missing <- need[!file.exists(file.path(out_dir, need))]
if (length(missing) > 0) stop("Missing ", paste(missing, collapse = ", "), " in output/. Run step 22 first.", call. = FALSE)

p <- arrow::read_parquet(file.path(out_dir, "swing_adjustment_predictions.parquet"))
permuted <- read_csv(file.path(out_dir, "swing_adjustment_permuted.csv"), show_col_types = FALSE)
n_boot <- 500

sets <- list(
  "2-0 and 3-1 swings" = filter(p, count_pre %in% c("2-0", "3-1")),
  "Pitchers' swings" = filter(p, pitcher_batting),
  "3-0 swings" = filter(p, count_pre == "3-0")
)

# One row of results for a group of swings. Positive improvement: adjusted is closer.
compare <- function(d) {
  gap_pred <- d$s_adjusted - d$s_league
  gap_real <- d$value_expected - d$s_league
  se_league <- (d$value_expected - d$s_league)^2
  se_adjusted <- (d$value_expected - d$s_adjusted)^2
  gap_fit <- cluster_bootstrap_diff(d$value_expected, d$s_league, d$batter, n_boot, seed = 1)
  imp_fit <- cluster_bootstrap_diff(se_league, se_adjusted, d$batter, n_boot, seed = 1)
  loss_fit <- cluster_bootstrap_diff(d$loss_league, d$loss_adjusted, d$batter, n_boot, seed = 1)
  slope_fit <- cluster_bootstrap_slope(gap_pred, gap_real, d$batter, n_boot, seed = 1)
  tibble(
    swings = nrow(d), batters = n_distinct(d$batter), quality = mean(d$quality),
    predicted_gap = mean(gap_pred), actual_gap = gap_fit$estimate, actual_low = gap_fit$low, actual_high = gap_fit$high,
    actual_gap_raw = mean(d$value - d$s_league),
    improvement = imp_fit$estimate, improvement_low = imp_fit$low, improvement_high = imp_fit$high,
    logloss_gain = loss_fit$estimate, logloss_low = loss_fit$low, logloss_high = loss_fit$high,
    slope = slope_fit$estimate, slope_low = slope_fit$low, slope_high = slope_fit$high
  )
}

tenths <- imap(sets, function(d, name) {
  d <- mutate(d, tenth = ntile(quality, 10))
  d |> group_split(tenth) |> map(\(g) bind_cols(tibble(set = name, tenth = g$tenth[1]), compare(g))) |> bind_rows()
}) |> bind_rows()
write_csv(tenths, file.path(out_dir, "swing_adjustment_tenths.csv"))

scores <- imap(sets, function(d, name) {
  d <- mutate(d, tenth = ntile(quality, 10))
  groups <- list(all = d, bottom = filter(d, tenth == 1), middle = filter(d, tenth %in% 2:9), top = filter(d, tenth == 10))
  imap(groups, \(g, group) bind_cols(tibble(set = name, group = group), compare(g))) |> bind_rows()
}) |> bind_rows()
write_csv(scores, file.path(out_dir, "swing_adjustment_scores.csv"))

show <- function(x) mutate(x, across(where(is.double), \(v) round(v, 4)))
cat("\nStandard error of one swing's value, runs:", round(sd(sets[[3]]$value_expected), 3), "\n")
for (name in names(sets)) {
  cat("\n", name, ", by tenth of hitter quality (gaps are against the league baseline, runs a swing):\n", sep = "")
  tenths |>
    filter(set == name) |>
    transmute(tenth, swings, quality = round(quality, 4), predicted_gap = round(predicted_gap, 4),
              actual = sprintf("%.4f (%.4f, %.4f)", actual_gap, actual_low, actual_high),
              improvement = sprintf("%.5f (%.5f, %.5f)", improvement, improvement_low, improvement_high)) |>
    print(n = 10)
}
cat("\nGroups:\n")
scores |>
  transmute(set, group, swings, predicted_gap = round(predicted_gap, 4), actual_gap = round(actual_gap, 4),
            improvement = sprintf("%.5f (%.5f, %.5f)", improvement, improvement_low, improvement_high),
            logloss_gain = sprintf("%.5f (%.5f, %.5f)", logloss_gain, logloss_low, logloss_high),
            slope = sprintf("%.2f (%.2f, %.2f)", slope, slope_low, slope_high)) |>
  print(n = 20, width = Inf)

# The rule.
a <- filter(tenths, set == "2-0 and 3-1 swings")
pit <- filter(scores, set == "Pitchers' swings", group == "all")
z <- filter(tenths, set == "3-0 swings")
z3 <- filter(scores, set == "3-0 swings", group == "all")
regular <- p |> filter(!pitcher_batting)
q05 <- quantile(regular$quality, 0.05)
by_batter_season <- p |> summarise(quality = mean(quality), swings = n(), .by = c(batter, season)) |> filter(swings >= 50)
recent <- filter(by_batter_season, season >= 2022)
rank_of <- function(id) {
  mean_q <- mean(recent$quality[recent$batter == id])
  mean(recent$quality <= mean_q)
}
both <- inner_join(by_batter_season, mutate(by_batter_season, season = season - 1), by = c("batter", "season"), suffix = c("", "_next"))
spread_by_season <- permuted

checks <- tribble(
  ~rule, ~check, ~value, ~passed,
  "1", "bottom tenth beats league, 2-0 and 3-1 (interval low > 0)", a$improvement_low[a$tenth == 1], a$improvement_low[a$tenth == 1] > 0,
  "1", "top tenth beats league, 2-0 and 3-1 (interval low > 0)", a$improvement_low[a$tenth == 10], a$improvement_low[a$tenth == 10] > 0,
  "1", "pitchers' swings beat league (interval low > 0)", pit$improvement_low, pit$improvement_low > 0,
  "2", "no middle tenth clearly worse (highest upper bound of the worst)", max(a$improvement_high[a$tenth %in% 2:9][which.min(a$improvement_high[a$tenth %in% 2:9])]), all(a$improvement_high[a$tenth %in% 2:9] >= 0),
  "3", "3-0 tenths: predicted gap inside the actual gap's interval (tenths that are)", sum(z$predicted_gap >= z$actual_low & z$predicted_gap <= z$actual_high), all(z$predicted_gap >= z$actual_low & z$predicted_gap <= z$actual_high),
  "3", "3-0 calibration slope's interval includes 1", z3$slope, z3$slope_low <= 1 & z3$slope_high >= 1,
  "4", "S rises across tenths (2-0 and 3-1)", sum(diff(a$predicted_gap) > 0), all(diff(a$predicted_gap) > 0),
  "4", "pitchers' median score below the others' 5th percentile", median(p$quality[p$pitcher_batting]), median(p$quality[p$pitcher_batting]) < q05,
  "4", "Ohtani in the top fifth, 2022 to 2025", rank_of(660271), rank_of(660271) >= 0.8,
  "4", "Soto in the top fifth, 2022 to 2025", rank_of(665742), rank_of(665742) >= 0.8,
  "4", "Judge in the top fifth, 2022 to 2025", rank_of(592450), rank_of(592450) >= 0.8,
  "4", "adjustment spread similar by season (largest / smallest <= 1.25)", max(spread_by_season$sd_real) / min(spread_by_season$sd_real), max(spread_by_season$sd_real) / min(spread_by_season$sd_real) <= 1.25,
  "4", "next-season score correlation >= 0.7", cor(both$quality, both$quality_next), cor(both$quality, both$quality_next) >= 0.7,
  "4", "shuffled spread <= 30% of real, worst season", max(spread_by_season$sd_shuffled / spread_by_season$sd_real), all(spread_by_season$sd_shuffled / spread_by_season$sd_real <= 0.3)
)
write_csv(checks, file.path(out_dir, "swing_adjustment_checks.csv"))
cat("\nThe pass rule:\n")
checks |> mutate(value = round(value, 4), passed = if_else(passed, "PASS", "FAIL")) |> print(n = 20, width = Inf)
cat("\nVerdict:", if (all(checks$passed)) "all checks pass" else paste(sum(!checks$passed), "check(s) fail"), "\n")
message("Saved swing_adjustment_tenths.csv, swing_adjustment_scores.csv and swing_adjustment_checks.csv to ", out_dir)
