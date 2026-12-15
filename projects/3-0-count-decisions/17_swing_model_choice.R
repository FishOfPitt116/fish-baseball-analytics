# 3-0 count decisions, step 17: which swing model to use for S.
#
# Scores steps 15 and 16 on the 3-0 swings of 2021-2025 they hadn't seen,
# against two league averages, by the squared error of the runs gained over a
# foul or miss:
#   league average     the mean gain on earlier 3-0 swings
#   league, priced     earlier 3-0 result rates, priced in the swing's state
# Models are tried from simplest to most complex, and each replaces the one in
# use only if it is clearly better (95% interval, resampling batters). The
# winner is fit on every season and saved.
#
# Run from anywhere in the repo, after steps 15 and 16:
#   Rscript projects/3-0-count-decisions/17_swing_model_choice.R
# Writes to output/ (git-ignored; rerun to recreate).

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
suppressMessages(library(tidyverse))

out_dir <- rprojroot::find_package_root_file("projects", "3-0-count-decisions", "output")
need <- c(
  "swing_data.parquet", "swing_result_values.csv", "batter_swing_traits.parquet", "pitcher_swing_traits.parquet",
  "swing_direct_predictions.parquet", "swing_outcome_predictions.parquet",
  "swing_direct_choices.csv", "swing_outcome_choices.csv"
)
missing <- need[!file.exists(file.path(out_dir, need))]
if (length(missing) > 0) {
  stop("Missing ", paste(missing, collapse = ", "), " in output/. Run steps 13 to 16 first.", call. = FALSE)
}

n_boot <- 2000
test_seasons <- 2021:2025
prices <- read_csv(file.path(out_dir, "swing_result_values.csv"), show_col_types = FALSE)
data <- swing_model_data(
  arrow::read_parquet(file.path(out_dir, "swing_data.parquet")) |>
    filter(season >= 2017) |>
    arrange(game_pk, at_bat_number, pitch_number),
  arrow::read_parquet(file.path(out_dir, "batter_swing_traits.parquet")),
  arrow::read_parquet(file.path(out_dir, "pitcher_swing_traits.parquet")),
  prices
)

# What each result is worth over a foul or miss, one column per result.
price_wide <- prices |>
  select(state, result, value) |>
  pivot_wider(names_from = result, values_from = value) |>
  mutate(across(all_of(swing_results), \(x) coalesce(x, foul_or_miss) - foul_or_miss))
priced_gain <- function(state, chances) {
  rowSums(as.matrix(price_wide[match(state, price_wide$state), swing_results]) * as.matrix(chances))
}

keys <- c("game_pk", "at_bat_number", "pitch_number")
test <- filter(data, count_pre == "3-0", season %in% test_seasons) |>
  select(all_of(keys), season, batter, state_pre, result, gain)

# The two league averages, from the 3-0 swings before each test season.
leagues <- map(test_seasons, function(s) {
  before <- filter(data, count_pre == "3-0", season < s)
  rates <- as.numeric(table(before$result)) / nrow(before)
  rows <- filter(test, season == s)
  chances <- matrix(rates, nrow(rows), length(swing_results), byrow = TRUE, dimnames = list(NULL, swing_results))
  list(
    mean = mutate(rows, model = "league average", version = "-", gain_hat = mean(before$gain)),
    priced = bind_cols(mutate(rows, model = "league, priced", version = "-", gain_hat = priced_gain(rows$state_pre, chances)),
                       as_tibble(chances))
  )
})

direct <- arrow::read_parquet(file.path(out_dir, "swing_direct_predictions.parquet")) |>
  mutate(model = "direct")
outcome <- arrow::read_parquet(file.path(out_dir, "swing_outcome_predictions.parquet")) |>
  mutate(model = "outcome")
outcome$gain_hat <- priced_gain(outcome$state_pre, outcome[swing_results])

predictions <- bind_rows(map(leagues, "mean"), map(leagues, "priced"), direct, outcome) |>
  select(model, version, all_of(keys), season, batter, state_pre, result, gain, gain_hat, any_of(swing_results)) |>
  mutate(error = (gain - gain_hat)^2) |>
  arrange(model, version, across(all_of(keys)))

one <- function(m, v) filter(predictions, model == m, version == v)
reference <- one("league average", "-")
stopifnot(all(count(predictions, model, version)$n == nrow(test)))
versus <- function(better, than, column = "error") {
  stopifnot(identical(better[keys], than[keys]))
  cluster_bootstrap_diff(than[[column]], better[[column]], better$batter, n_boot = n_boot, seed = 1)
}

