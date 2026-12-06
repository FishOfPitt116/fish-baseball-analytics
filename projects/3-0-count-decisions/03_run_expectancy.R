# 3-0 count decisions, step 3: base-out run expectancy.
#
# Builds the run expectancy matrix from every 2016-2025 regular-season play
# (one matrix per season, plus one pooled across all ten), then adds run
# values to the 3-0 plate appearances from step 1:
#   re_pre  - expected runs from the state before the plate appearance's final play
#   re_post - expected runs from the state after it (0 after the third out)
#   re24    - runs the plate appearance added: re_post - re_pre + runs
# Each plate appearance is valued with its own season's matrix.
#
# Run from anywhere in the repo (after step 1):
#   Rscript projects/3-0-count-decisions/03_run_expectancy.R
# Writes to output/: re_matrix_by_season.parquet, re_matrix_2016_2025.parquet,
# three_oh_re24.parquet and re_matrix_2016_2025.png.

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
suppressMessages(library(tidyverse))

seasons <- 2016:2025
out_dir <- rprojroot::find_package_root_file("projects", "3-0-count-decisions", "output")
dataset_path <- file.path(out_dir, "three_oh_pas.parquet")
if (!file.exists(dataset_path)) {
  stop("Run projects/3-0-count-decisions/01_build_dataset.R first to build the dataset.", call. = FALSE)
}

# Run expectancy matrices -------------------------------------------------------

# Built from all regular-season plays, not just 3-0 plate appearances: the
# matrix is the league-wide baseline the 3-0 decisions are measured against.
plays <- retro_plays(seasons, cols = c("season", "gametype", game_state_columns)) |>
  filter(gametype == "regular") |>
  add_base_out_state() |>
  add_runs_rest_of_inning()

re_by_season <- re_matrix(plays, by = "season")
re_pooled <- re_matrix(plays)

arrow::write_parquet(re_by_season, file.path(out_dir, "re_matrix_by_season.parquet"))
arrow::write_parquet(re_pooled, file.path(out_dir, "re_matrix_2016_2025.parquet"))

# Run values for the 3-0 plate appearances ---------------------------------------

three_oh <- arrow::read_parquet(dataset_path) |>
  add_run_values(re_by_season)
arrow::write_parquet(three_oh, file.path(out_dir, "three_oh_re24.parquet"))

# Chart: the pooled matrix as a heat map ----------------------------------------

base_labels <- c(
  "___" = "Bases empty", "1__" = "1st", "_2_" = "2nd", "__3" = "3rd",
  "12_" = "1st & 2nd", "1_3" = "1st & 3rd", "_23" = "2nd & 3rd", "123" = "Bases loaded"
)
# One blue ramp, light (few runs) to dark (many). Labels switch to white on the
# darker half so every value stays readable.
blues <- c("#cce3fd", "#9dc8f7", "#6aabf1", "#338ced", "#2370cd", "#1757ac", "#0e3d7e")

heat <- re_pooled |>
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

# Summary ---------------------------------------------------------------------

cat("\nRun expectancy, 2016-2025 pooled (rows: bases, columns: outs)\n")
re_pooled |>
  transmute(bases = base_labels[bases], outs = paste(outs, "out"), re = round(re, 3)) |>
  pivot_wider(names_from = outs, values_from = re) |>
  print(n = Inf)

cat("\nBases empty, nobody out, by season:\n")
re_by_season |>
  filter(state == "___ 0") |>
  transmute(season, re = round(re, 3), plays = n) |>
  print(n = Inf)

cat("\nRun values of 3-0 plate appearances (complete innings), by decision.\n")
cat("These value the whole plate appearance from its final play, not the 3-0 pitch alone.\n")
three_oh |>
  filter(inning_complete) |>
  summarise(
    pas = n(),
    avg_re_pre = round(mean(re_pre), 3),
    avg_re24 = round(mean(re24), 3),
    total_re24 = round(sum(re24), 1),
    .by = swung_3_0
  ) |>
  mutate(decision = if_else(swung_3_0 == 1, "Swung", "Took"), .before = 1) |>
  select(-swung_3_0) |>
  print()

message("Saved matrices, three_oh_re24.parquet and re_matrix_2016_2025.png to ", out_dir)
