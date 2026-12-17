# 3-0 count decisions, step 22: held-out predictions of a swing's value, with and
# without a hitter adjustment.
#
# For each test season 2018-2025, everything is fitted on the seasons before it
# (2017 on), then every swing at a strike in the test season, in every count, is
# predicted two ways:
#   - the league: that count's result rates, priced by the swing's base-out state;
#   - adjusted: the same rates moved by the hitter's quality (see
#     fit_swing_adjustment()), priced the same way.
# Prices are step 13's: a result's worth on a 3-0 pitch in that state, so every
# count is judged on one scale. The league baseline uses each count's own rates,
# so the comparison is about the hitter, not the count.
#
# Also written: how much the adjustment moves S when the hitters are shuffled
# (the quality scores permuted among batter-seasons in the training swings, then
# refit). It should collapse to about zero.
#
# Run from anywhere in the repo, after steps 13 and 21:
#   Rscript projects/3-0-count-decisions/22_swing_adjustment.R
# Writes to output/ (git-ignored; rerun to recreate).

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
suppressMessages(library(tidyverse))

out_dir <- rprojroot::find_package_root_file("projects", "3-0-count-decisions", "output")
need <- c("swings_all_counts.parquet", "swing_result_values.csv")
missing <- need[!file.exists(file.path(out_dir, need))]
if (length(missing) > 0) stop("Missing ", paste(missing, collapse = ", "), " in output/. Run steps 13 and 21 first.", call. = FALSE)

swings <- arrow::read_parquet(file.path(out_dir, "swings_all_counts.parquet"))
prices <- read_csv(file.path(out_dir, "swing_result_values.csv"), show_col_types = FALSE)
swings$result <- factor(as.character(swings$result), levels = swing_results)

set.seed(116)
test_seasons <- 2018:2025
spread <- function(chances, state, baseline) sd(adjusted_S(chances, state, prices) - baseline)

rows <- list()
permuted <- list()
for (test_season in test_seasons) {
  started <- Sys.time()
  train <- filter(swings, season < test_season)
  test <- filter(swings, season == test_season)

  ref_value <- map_dbl(set_names(swing_results), \(r) {
    p <- prices[prices$result == r, ]
    mean(p$value[match(train$state_pre, p$state)])
  })
  quality_model <- fit_hitter_quality(train, ref_value)
  train$quality <- hitter_quality(quality_model, train)
  test$quality <- hitter_quality(quality_model, test)

  adjustment <- fit_swing_adjustment(train, train$quality)

  adjusted <- league <- numeric(nrow(test))
  loss_adjusted <- loss_league <- numeric(nrow(test))
  for (count in unique(test$count_pre)) {
    at <- which(test$count_pre == count)
    chances <- predict_swing_adjustment(adjustment, test$quality[at], count)
    base <- matrix(adjustment$league[[count]], length(at), length(swing_results), byrow = TRUE, dimnames = list(NULL, swing_results))
    adjusted[at] <- adjusted_S(chances, test$state_pre[at], prices)
    league[at] <- adjusted_S(base, test$state_pre[at], prices)
    actual <- cbind(seq_along(at), as.integer(test$result[at]))
    loss_adjusted[at] <- -log(pmax(chances[actual], 1e-9))
    loss_league[at] <- -log(pmax(base[actual], 1e-9))
  }
  rows[[length(rows) + 1]] <- test |>
    mutate(s_adjusted = adjusted, s_league = league, loss_adjusted = loss_adjusted, loss_league = loss_league) |>
    select(
      season, game_pk, at_bat_number, pitch_number, batter, count_pre, state_pre, pitcher_batting, result, value,
      value_expected, quality, s_league, s_adjusted, loss_league, loss_adjusted
    )

  # Shuffle who is who in the training swings, refit, and see what is left.
  key <- paste(train$batter, train$season)
  shuffled <- train
  q_by_key <- tapply(train$quality, key, \(x) x[1])
  q_by_key <- setNames(sample(unname(q_by_key)), names(q_by_key))
  shuffled$quality <- unname(q_by_key[key])
  null_fit <- fit_swing_adjustment(shuffled, shuffled$quality)
  at3 <- which(test$count_pre == "3-0")
  null_at <- if (length(at3) > 0) at3 else seq_len(nrow(test))
  q <- test$quality[null_at]
  base3 <- matrix(adjustment$league[["3-0"]], length(q), 5, byrow = TRUE)
  permuted[[length(permuted) + 1]] <- tibble(
    season = test_season,
    sd_real = spread(predict_swing_adjustment(adjustment, q, "3-0"), test$state_pre[null_at], adjusted_S(base3, test$state_pre[null_at], prices)),
    sd_shuffled = spread(predict_swing_adjustment(null_fit, q, "3-0"), test$state_pre[null_at], adjusted_S(base3, test$state_pre[null_at], prices))
  )
  message(test_season, ": ", format(nrow(test), big.mark = ","), " swings, ", round(as.numeric(difftime(Sys.time(), started, units = "mins")), 1), " min")
}

predictions <- bind_rows(rows)
arrow::write_parquet(predictions, file.path(out_dir, "swing_adjustment_predictions.parquet"))
write_csv(bind_rows(permuted), file.path(out_dir, "swing_adjustment_permuted.csv"))

cat("\nSpread (standard deviation) of the adjustment to S on 3-0 swings, runs; real fit against hitters shuffled:\n")
print(bind_rows(permuted) |> mutate(across(c(sd_real, sd_shuffled), \(x) round(x, 4))))
cat("\nAverage adjustment, runs a swing, by quality band of the hitter (all test swings):\n")
predictions |>
  mutate(band = cut(quality, quantile(quality, c(0, 0.1, 0.5, 0.9, 1)), include.lowest = TRUE, labels = c("bottom 10%", "10-50%", "50-90%", "top 10%"))) |>
  summarise(adjustment = round(mean(s_adjusted - s_league), 4), swings = n(), .by = band) |>
  arrange(band) |>
  print()
message("Saved swing_adjustment_predictions.parquet and swing_adjustment_permuted.csv to ", out_dir)
