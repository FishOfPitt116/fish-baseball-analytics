# 3-0 count decisions, step 5: the first answer, from league averages.
#
#   green light = p * S + (1 - p) * [q * C + (1 - q) * value_if_ball]
#   take        = p * value_if_strike + (1 - p) * value_if_ball
#   difference  = green light - take   (positive favors the green light)
#
#   p   share of 3-0 pitches in the strike zone
#   S   a swing at a strike, from the results of 3-0 swings
#   q   chase rate; a green light is taken to mean chasing as on 2-0
#   C   a chase, from the results of 3-0 chases
#
# 1. The league answer at several chase rates, and by base-out state.
# 2. Which input the answer leans on: each takes every player's value, one input
#    at a time. Players are measured over more counts than 3-0, where each has
#    only a handful of pitches, and the luck of small samples is taken out of
#    the spread (player_values()). The game situation takes every 3-0 pitch's.
#
# Run from anywhere in the repo, after step 3:
#   Rscript projects/3-0-count-decisions/05_league_average_decision.R
# Writes to output/ (git-ignored; rerun to recreate).

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
suppressMessages(library(tidyverse))

out_dir <- rprojroot::find_package_root_file("projects", "3-0-count-decisions", "output")
need <- c("re_count_matrix_2016_2025.parquet", "three_oh_pitch_values.parquet")
missing <- need[!file.exists(file.path(out_dir, need))]
if (length(missing) > 0) {
  stop("Missing ", paste(missing, collapse = ", "), " in output/. Run step 03 first.", call. = FALSE)
}

set.seed(116)
n_boot <- 2000
seasons <- 2016:2025
hitters_counts <- c("2-0", "3-0", "3-1")
min_pitches <- c(p = 100, swing_value = 50, chase_rate = 100, chase_value = 30)

matrix <- arrow::read_parquet(file.path(out_dir, "re_count_matrix_2016_2025.parquet"))
write <- function(rows, name) write_csv(rows, file.path(out_dir, name))

# Pitches ------------------------------------------------------------------------------

# One season at a time: game state needs every pitch of a half-inning.
per_season <- map(seasons, function(season) {
  cols <- c("batter", "pitcher", "plate_x", "plate_z", "sz_top", "sz_bot")
  pitches <- statcast_pitches(season, cols = union(cols, statcast_state_columns)) |>
    statcast_game_state()
  pitches$result <- swing_result(pitches$description, pitches$events)
  list(
    # Every ball in play, to price the results.
    in_play = pitches |>
      filter(!is.na(result), result != "foul_or_miss") |>
      select(state_pre, state_post, runs, inning_complete, result),
    # Hitter's counts, to measure how players differ.
    players = pitches |>
      filter(count_pre %in% hitters_counts) |>
      mutate(strike = in_strike_zone(plate_x, plate_z, sz_bot, sz_top)) |>
      filter(!is.na(strike), !is.na(swing)) |>
      select(batter, pitcher, count_pre, strike, swing, result)
  )
})
prices <- price_swing_results(bind_rows(map(per_season, "in_play")), matrix)
hitters <- bind_rows(map(per_season, "players"))

# The 3-0 pitches, with what each did: complete innings, known location.
three_oh <- arrow::read_parquet(file.path(out_dir, "three_oh_pitch_values.parquet")) |>
  filter(inning_complete) |>
  mutate(
    strike = in_strike_zone(plate_x, plate_z, sz_bot, sz_top),
    swung = swung_3_0 == 1,
    result = swing_result(description, pa_event)
  ) |>
  filter(!is.na(strike)) |>
  select(batter, state_pre, strike, swung, result)

# Each state -----------------------------------------------------------------------------

p <- mean(three_oh$strike)
strike_swings <- filter(three_oh, swung, strike, !is.na(result))
chases <- filter(three_oh, swung, !strike, !is.na(result))
q <- c(
  "as on 3-0" = sum(three_oh$swung & !three_oh$strike) / sum(!three_oh$strike),
  "as on 2-0" = with(filter(hitters, count_pre == "2-0", !strike), mean(swing)),
  "as on 3-1" = with(filter(hitters, count_pre == "3-1", !strike), mean(swing))
)
headline_q <- q[["as on 2-0"]]

states <- tibble(state_pre = base_out_states) |>
  mutate(bases_pre = substr(state_pre, 1, 3), outs_pre = as.integer(substr(state_pre, 5, 5)), count_pre = "3-0") |>
  add_take_values(matrix) |>
  select(state = state_pre, value_if_strike, value_if_ball)
states$pitches <- as.integer(table(factor(three_oh$state_pre, levels = states$state)))

# Swing results happen at the league's rates, priced by each state's runs.
by_state_values <- function(strike_results, chase_results) {
  s <- price_results_by_state(strike_results, prices)
  c_ <- price_results_by_state(chase_results, prices)
  list(S = s$value[match(states$state, s$state)], C = c_$value[match(states$state, c_$state)])
}
values <- by_state_values(strike_swings$result, chases$result)
states <- mutate(
  states,
  p = p, S = values$S, C = values$C,
  gain = S - value_if_strike, cost = C - value_if_ball
)
states <- bind_cols(
  states,
  compare_decisions(states$p, states$value_if_strike, states$value_if_ball, states$S, headline_q, states$C)
) |>
  mutate(break_even_q = break_even_chase(p, gain, cost))

