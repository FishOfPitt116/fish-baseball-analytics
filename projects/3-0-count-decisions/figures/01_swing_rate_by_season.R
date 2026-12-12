# Article figure: how often hitters swing at the 3-0 pitch, by season.
#
# The prefix says which step's data it draws: output/three_oh_pitches.parquet,
# built by step 1. Writes output/figures/swing_rate_by_season.png.
#   Rscript projects/3-0-count-decisions/figures/01_swing_rate_by_season.R

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
suppressMessages(library(tidyverse))

project_dir <- rprojroot::find_package_root_file("projects", "3-0-count-decisions")
source(file.path(project_dir, "figures", "theme.R"))

data_path <- file.path(project_dir, "output", "three_oh_pitches.parquet")
if (!file.exists(data_path)) {
  stop("Run projects/3-0-count-decisions/01_build_dataset.R first to build the dataset.", call. = FALSE)
}
rates <- swing_rate_by_season(arrow::read_parquet(data_path, col_select = c("season", "swung_3_0")))

# 2020 is marked on the axis and explained in the footnote.
season_labels <- if_else(rates$season == 2020, "2020*", as.character(rates$season))

chart <- ggplot(rates, aes(season, rate)) +
  geom_ribbon(aes(ymin = lo, ymax = hi), fill = swing_green, alpha = 0.25) +
  geom_line(colour = swing_green_dark, linewidth = 1) +
  geom_point(colour = swing_green_dark, size = 3) +
  geom_text(aes(label = sprintf("%.1f%%", 100 * rate)), vjust = -1.4, size = 3.8, colour = text_dark) +
  scale_x_continuous(breaks = rates$season, labels = season_labels) +
  scale_y_continuous(labels = scales::percent_format(accuracy = 1)) +
  coord_cartesian(ylim = c(0.07, 0.125)) +
  labs(title = "Frequency of 3-0 Pitch Swing by Year", x = NULL, y = NULL,
       caption = "* 2020 was a 60-game season.") +
  theme_figure()

figures_out <- file.path(project_dir, "output", "figures")
dir.create(figures_out, recursive = TRUE, showWarnings = FALSE)
path <- file.path(figures_out, "swing_rate_by_season.png")
ggsave(path, add_footnote_key(chart, "95% interval", swing_green),
       width = 9, height = 5.1, dpi = 150, bg = "white")
print(as_tibble(rates))
cat("Saved", path, "\n")
