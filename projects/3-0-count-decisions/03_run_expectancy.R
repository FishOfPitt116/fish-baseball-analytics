# 3-0 count decisions, step 3: run expectancy and the value of the 3-0 pitch.
#
# Every 2016-2025 regular-season Statcast pitch gets a base-out state and a
# count (statcast_game_state()), and the count-aware matrix gives expected runs
# to the end of the inning for each of the 288 combinations, one matrix per
# season. Its 0-0 column is the usual 24-state base-out matrix (expected runs
# from the start of a plate appearance). Each 3-0 pitch from step 1 is then
# valued on its own:
#   re_pre    - expected runs at 3-0, with the bases and outs when it was thrown
#   re_post   - expected runs after it: 3-1 (a strike or foul), or the next
#               batter at 0-0 after a walk, hit by pitch or ball in play
#   run_value - runs the pitch added: re_post - re_pre (+ runs, if it ended
#               the plate appearance)
# Each pitch is valued with its own season's matrix.
#
# Run from anywhere in the repo (after step 1):
#   Rscript projects/3-0-count-decisions/03_run_expectancy.R
# Writes to output/: re_count_matrix_by_season.parquet,
# re_count_matrix_2016_2025.parquet, three_oh_pitch_values.parquet,
# re_matrix_2016_2025.png, re_by_count.png and three_oh_value_by_state.png.

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
suppressMessages(library(tidyverse))

seasons <- 2016:2025
out_dir <- rprojroot::find_package_root_file("projects", "3-0-count-decisions", "output")
dataset_path <- file.path(out_dir, "three_oh_pitches.parquet")
if (!file.exists(dataset_path)) {
  stop("Run projects/3-0-count-decisions/01_build_dataset.R first to build the dataset.", call. = FALSE)
}

# Count-aware matrices -----------------------------------------------------------

# Built from every regular-season pitch, not just 3-0 ones: the matrix is the
# league-wide baseline the 3-0 pitches are measured against. One season at a
# time, so only one season of pitches is in memory.
re_by_season <- map(seasons, function(season) {
  statcast_pitches(season, cols = statcast_state_columns) |>
    statcast_game_state() |>
    mutate(season = game_year) |>
    re_count_matrix(by = "season")
}) |>
  list_rbind()
attr(re_by_season, "by") <- "season"

# Pooled across seasons: each state's runs over its plate appearances.
re_pooled <- re_by_season |>
  summarise(
    re = sum(re * n, na.rm = TRUE) / sum(n), n = sum(n),
    .by = c(state, count, bases, outs, balls, strikes)
  )
re_base_out <- filter(re_pooled, count == "0-0")

arrow::write_parquet(re_by_season, file.path(out_dir, "re_count_matrix_by_season.parquet"))
arrow::write_parquet(re_pooled, file.path(out_dir, "re_count_matrix_2016_2025.parquet"))

# Run values for the 3-0 pitches ------------------------------------------------

three_oh <- arrow::read_parquet(dataset_path) |>
  add_pitch_run_values(re_by_season)
arrow::write_parquet(three_oh, file.path(out_dir, "three_oh_pitch_values.parquet"))

# Chart 1: the base-out matrix (0-0 counts) as a heat map ----------------------

base_labels <- c(
  "___" = "Bases empty", "1__" = "1st", "_2_" = "2nd", "__3" = "3rd",
  "12_" = "1st & 2nd", "1_3" = "1st & 3rd", "_23" = "2nd & 3rd", "123" = "Bases loaded"
)

# One blue ramp, light (few runs) to dark (many). Labels switch to white on the
# darker half so every value stays readable.
blues <- c("#cce3fd", "#9dc8f7", "#6aabf1", "#338ced", "#2370cd", "#1757ac", "#0e3d7e")

heat <- re_base_out |>
  mutate(
    bases = factor(base_labels[bases], levels = rev(base_labels)),
    outs = factor(paste(outs, if_else(outs == 1, "out", "outs")), levels = c("0 outs", "1 out", "2 outs")),
    label = sprintf("%.2f", re),
    text_col = if_else(re > 1.2, "white", "#191919")
  )