scores <- distinct(predictions, model, version) |>
  pmap(function(model, version) {
    rows <- one(model, version)
    d <- versus(rows, reference)
    tibble(model, version, error = mean(rows$error), gain = d$estimate, low = d$low, high = d$high)
  }) |>
  list_rbind()
write_csv(scores, file.path(out_dir, "swing_model_scores.csv"))
cat("3-0 swings scored:", nrow(test), "\n")
cat("\nSquared error of the runs gained, and improvement over the league average (positive is better):\n")
print(as.data.frame(mutate(scores, error = round(error, 5), across(c(gain, low, high), \(x) signif(x, 2)))), row.names = FALSE)

# How well the chance of each result is predicted (log loss, lower is better).
log_loss_of <- function(rows) {
  -log(pmax(as.matrix(rows[swing_results])[cbind(seq_len(nrow(rows)), match(rows$result, swing_results))], 1e-12))
}
with_chances <- c("league, priced", "outcome")
rates <- one("league, priced", "-") |> mutate(loss = log_loss_of(pick(everything())))
result_scores <- distinct(filter(predictions, model %in% with_chances), model, version) |>
  pmap(function(model, version) {
    rows <- one(model, version) |> mutate(loss = log_loss_of(pick(everything())))
    d <- versus(rows, rates, "loss")
    tibble(model, version, log_loss = mean(rows$loss), gain = d$estimate, low = d$low, high = d$high)
  }) |>
  list_rbind()
write_csv(result_scores, file.path(out_dir, "swing_result_scores.csv"))
cat("\nLog loss of the results, and improvement over the league's rates:\n")
print(as.data.frame(mutate(result_scores, across(where(is.double), \(x) round(x, 4)))), row.names = FALSE)

cat("\nOutcome model (learned weights) by fifth of predicted gain: predicted against actual:\n")
one("outcome", "learned") |>
  mutate(fifth = ntile(gain_hat, 5)) |>
  summarise(
    swings = n(), predicted_gain = mean(gain_hat), actual_gain = mean(gain),
    predicted_hr = mean(home_run), actual_hr = mean(result == "home_run"),
    predicted_miss = mean(foul_or_miss), actual_miss = mean(result == "foul_or_miss"),
    .by = fifth
  ) |>
  arrange(fifth) |>
  mutate(across(where(is.double), \(x) round(x, 3))) |>
  print(width = Inf)

# Simplest first; each must clearly beat the one in use.
ladder <- tribble(
  ~model, ~version,
  "league average", "-", "league, priced", "-", "direct", "3-0 only", "direct", "learned",
  "outcome", "3-0 only", "outcome", "learned"
)
chosen <- 1
for (i in 2:nrow(ladder)) {
  d <- versus(one(ladder$model[i], ladder$version[i]), one(ladder$model[chosen], ladder$version[chosen]))
  if (d$low > 0) chosen <- i
}
choice <- ladder[chosen, ]
cat("\nChosen for S:", choice$model, if (choice$version != "-") paste0("(", choice$version, ")"), "\n")

# The winner, fit on every season.
final <- list(model = choice$model, version = choice$version)
recent <- filter(data, count_pre == "3-0")
final$league_gain <- mean(recent$gain)
final$league_rates <- setNames(as.numeric(table(recent$result)) / nrow(recent), swing_results)
if (choice$model %in% c("direct", "outcome")) {
  grid <- if (choice$version == "3-0 only") {
    data.frame(hitter = 0, earlier = 0, full = 0)
  } else {
    expand.grid(hitter = c(0, 0.1, 0.3, 1), earlier = c(0, 0.1, 0.3, 1), full = c(0, 0.1, 0.3, 1))
  }
  picked <- search_swing_weights(data, choice$model, grid, max(1, parallel::detectCores() - 2))
  picked <- filter(picked, version == choice$version)
  lambda <- unlist(picked[intersect(c("binary", "multi", "gain"), names(picked))])
  final$fit <- fit_swing_model(data, choice$model, unlist(picked[c("hitter", "earlier", "full")]), lambda)
  cat("Final weights:\n")
  print(as.data.frame(picked), row.names = FALSE)
}
saveRDS(final, file.path(out_dir, "swing_model_final.rds"))
message("Saved swing_model_scores.csv, swing_result_scores.csv and swing_model_final.rds to ", out_dir)
