# 3-0 count decisions, step 4: check the Statcast results against Retrosheet.
#
# Retrosheet records every pitch of every plate appearance too (as a pitch
# string, without location or type), so it's an independent record of the
# same 3-0 pitches. This step builds the Retrosheet version of steps 1 and 3
# and compares:
#   1. The 3-0 pitches themselves, matched one by one on date, batter, pitcher,
#      inning and outs (Retrosheet IDs from the Chadwick register): how many
#      match, and whether the two sources agree on swing or take and on the
#      result.
#   2. The count-aware run expectancy matrices.
#   3. The runs added by taking and swinging.
#
# Run from anywhere in the repo (after steps 1 and 3):
#   Rscript projects/3-0-count-decisions/04_retrosheet_check.R
# Writes output/retrosheet_match.parquet: one row per 3-0 pitch in either
# source, with each source's swing/take and result.

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
suppressMessages(library(tidyverse))

seasons <- 2016:2025
out_dir <- rprojroot::find_package_root_file("projects", "3-0-count-decisions", "output")
needed <- c(
  "three_oh_pitch_values.parquet" = "03_run_expectancy.R",
  "re_count_matrix_2016_2025.parquet" = "03_run_expectancy.R"
)
for (f in names(needed)) {
  if (!file.exists(file.path(out_dir, f))) {
    stop("Run projects/3-0-count-decisions/", needed[[f]], " first (", f, " is missing).", call. = FALSE)
  }
}
statcast <- arrow::read_parquet(file.path(out_dir, "three_oh_pitch_values.parquet"))
statcast_matrix <- arrow::read_parquet(file.path(out_dir, "re_count_matrix_2016_2025.parquet"))

# Retrosheet: every pitch, its matrices, and the 3-0 pitches -----------------------

plays <- retro_plays(seasons, cols = union(c("season", "date", "gametype", "pitcher", "iw"), pitch_columns)) |>
  filter(gametype == "regular") |>
  add_base_out_state() |>
  add_runs_rest_of_inning()
pitches <- expand_pitches(plays)

retro_by_season <- re_count_matrix(pitches, by = "season")
retro_pooled <- re_count_matrix(pitches)

# Plate appearances that weren't intentional walks.
not_iw <- plays |>
  filter(pa == 1, iw == 0) |>
  select(gid, pa_pn = pn)

retro <- pitches |>
  filter(count_pre == "3-0", !is.na(pa_pn), !is.na(swing)) |>
  semi_join(not_iw, by = c("gid", "pa_pn")) |>
  add_pitch_run_values(retro_by_season) |>
  mutate(swung_3_0 = as.integer(swing), pitch_result = pitch_result(pitch))
rm(plays, pitches)

# 1. Match the 3-0 pitches one by one ---------------------------------------------

keys <- c("date", "batter", "pitcher", "inning", "outs_pre")
sc_keyed <- statcast |>
  transmute(
    season, date = game_date, batter = batter_retro_id, pitcher = pitcher_retro_id, inning, outs_pre,
    sc_swung = swung_3_0, sc_result = pitch_result
  )
rs_keyed <- retro |>
  transmute(season, date, batter, pitcher, inning, outs_pre, rs_swung = swung_3_0, rs_result = pitch_result)

# A batter facing the same pitcher twice in one inning with the same outs, on
# the same day, can't be told apart this way; those few are left unmatched.
unique_keys <- function(df) df |> add_count(across(all_of(keys))) |> filter(n == 1) |> select(-n)
matched <- full_join(
  unique_keys(sc_keyed), unique_keys(rs_keyed) |> select(-season),
  by = keys
) |>
  mutate(
    season = coalesce(season, as.integer(format(date, "%Y"))),
    found_in = case_when(
      !is.na(sc_swung) & !is.na(rs_swung) ~ "Both",
      !is.na(sc_swung) ~ "Statcast only",
      TRUE ~ "Retrosheet only"
    )
  )