write(select(states, state, value_if_strike, value_if_ball), "take_values_by_state.csv")
write(states, "swing_values_by_state.csv")

# The league -------------------------------------------------------------------------

# Averages over states, weighted by how often each comes up at 3-0.
average <- function(x) weighted.mean(x, states$pitches)
league <- list(
  p = p,
  value_if_strike = average(states$value_if_strike), value_if_ball = average(states$value_if_ball),
  swing_value = average(states$S), chase_rate = headline_q, chase_value = average(states$C)
)
break_even_q <- break_even_chase(p, average(states$gain), average(states$cost))

# Intervals: resample batters' 3-0 swings, strikes and chases together.
players <- unique(c(strike_swings$batter, chases$batter))
strike_rows <- split(seq_len(nrow(strike_swings)), factor(strike_swings$batter, levels = players))
chase_rows <- split(seq_len(nrow(chases)), factor(chases$batter, levels = players))
boot <- replicate(n_boot, {
  drawn <- sample.int(length(players), replace = TRUE)
  v <- by_state_values(
    strike_swings$result[unlist(strike_rows[drawn], use.names = FALSE)],
    chases$result[unlist(chase_rows[drawn], use.names = FALSE)]
  )
  c(S = average(v$S), C = average(v$C))
})
answers <- map(c(q, "at break-even" = break_even_q), function(rate) {
  at <- modifyList(league, list(chase_rate = rate))
  interval <- do.call(compare_decisions, modifyList(at, list(swing_value = boot["S", ], chase_value = boot["C", ])))
  bind_cols(
    tibble(chase_rate = rate), do.call(compare_decisions, at),
    tibble(low = quantile(interval$difference, 0.025), high = quantile(interval$difference, 0.975))
  )
}) |> list_rbind(names_to = "chasing")
write(answers, "league_decision.csv")

# What the answer leans on ----------------------------------------------------------------

# One price per result, over states as often as they come up.
result_price <- prices |>
  left_join(select(states, state, frequency = pitches), by = "state") |>
  filter(!is.na(value)) |>
  summarise(value = weighted.mean(value, frequency), .by = result)
price_of <- function(result) result_price$value[match(as.character(result), result_price$result)]

balls_2_0 <- filter(hitters, count_pre == "2-0", !strike)
strikes_swung <- filter(hitters, strike, swing, !is.na(result))
balls_swung <- filter(hitters, !strike, swing, !is.na(result))

# The difference with one input at each player's value, set around the league's
# 3-0 value of it, and the rest at the league's.
moved <- function(variable, description, argument, value, player) {
  values <- player_values(value, player, min_n = min_pitches[[argument]])
  values <- league[[argument]] + values - mean(value)
  if (argument %in% c("p", "chase_rate")) values <- pmin(pmax(values, 0), 1)
  args <- league
  args[[argument]] <- unname(values)
  difference <- do.call(compare_decisions, args)$difference
  tibble(variable, description, input = argument, players = length(values), value = unname(values), difference)
}
players_moved <- bind_rows(
  moved("p", "pitcher's strike rate", "p", hitters$strike, hitters$pitcher),
  moved("p", "strikes the batter sees", "p", hitters$strike, hitters$batter),
  moved("S", "value of swinging at a strike", "swing_value", price_of(strikes_swung$result), strikes_swung$batter),
  moved("q", "batter's chase rate", "chase_rate", balls_2_0$swing, balls_2_0$batter),
  moved("C", "value of a chase", "chase_value", price_of(balls_swung$result), balls_swung$batter)
)
# The situation: the difference itself, once for every 3-0 pitch.
situation <- tibble(
  variable = "Situation", description = "outs and runners", input = "state",
  difference = rep(states$difference, states$pitches)
)

# The box (25th to 75th percentile) and whiskers (5th to 95th) of each.
sensitivity <- bind_rows(players_moved, situation) |>
  summarise(
    players = first(players),
    value_low = quantile(value, 0.25, na.rm = TRUE), value_high = quantile(value, 0.75, na.rm = TRUE),
    p05 = quantile(difference, 0.05), p25 = quantile(difference, 0.25), median = median(difference),
    p75 = quantile(difference, 0.75), p95 = quantile(difference, 0.95),
    .by = c(variable, description, input)
  ) |>
  mutate(width = p75 - p25) |>
  arrange(desc(width))
write(sensitivity, "league_sensitivity.csv")

# Printed results ----------------------------------------------------------------------

show <- function(rows, digits = 4) print(mutate(rows, across(where(is.double), \(x) round(x, digits))), n = 30, width = Inf)
cat("League averages (runs from the 3-0 count):\n")
show(as_tibble(league))
cat("3-0 pitches:", sum(states$pitches), " swings at strikes:", nrow(strike_swings), " chases:", nrow(chases), "\n")
cat("\nThe league answer (difference = green light - take):\n")
show(answers)
cat("\nBy base-out state, chasing as on 2-0:\n")
show(select(states, state, pitches, gain, cost, take, green_light, difference, break_even_q), 3)
cat("\nStates where the green light is ahead:", sum(states$difference > 0), "of 24\n")
cat("\nWhat the answer leans on (difference with each input at every player's value):\n")
show(select(sensitivity, -input))
message("Saved take_values_by_state.csv, swing_values_by_state.csv, league_decision.csv and league_sensitivity.csv to ", out_dir)
