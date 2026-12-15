# 3-0 count decisions, step 19: a chase rate for every batter.
#
# The chance a batter swings at a pitch outside the zone, on the premise that a
# 3-0 green light looks like batting at 2-0 or 3-1. For each season 2021-2025,
# fit on the seasons before it and score that season's 2-0 and 3-1 balls,
# against:
#   league      the previous season's chase rate in that count
#   step 18     that rate times the batter's chase ratio
# The model is used only if it clearly beats step 18. Either way, every 2025
# batter gets a rate at 2-0 and at 3-1, averaged over the same sample of 2025
# 3-0 pitchers and situations, so batters compare.
#
# Run from anywhere in the repo, after steps 6, 7 and 18:
#   Rscript projects/3-0-count-decisions/19_chase_model.R
# Writes to output/ (git-ignored; rerun to recreate).

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
suppressMessages(library(tidyverse))

out_dir <- rprojroot::find_package_root_file("projects", "3-0-count-decisions", "output")
need <- c("all_pitches", "batter_characteristics.parquet", "pitcher_characteristics.parquet", "batter_chase_rates.parquet")
missing <- need[!file.exists(file.path(out_dir, need))]
if (length(missing) > 0) {
  stop("Missing ", paste(missing, collapse = ", "), " in output/. Run steps 06, 07 and 18 first.", call. = FALSE)
}

first_season <- 2017
test_seasons <- 2021:2025
target_counts <- c("2-0", "3-1")
lambdas <- exp(seq(log(0.01), log(1e-5), length.out = 8))
grid <- expand.grid(earlier = c(0, 0.1, 1), full = c(0, 0.1, 1), other = c(0, 0.1, 1))
cores <- min(4, max(1, parallel::detectCores() - 2))  # each holds millions of pitches

read <- function(name) arrow::read_parquet(file.path(out_dir, name))
ratios <- read("batter_chase_rates.parquet")
batter_chars <- read("batter_characteristics.parquet")
pitcher_chars <- read("pitcher_characteristics.parquet")
all_pitches <- arrow::open_dataset(file.path(out_dir, "all_pitches"))
cols <- c(
  "season", "game_pk", "at_bat_number", "pitch_number", "batter", "pitcher", "count_pre", "stand", "p_throws",
  "outs_pre", "bases_pre", "inning", "score_margin", "n_thruorder_pitcher", "pitcher_home"
)
balls <- all_pitches |>
  filter(season >= first_season, !in_strike_zone, count_pre != "3-0") |>
  select(all_of(cols), swing) |>
  collect() |>
  filter(!is.na(swing)) |>
  arrange(game_pk, at_bat_number, pitch_number) |>
  chase_model_data(ratios, batter_chars, pitcher_chars)
message("Balls to learn from: ", nrow(balls))

# The league's chase rate by count in the season before.
league_rate <- balls |>
  filter(count_pre %in% target_counts) |>
  summarise(rate = mean(swing), .by = c(season, count_pre)) |>
  mutate(season = season + 1L)

# 1. Rolling test --------------------------------------------------------------------

rolling <- map(test_seasons, function(s) {
  message("Season ", s, " (", match(s, test_seasons), " of ", length(test_seasons), ")...")
  train <- balls[balls$season < s, ]
  test <- balls[balls$season == s & balls$count_pre %in% target_counts, ]
  rate <- league_rate$rate[match(paste(s, test$count_pre), paste(league_rate$season, league_rate$count_pre))]
  learned <- search_chase_weights(train, grid, cores, lambdas)
  plain <- search_chase_weights(train, data.frame(earlier = 0, full = 0, other = 0), 1, lambdas)
  predict_with <- function(row) {
    model <- fit_chase_model(train, unlist(row[c("earlier", "full", "other")]), row$lambda)
    unname(predict_chase_model(model, test)[, 1])
  }
  list(
    choice = mutate(learned, season = s, .before = 1),
    predictions = tibble(
      season = s, batter = test$batter, swing = test$swing,
      league = rate, step_20 = pmin(rate * test$ratio, 0.99),
      model_2_0_3_1 = predict_with(plain), model_learned = predict_with(learned)
    )
  )
})
choices <- list_rbind(map(rolling, "choice"))
predictions <- list_rbind(map(rolling, "predictions"))
cat("Weights for other counts, chosen for each test season:\n")
print(as.data.frame(mutate(choices, across(where(is.double), \(x) signif(x, 3)))), row.names = FALSE)

versions <- c("league", "step_20", "model_2_0_3_1", "model_learned")
losses <- map(set_names(versions), \(v) chase_log_loss(predictions$swing, predictions[[v]]))
versus <- function(better, than) {
  cluster_bootstrap_diff(losses[[than]], losses[[better]], predictions$batter, n_boot = 1000, seed = 1)
}
scores <- map(versions, function(v) {
  league <- versus(v, "league")
  twenty <- versus(v, "step_20")
  tibble(
    version = v, log_loss = mean(losses[[v]]), over_league = league$estimate,
    over_step_20 = twenty$estimate, low = twenty$low, high = twenty$high
  )
}) |> list_rbind()
write_csv(scores, file.path(out_dir, "chase_model_scores.csv"))
cat("\nScored on", nrow(predictions), "balls on 2-0 and 3-1, 2021-2025 (gains in log loss per ball; low and high are for over_step_20):\n")
print(as.data.frame(mutate(scores, across(where(is.double), \(x) signif(x, 3)))), row.names = FALSE)