arrow::write_parquet(matched, file.path(out_dir, "retrosheet_match.parquet"))

both <- filter(matched, found_in == "Both")

# 2. Matrices -------------------------------------------------------------------

matrices <- inner_join(
  select(statcast_matrix, state, count, re_sc = re, n_sc = n),
  select(retro_pooled, state, count, re_rs = re, n_rs = n),
  by = c("state", "count")
) |>
  mutate(diff = re_sc - re_rs)
well_seen <- filter(matrices, n_sc >= 500, n_rs >= 500)

# Summary -----------------------------------------------------------------------

cat("\n1. The 3-0 pitches\n\n")
cat("Statcast:", nrow(statcast), " Retrosheet:", nrow(retro), "\n\n")
matched |>
  count(season, found_in) |>
  pivot_wider(names_from = found_in, values_from = n, values_fill = 0) |>
  mutate(matched_share = round(Both / (Both + `Statcast only` + `Retrosheet only`), 4)) |>
  select(season, Both, `Statcast only`, `Retrosheet only`, matched_share) |>
  print(n = Inf)
cat("\nLeft unmatched because the key wasn't unique: Statcast",
    nrow(sc_keyed) - nrow(unique_keys(sc_keyed)), " Retrosheet", nrow(rs_keyed) - nrow(unique_keys(rs_keyed)), "\n")

cat("\nOf the", nrow(both), "matched pitches:\n")
cat("  Same swing/take:", sum(both$sc_swung == both$rs_swung), sprintf("(%.2f%%)", 100 * mean(both$sc_swung == both$rs_swung)), "\n")
cat("  Same result:", sum(both$sc_result == both$rs_result), sprintf("(%.2f%%)", 100 * mean(both$sc_result == both$rs_result)), "\n")
cat("\nWhere they disagree (Statcast result vs Retrosheet result):\n")
both |>
  filter(sc_result != rs_result) |>
  count(sc_result, rs_result, sort = TRUE) |>
  print(n = 15)

cat("\n2. Count-aware run expectancy, 2016-2025 pooled\n\n")
cat("States seen at least 500 times in both:", nrow(well_seen), "of 288\n")
cat("Largest difference:", round(max(abs(well_seen$diff)), 4), " Average difference:", round(mean(abs(well_seen$diff)), 4), "\n")
cat("Plate appearance-states counted: Statcast", sum(matrices$n_sc), " Retrosheet", sum(matrices$n_rs), "\n")
cat("\nBases empty, nobody out:\n")
matrices |>
  filter(state == "___ 0") |>
  transmute(count, statcast = round(re_sc, 3), retrosheet = round(re_rs, 3), diff = round(diff, 3)) |>
  print()

cat("\n3. Runs added by the 3-0 pitch (complete innings)\n\n")
summarise_values <- function(df, source) {
  df |>
    filter(inning_complete) |>
    summarise(pitches = n(), avg_run_value = round(mean(run_value), 4), total = round(sum(run_value), 1), .by = swung_3_0) |>
    mutate(source = source, decision = if_else(swung_3_0 == 1, "Swung", "Took"), .before = 1) |>
    select(-swung_3_0)
}
bind_rows(summarise_values(statcast, "Statcast"), summarise_values(retro, "Retrosheet")) |>
  arrange(decision, source) |>
  print()

cat("\nBy result:\n")
by_result <- function(df, source) {
  df |>
    filter(inning_complete) |>
    summarise(pitches = n(), avg_run_value = round(mean(run_value), 3), .by = pitch_result) |>
    mutate(source = source)
}
bind_rows(by_result(statcast, "statcast"), by_result(retro, "retrosheet")) |>
  pivot_wider(names_from = source, values_from = c(pitches, avg_run_value)) |>
  print()

message("Saved ", file.path(out_dir, "retrosheet_match.parquet"))
