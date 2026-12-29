# Step 2: who is responsible for each ball in play. An out or an error belongs to the
# fielder who touched the ball; a hit is split across the positions that usually make
# outs where it went. Writes output/zone_shares.parquet and output/opportunities.parquet.

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
library(tidyverse)

out_dir <- file.path(rprojroot::find_package_root_file(), "projects", "outs-above-expected", "output")
input <- file.path(out_dir, "balls_in_play.parquet")
if (!file.exists(input)) stop("Run step 1 (01_balls_in_play.R) first.", call. = FALSE)

key <- c("game_pk", "at_bat_number", "pitch_number")
balls <- arrow::read_parquet(input) |>
  mutate(zone = zone_id(spray_angle, distance, bb_type))

shares <- zone_shares(filter(balls, out), balls = balls)
opps <- ball_opportunities(balls, shares, key)

# Every ball should have someone responsible.
covered <- distinct(opps, across(all_of(key)))
if (nrow(covered) != nrow(balls)) {
  stop(nrow(balls) - nrow(covered), " balls got no responsible fielder.", call. = FALSE)
}

opps <- opps |>
  left_join(select(balls, all_of(key), season, out, bb_type, zone, hit_location), by = key) |>
  left_join(fielders_long(balls, key), by = c(key, "position"))

arrow::write_parquet(shares, file.path(out_dir, "zone_shares.parquet"))
arrow::write_parquet(opps, file.path(out_dir, "opportunities.parquet"))

pos_names <- c(`1` = "P", `2` = "C", `3` = "1B", `4` = "2B", `5` = "3B", `6` = "SS", `7` = "LF", `8` = "CF", `9` = "RF")

cat("Zones per ball type:", paste(names(table(balls$bb_type)), sapply(split(balls$zone, balls$bb_type), n_distinct), collapse = ", "), "\n")

cat("\nWhere each ball's zone shares came from (share of balls split by zone)\n")
zoned <- filter(opps, kind == "zone") |> distinct(across(all_of(key)), season, bb_type, zone)
lv <- zoned |>
  left_join(distinct(shares, season, bb_type, zone, stand, level), by = c("season", "bb_type", "zone"), relationship = "many-to-many") |>
  count(level) |>
  mutate(share = round(n / sum(n), 3))
print(as.data.frame(lv), row.names = FALSE)

cat("\nHow each ball was assigned\n")
opps |>
  distinct(across(all_of(key)), kind) |>
  count(kind) |>
  mutate(share = round(n / sum(n), 3)) |>
  as.data.frame() |>
  print(row.names = FALSE)

# Check 1: how concentrated the zones are. On outs, how often did the zone's top
# position make the out? (In-sample: it describes the zones, it doesn't test them.)
top <- shares |>
  slice_max(share, n = 1, with_ties = FALSE, by = c(season, stand, bb_type, zone)) |>
  select(season, stand, bb_type, zone, top_position = position, top_share = share)
outs <- filter(balls, out) |> left_join(top, by = c("season", "stand", "bb_type", "zone"))
cat("\nOuts made by the zone's top position, by ball type\n")
outs |>
  summarise(by_top = round(mean(hit_location == top_position), 3), mean_top_share = round(mean(top_share), 3), .by = bb_type) |>
  as.data.frame() |>
  print(row.names = FALSE)

# Check 2: grounder hits that an infielder touched without getting an out. The
# zones should usually make him one of the responsible fielders.
g <- filter(balls, bb_type == "ground_ball", !out, events %in% c("single", "double", "triple"), hit_location %in% 3:6) |>
  select(all_of(key), hit_location)
gs <- g |>
  left_join(filter(opps, kind == "zone") |> select(all_of(key), position, share), by = key) |>
  summarise(
    his_share = sum(share[position == hit_location]),
    top = position[which.max(share)] == hit_location[1],
    .by = all_of(key)
  )
cat("\nGrounder hits touched by an infielder (", nrow(g), "balls ): he is the zone's top position",
  round(mean(gs$top), 3), "of the time; mean share charged to him", round(mean(gs$his_share), 3), "\n")

# Check 3: opportunities per position and season, beside Savant's. Savant counts
# plays differently, so expect the same order of magnitude, not a match.
ours <- opps |>
  filter(position %in% 3:9) |>
  summarise(ours = round(sum(share)), .by = c(season, position)) |>
  mutate(position = pos_names[as.character(position)])
savant <- oaa_leaderboard(2016:2025, position = c("1B", "2B", "3B", "SS", "LF", "CF", "RF"), cols = c("season", "position", "opportunities")) |>
  summarise(savant = sum(opportunities), .by = c(season, position))
cmp <- left_join(ours, savant, by = c("season", "position")) |>
  mutate(ratio = round(ours / savant, 2))
cat("\nOpportunities, ours / Savant's, by position and season\n")
cmp |>
  select(season, position, ratio) |>
  pivot_wider(names_from = position, values_from = ratio) |>
  select(season, `1B`, `2B`, `3B`, SS, LF, CF, RF) |>
  arrange(season) |>
  as.data.frame() |>
  print(row.names = FALSE)
cat("\n2024 counts\n")
print(as.data.frame(filter(cmp, season == 2024) |> arrange(match(position, pos_names))), row.names = FALSE)

cat("\nShare of each position's opportunities that are hits split by zone\n")
opps |>
  filter(position %in% 3:9) |>
  summarise(zone_share = round(sum(share[kind == "zone"]) / sum(share), 3), .by = position) |>
  arrange(position) |>
  mutate(position = pos_names[as.character(position)]) |>
  as.data.frame() |>
  print(row.names = FALSE)

cat("\nOpportunities with no fielder ID:", sum(is.na(opps$fielder_id)), "\n")