cat("\nLearned model by fifth of predicted chance:\n")
predictions |>
  mutate(fifth = ntile(model_learned, 5)) |>
  summarise(balls = n(), predicted = mean(model_learned), actual = mean(swing), .by = fifth) |>
  arrange(fifth) |>
  mutate(across(c(predicted, actual), \(x) round(x, 3))) |>
  print()

# The simplest version that nothing clearly beats.
chosen <- "step_20"
for (v in c("model_2_0_3_1", "model_learned")) {
  if (versus(v, chosen)$low > 0) chosen <- v
}
cat("\nUsed for each batter's rate:", chosen, "\n")

# 2. A rate for every 2025 batter ---------------------------------------------------

table_season <- max(test_seasons)
batters <- all_pitches |>
  filter(season == table_season) |>
  distinct(batter) |>
  collect() |>
  arrange(batter)
final_rate <- league_rate |> filter(season == table_season + 1L)
if (chosen == "step_20") {
  ratio <- ratios$ratio[match(paste(batters$batter, table_season), paste(ratios$batter, ratios$season))]
  has <- !is.na(ratio)
  ratio[!has] <- 1
  estimates <- tibble(
    batter = batters$batter, has_history = has,
    chase_2_0 = pmin(ratio * final_rate$rate[final_rate$count_pre == "2-0"], 0.99),
    chase_3_1 = pmin(ratio * final_rate$rate[final_rate$count_pre == "3-1"], 0.99)
  )
} else {
  weights <- if (chosen == "model_learned") {
    search_chase_weights(balls, grid, cores, lambdas)
  } else {
    search_chase_weights(balls, data.frame(earlier = 0, full = 0, other = 0), 1, lambdas)
  }
  cat("Final weights:\n")
  print(as.data.frame(weights), row.names = FALSE)
  model <- fit_chase_model(balls, unlist(weights[c("earlier", "full", "other")]), weights$lambda)
  saveRDS(model, file.path(out_dir, "chase_model_final.rds"))

  set.seed(116)
  situations <- all_pitches |>
    filter(season == table_season, count_pre == "3-0") |>
    select(all_of(cols)) |>
    collect() |>
    arrange(game_pk, at_bat_number, pitch_number) |>
    slice_sample(n = 500) |>
    select(-batter, -stand)
  # A switch hitter's side depends on the pitcher's hand.
  sides <- balls |>
    count(batter, p_throws, stand) |>
    slice_max(n, n = 1, by = c(batter, p_throws), with_ties = FALSE) |>
    select(-n)
  estimates <- map(split(batters$batter, ceiling(seq_len(nrow(batters)) / 100)), function(ids) {
    rows <- cross_join(tibble(batter = ids), situations) |>
      left_join(sides, by = c("batter", "p_throws")) |>
      mutate(stand = coalesce(stand, "R")) |>
      chase_model_data(ratios, batter_chars, pitcher_chars)
    rows |>
      mutate(
        chase_2_0 = unname(predict_chase_model(model, rows, "2-0")[, 1]),
        chase_3_1 = unname(predict_chase_model(model, rows, "3-1")[, 1])
      ) |>
      summarise(across(c(chase_2_0, chase_3_1), mean), .by = batter)
  }) |> list_rbind()
  estimates$has_history <- paste(estimates$batter, table_season) %in% paste(ratios$batter, ratios$season)
}

people <- player_ids(cols = c("mlbam_id", "name_first", "name_last"))
at <- match(as.character(estimates$batter), as.character(people$mlbam_id))
estimates <- estimates |>
  mutate(batter_name = if_else(is.na(at), as.character(batter), paste(people$name_first[at], people$name_last[at])), .after = batter)
arrow::write_parquet(estimates, file.path(out_dir, "batter_chase_estimates.parquet"))
write_csv(estimates, file.path(out_dir, "batter_chase_estimates.csv"))

cat("\n", table_season, " batters with a rate: ", nrow(estimates), " (", sum(estimates$has_history), " with history)\n", sep = "")
for (column in c("chase_2_0", "chase_3_1")) {
  cat(column, "percentiles (5, 25, 50, 75, 95):", sprintf("%.3f", quantile(estimates[[column]], c(0.05, 0.25, 0.5, 0.75, 0.95))), "\n")
}
ranked <- estimates |> filter(has_history) |> arrange(chase_2_0) |> select(batter_name, chase_2_0, chase_3_1)
cat("\nLowest and highest ten:\n")
print(as.data.frame(mutate(bind_rows(head(ranked, 10), tail(ranked, 10)), across(where(is.double), \(x) round(x, 3)))), row.names = FALSE)
message("Saved chase_model_scores.csv and batter_chase_estimates.parquet and .csv to ", out_dir)