chart <- ggplot(heat, aes(outs, bases, fill = re)) +
  geom_tile(colour = "white", linewidth = 1.2) +
  geom_text(aes(label = label, colour = text_col), size = 4.6) +
  scale_fill_gradientn(colours = blues, guide = "none") +
  scale_colour_identity() +
  scale_x_discrete(position = "top") +
  labs(title = "Expected runs for the rest of the inning, 2016-2025", x = NULL, y = NULL) +
  theme_minimal(base_size = 14) +
  theme(
    plot.title.position = "plot",
    plot.title = element_text(face = "bold", colour = "#191919", margin = margin(b = 10)),
    axis.text = element_text(colour = "#191919"),
    panel.grid = element_blank(),
    plot.background = element_rect(fill = "white", colour = NA),
    plot.margin = margin(16, 16, 16, 16)
  )
ggsave(file.path(out_dir, "re_matrix_2016_2025.png"), chart, width = 7, height = 6.5, dpi = 150, bg = "white")

# Chart 2: expected runs by count, bases empty and nobody out ------------------

empty <- re_pooled |>
  filter(state == "___ 0") |>
  mutate(
    balls = factor(paste(balls, if_else(balls == 1, "ball", "balls")), levels = rev(paste(0:3, c("balls", "ball", "balls", "balls")))),
    strikes = factor(paste(strikes, if_else(strikes == 1, "strike", "strikes")), levels = paste(0:2, c("strikes", "strike", "strikes"))),
    label = sprintf("%.2f", re),
    # White text on the darker half of the ramp.
    text_col = if_else(re > min(re) + 0.5 * (max(re) - min(re)), "white", "#191919")
  )

chart_count <- ggplot(empty, aes(strikes, balls, fill = re)) +
  geom_tile(colour = "white", linewidth = 1.2) +
  geom_text(aes(label = label, colour = text_col), size = 4.6) +
  scale_fill_gradientn(colours = blues, guide = "none") +
  scale_colour_identity() +
  scale_x_discrete(position = "top") +
  labs(title = "Expected runs by count, bases empty, nobody out", x = NULL, y = NULL) +
  theme_minimal(base_size = 14) +
  theme(
    plot.title.position = "plot",
    plot.title = element_text(face = "bold", colour = "#191919", margin = margin(b = 10)),
    axis.text = element_text(colour = "#191919"),
    panel.grid = element_blank(),
    plot.background = element_rect(fill = "white", colour = NA),
    plot.margin = margin(16, 16, 16, 16)
  )
ggsave(file.path(out_dir, "re_by_count.png"), chart_count, width = 6.5, height = 4.6, dpi = 150, bg = "white")

# Chart 3: value of taking vs swinging on 3-0, by base-out state ---------------

min_swings <- 50

by_state <- three_oh |>
  filter(inning_complete) |>
  summarise(value = mean(run_value), n = n(), .by = c(bases_pre, outs_pre, swung_3_0)) |>
  mutate(decision = if_else(swung_3_0 == 1, "Swung", "Took"))

shown <- by_state |>
  filter(decision == "Swung", n >= min_swings) |>
  distinct(bases_pre, outs_pre)

plot_data <- by_state |>
  semi_join(shown, by = c("bases_pre", "outs_pre")) |>
  mutate(
    bases = factor(base_labels[bases_pre], levels = rev(base_labels)),
    outs = factor(paste(outs_pre, if_else(outs_pre == 1, "out", "outs")), levels = c("0 outs", "1 out", "2 outs")),
    decision = factor(decision, levels = c("Took", "Swung"))
  )

