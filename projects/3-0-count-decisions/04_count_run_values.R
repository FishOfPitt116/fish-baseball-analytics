# 3-0 count decisions, step 4: count-aware run expectancy and the value of the
# 3-0 pitch itself.
#
# Step 3 valued each 3-0 plate appearance as a whole, from 0-0, so the value of
# getting to 3-0 was mixed in. Here every pitch of 2016-2025 gets a base-out
# state *and* a count, the matrix gives expected runs for each of the 288
# combinations, and each 3-0 pitch is valued on its own:
#   re_pre    - expected runs at 3-0, with the bases and outs when it was thrown
#   re_post   - expected runs after it: 3-1 (a strike or foul), or the next
#               batter at 0-0 after a walk, hit by pitch or ball in play
#   run_value - runs the pitch added: re_post - re_pre (+ runs, if it ended
#               the plate appearance)
# Each pitch is valued with its own season's matrix.
#
# Run from anywhere in the repo (after step 1):
#   Rscript projects/3-0-count-decisions/04_count_run_values.R
# Writes to output/: re_count_matrix_by_season.parquet,
# re_count_matrix_2016_2025.parquet, three_oh_pitch_values.parquet,
# re_by_count.png and three_oh_value_by_state.png.

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
suppressMessages(library(tidyverse))

seasons <- 2016:2025
out_dir <- rprojroot::find_package_root_file("projects", "3-0-count-decisions", "output")
dataset_path <- file.path(out_dir, "three_oh_pas.parquet")
if (!file.exists(dataset_path)) {
  stop("Run projects/3-0-count-decisions/01_build_dataset.R first to build the dataset.", call. = FALSE)
}

# Every pitch, and the count-aware matrices ------------------------------------

# Built from every regular-season pitch, not just 3-0 ones: the matrix is the
# league-wide baseline the 3-0 pitches are measured against.
pitches <- retro_plays(seasons, cols = c("season", "gametype", pitch_columns)) |>
  filter(gametype == "regular") |>
  add_base_out_state() |>
  add_runs_rest_of_inning() |>
  expand_pitches()

re_by_season <- re_count_matrix(pitches, by = "season")
re_pooled <- re_count_matrix(pitches)

arrow::write_parquet(re_by_season, file.path(out_dir, "re_count_matrix_by_season.parquet"))
arrow::write_parquet(re_pooled, file.path(out_dir, "re_count_matrix_2016_2025.parquet"))

# The 3-0 pitch of each plate appearance from step 1 ---------------------------

three_oh_pas <- arrow::read_parquet(dataset_path)

pitch_result <- function(code) {
  case_when(
    code %in% c("B", "I", "P") ~ "Ball",
    code == "C" ~ "Called strike",
    code == "H" ~ "Hit by pitch",
    code %in% c("X", "Y") ~ "In play",
    code %in% c("F", "T", "L", "R", "O") ~ "Foul",
    code %in% c("S", "M", "Q") ~ "Swinging strike",
    .default = "Other"
  )
}

three_oh <- pitches |>
  filter(count_pre == "3-0", !is.na(pa_pn)) |>
  semi_join(three_oh_pas, by = c("gid", "pa_pn" = "pn")) |>
  add_pitch_run_values(re_by_season) |>
  left_join(
    select(three_oh_pas, gid, pn, batter_name, pitcher, pitcher_name, event, swung_3_0),
    by = c("gid", "pa_pn" = "pn")
  ) |>
  mutate(pitch_result = pitch_result(pitch)) |>
  select(
    season, gid, pa_pn, pn, inning, top_bot, batter, batter_name, pitcher, pitcher_name,
    swung_3_0, pitch, pitch_result, pitch_seq, pa_end, event,
    bases_pre, outs_pre, state_pre, state_post, count_pre, count_post,
    runs, inning_complete, re_pre, re_post, run_value
  )

# Every plate appearance from step 1 should have exactly one 3-0 pitch, and
# this step's swing/take should agree with step 1's.
unmatched <- nrow(three_oh_pas) - nrow(three_oh)
disagree <- sum(three_oh$swung_3_0 != as.integer(three_oh$pitch %in% pitch_swings))
if (anyDuplicated(three_oh[c("gid", "pa_pn")]) > 0) stop("Found two 3-0 pitches in one plate appearance.")

arrow::write_parquet(three_oh, file.path(out_dir, "three_oh_pitch_values.parquet"))

# Chart 1: expected runs by count, bases empty and nobody out ------------------

blues <- c("#cce3fd", "#9dc8f7", "#6aabf1", "#338ced", "#2370cd", "#1757ac", "#0e3d7e")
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

# Chart 2: value of taking vs swinging on 3-0, by base-out state ---------------

base_labels <- c(
  "___" = "Bases empty", "1__" = "1st", "_2_" = "2nd", "__3" = "3rd",
  "12_" = "1st & 2nd", "1_3" = "1st & 3rd", "_23" = "2nd & 3rd", "123" = "Bases loaded"
)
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

cat("\n3-0 pitches matched:", nrow(three_oh), "of", nrow(three_oh_pas),
    "plate appearances (", unmatched, "unmatched,", disagree, "swing/take disagreements with step 1)\n")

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

message("Saved matrices, three_oh_pitch_values.parquet and charts to ", out_dir)
