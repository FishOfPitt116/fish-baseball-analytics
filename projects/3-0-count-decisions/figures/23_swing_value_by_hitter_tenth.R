# Article figure: does a swing's worth move with the hitter's quality, as the
# adjustment predicts?
#
# The prefix says which step's data it draws: output/swing_adjustment_tenths.csv,
# built by step 23. Writes output/figures/swing_value_by_hitter_tenth.png.
#   Rscript projects/3-0-count-decisions/figures/23_swing_value_by_hitter_tenth.R

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
suppressMessages(library(tidyverse))

project_dir <- rprojroot::find_package_root_file("projects", "3-0-count-decisions")
source(file.path(project_dir, "figures", "theme.R"))

data_path <- file.path(project_dir, "output", "swing_adjustment_tenths.csv")
if (!file.exists(data_path)) {
  stop("Run projects/3-0-count-decisions/23_swing_adjustment_tests.R first.", call. = FALSE)
}
tenths <- read_csv(data_path, show_col_types = FALSE) |>
  mutate(set = factor(set, levels = c("2-0 and 3-1 swings", "Pitchers' swings", "3-0 swings")))

chart <- ggplot(tenths, aes(tenth)) +
  geom_hline(yintercept = 0, colour = text_muted, linewidth = 0.5) +
  geom_linerange(aes(ymin = actual_low, ymax = actual_high), colour = text_muted) +
  geom_point(aes(y = actual_gap, colour = "What happened"), size = 2) +
  geom_line(aes(y = predicted_gap, colour = "Predicted"), linewidth = 0.9) +
  facet_wrap(vars(set), nrow = 1) +
  scale_colour_manual(values = c("What happened" = text_dark, "Predicted" = swing_green_dark), name = NULL,
                      breaks = c("Predicted", "What happened")) +
  scale_x_continuous(breaks = 1:10) +
  labs(
    title = "A Swing at a Strike Is Worth More From a Better Hitter",
    x = "Tenth of hitter quality (1 = weakest)",
    y = "Swing value minus the league's (runs)",
    caption = "Zero is the league's value for the same count and base-out state. Lines on the dots are 95% intervals."
  ) +
  theme_figure() +
  theme(
    legend.position = "bottom", legend.location = "plot", legend.justification = "left",
    legend.text = element_text(size = 10, colour = text_muted), legend.margin = margin(0, 0, 0, 0),
    strip.text = element_text(face = "bold", colour = text_dark), panel.grid.minor = element_blank(),
    axis.title.x = element_text(size = 11, margin = margin(t = 10))
  )

figures_out <- file.path(project_dir, "output", "figures")
dir.create(figures_out, recursive = TRUE, showWarnings = FALSE)
path <- file.path(figures_out, "swing_value_by_hitter_tenth.png")
ggsave(path, chart, width = 11, height = 4.6, dpi = 150, bg = "white")
cat("Saved", path, "\n")