chart_state <- ggplot(plot_data, aes(value, bases)) +
  geom_vline(xintercept = 0, colour = "#8f8f8f", linewidth = 0.5) +
  geom_line(aes(group = bases), colour = "#c9c9c9", linewidth = 1) +
  geom_point(aes(colour = decision), size = 3.4) +
  facet_wrap(~outs, nrow = 1) +
  scale_colour_manual(values = c(Took = "#a8231c", Swung = "#4cc469"), name = NULL) +
  scale_x_continuous(breaks = seq(-0.4, 0.4, by = 0.2), labels = function(x) ifelse(abs(x) < 1e-9, "0", sprintf("%+.1f", x))) +
  labs(
    title = "Runs added by the 3-0 pitch: taking vs. swinging",
    x = "Average runs added by the 3-0 pitch", y = NULL,
    caption = paste0("2016-2025 regular season. Situations with at least ", min_swings, " swings.")
  ) +
  theme_minimal(base_size = 13) +
  theme(
    plot.title.position = "plot",
    plot.title = element_text(face = "bold", colour = "#191919"),
    plot.caption = element_text(colour = "#5c5c5c", hjust = 0),
    plot.caption.position = "plot",
    legend.position = "top",
    legend.justification = "left",
    legend.text = element_text(colour = "#191919"),
    axis.text = element_text(colour = "#191919"),
    strip.text = element_text(face = "bold", colour = "#191919"),
    panel.grid.minor = element_blank(),
    panel.grid.major.y = element_blank(),
    panel.grid.major.x = element_line(colour = "#ececec"),
    panel.spacing = unit(2, "lines"),
    plot.background = element_rect(fill = "white", colour = NA),
    plot.margin = margin(16, 16, 16, 16)
  )
ggsave(file.path(out_dir, "three_oh_value_by_state.png"), chart_state, width = 9, height = 5.5, dpi = 150, bg = "white")

# Summary ---------------------------------------------------------------------

cat("\nRun expectancy at the start of a plate appearance (0-0), 2016-2025 (rows: bases, columns: outs)\n")
re_base_out |>
  transmute(bases = base_labels[bases], outs = paste(outs, "out"), re = round(re, 3)) |>
  pivot_wider(names_from = outs, values_from = re) |>
  print(n = Inf)

cat("\nBases empty, nobody out, 0-0, by season:\n")
re_by_season |>
  filter(state == "___ 0", count == "0-0") |>
  transmute(season, re = round(re, 3), plate_appearances = n) |>
  print(n = Inf)

cat("\nExpected runs by count, bases empty, nobody out, 2016-2025:\n")
empty |>
  transmute(balls = as.integer(substr(count, 1, 1)), strikes = paste(substr(count, 3, 3), "strikes"), re = round(re, 3)) |>
  pivot_wider(names_from = strikes, values_from = re) |>
  print()

complete <- filter(three_oh, inning_complete)

cat("\nRuns added by the 3-0 pitch, by decision (complete innings):\n")
complete |>
  summarise(pitches = n(), avg_re_at_3_0 = round(mean(re_pre), 3), avg_run_value = round(mean(run_value), 4),
            total_run_value = round(sum(run_value), 1), .by = swung_3_0) |>
  mutate(decision = if_else(swung_3_0 == 1, "Swung", "Took"), .before = 1) |>
  select(-swung_3_0) |>
  print()

cat("\nBy result:\n")
complete |>
  summarise(pitches = n(), avg_run_value = round(mean(run_value), 3), .by = c(swung_3_0, pitch_result)) |>
  mutate(decision = if_else(swung_3_0 == 1, "Swung", "Took"), .before = 1) |>
  select(-swung_3_0) |>
  arrange(decision, desc(pitches)) |>
  print()

cat("\nBy base-out state (complete innings):\n")
by_state |>
  select(bases_pre, outs_pre, decision, value, n) |>
  pivot_wider(names_from = decision, values_from = c(value, n)) |>
  mutate(
    bases = base_labels[bases_pre], outs = outs_pre,
    took = round(value_Took, 3), swung = round(value_Swung, 3),
    swung_minus_took = round(value_Swung - value_Took, 3), n_took = n_Took, n_swung = n_Swung,
    .keep = "none"
  ) |>
  arrange(match(bases, base_labels), outs) |>
  print(n = Inf)

cat("\nIn the strike zone or not (Statcast zones 1-9), complete innings:\n")
complete |>
  summarise(pitches = n(), avg_run_value = round(mean(run_value), 3), .by = c(in_zone, swung_3_0)) |>
  mutate(decision = if_else(swung_3_0 == 1, "Swung", "Took"), zone = if_else(in_zone, "In zone", "Out of zone"), .before = 1) |>
  select(-swung_3_0, -in_zone) |>
  arrange(zone, decision) |>
  print()

message("Saved matrices, three_oh_pitch_values.parquet and charts to ", out_dir)
