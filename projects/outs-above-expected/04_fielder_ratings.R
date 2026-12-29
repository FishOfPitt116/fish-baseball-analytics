# Step 4: outs above expected for each player, season and position. Each opportunity
# earns share x (out - chance of an out): a fielder gains for outs the model thought
# unlikely and loses for hits in his zone it thought likely to be outs.
# Writes output/oae_ratings.parquet.

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
library(tidyverse)

out_dir <- file.path(rprojroot::find_package_root_file(), "projects", "outs-above-expected", "output")
need <- c(opportunities = "02_fielder_zones.R", out_probability = "03_out_model.R")
for (f in names(need)) {
  if (!file.exists(file.path(out_dir, paste0(f, ".parquet")))) stop("Run ", need[[f]], " first.", call. = FALSE)
}

key <- c("game_pk", "at_bat_number", "pitch_number")
pos_names <- c(`3` = "1B", `4` = "2B", `5` = "3B", `6` = "SS", `7` = "LF", `8` = "CF", `9` = "RF")

opps <- arrow::read_parquet(file.path(out_dir, "opportunities.parquet")) |>
  filter(position %in% 3:9) |>
  left_join(arrow::read_parquet(file.path(out_dir, "out_probability.parquet")), by = key)
stopifnot(!anyNA(opps$p_coarse))

ratings <- opps |>
  summarise(
    opportunities = sum(share),
    outs = sum(share * out),
    expected_baseline = sum(share * p_baseline),
    expected_coarse = sum(share * p_coarse),
    expected_rich = sum(share * p_rich),
    balls = n(),
    .by = c(fielder_id, season, position)
  ) |>
  mutate(
    position = unname(pos_names[as.character(position)]),
    oae_baseline = outs - expected_baseline,
    oae_coarse = outs - expected_coarse,
    oae_rich = outs - expected_rich
  )

names_tbl <- player_ids(cols = c("mlbam_id", "name")) |> distinct(mlbam_id, .keep_all = TRUE)
ratings <- ratings |>
  left_join(names_tbl, by = c("fielder_id" = "mlbam_id")) |>
  relocate(name, .after = fielder_id) |>
  arrange(season, position, desc(oae_coarse))

arrow::write_parquet(ratings, file.path(out_dir, "oae_ratings.parquet"))

cat("Player-season-position ratings:", nrow(ratings), "; with 150+ opportunities:", sum(ratings$opportunities >= 150),
  "; without a name:", sum(is.na(ratings$name)), "\n")

cat("\nSum of coarse OAE by position and season (like OAA, positions needn't sum to zero)\n")
ratings |>
  summarise(oae = round(sum(oae_coarse)), .by = c(season, position)) |>
  pivot_wider(names_from = position, values_from = oae) |>
  select(season, all_of(unname(pos_names))) |>
  arrange(season) |>
  as.data.frame() |>
  print(row.names = FALSE)

cat("\nSpread of coarse OAE among players with 150+ opportunities (standard deviation, by position)\n")
ratings |>
  filter(opportunities >= 150) |>
  summarise(players = n(), sd_coarse = round(sd(oae_coarse), 1), sd_rich = round(sd(oae_rich), 1), sd_baseline = round(sd(oae_baseline), 1), .by = position) |>
  arrange(match(position, pos_names)) |>
  as.data.frame() |>
  print(row.names = FALSE)

# Leaders and trailers in 2024 at two positions, with Savant's numbers beside them.
oaa <- oaa_leaderboard(2024, position = c("SS", "CF"), cols = c("player_id", "position", "opportunities", "oaa")) |>
  rename(savant_opps = opportunities)
show <- function(pos) {
  r <- ratings |>
    filter(season == 2024, position == pos, opportunities >= 150) |>
    left_join(oaa, by = c("fielder_id" = "player_id", "position")) |>
    transmute(name, opps = round(opportunities), coarse = round(oae_coarse, 1), rich = round(oae_rich, 1), savant_oaa = oaa, savant_opps)
  cat("\n2024", pos, "(150+ opportunities): top five and bottom five by coarse OAE\n")
  print(as.data.frame(bind_rows(head(r, 5), tail(r, 5))), row.names = FALSE)
}
show("SS")
show("CF")
