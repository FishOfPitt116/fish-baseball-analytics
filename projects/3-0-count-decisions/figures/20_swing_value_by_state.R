# Article figure: the league-average value of swinging at a 3-0 strike (S) in
# each of the 24 base-out states.
#
# The prefix says which step's data it draws: output/green_light_states.csv,
# built by step 20 (S is the strike's value plus the gain from swinging).
# Writes output/figures/swing_value_by_state.png.
#   Rscript projects/3-0-count-decisions/figures/20_swing_value_by_state.R

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
suppressMessages(library(tidyverse))

project_dir <- rprojroot::find_package_root_file("projects", "3-0-count-decisions")
source(file.path(project_dir, "figures", "theme.R"))

data_path <- file.path(project_dir, "output", "green_light_states.csv")
if (!file.exists(data_path)) {
  stop("Run projects/3-0-count-decisions/20_green_light.R first.", call. = FALSE)
}
bases <- c("___" = "Empty", "1__" = "1st", "_2_" = "2nd", "__3" = "3rd", "12_" = "1st & 2nd",
           "1_3" = "1st & 3rd", "_23" = "2nd & 3rd", "123" = "Loaded")
cells <- read_csv(data_path, show_col_types = FALSE) |>
  separate(state, c("code", "outs"), sep = " ") |>
  mutate(S = value_if_strike + gain, base = factor(bases[code], levels = rev(bases)))
stopifnot(!anyNA(cells$base))

# Red below zero, white at zero, green above, each side running to its own
# extreme, so the shades show how far a cell is from neutral in its own direction.
low <- min(cells$S)
high <- max(cells$S)
cells <- mutate(cells, strength = if_else(S < 0, S / low, S / high))

chart <- ggplot(cells, aes(outs, base, fill = S)) +
  geom_tile(colour = "#e4e4e4", linewidth = 1) +
  geom_text(aes(label = if_else(abs(S) < 0.0005, "0.000", sprintf("%+.3f", S)), colour = abs(strength) > 0.65), size = 4.2) +
  scale_fill_gradientn(colours = c("#c8554c", "white", "#3f9b58"), values = scales::rescale(c(low, 0, high)), limits = c(low, high), guide = "none") +
  scale_colour_manual(values = c("TRUE" = "white", "FALSE" = text_dark), guide = "none") +
  scale_x_discrete(position = "top") +
  labs(
    title = "League Average S per 3-0 Situation",
    x = "Outs", y = NULL
  ) +
  theme_figure() +
  theme(panel.grid = element_blank(), axis.text = element_text(colour = text_dark, size = 12),
        axis.title.x = element_text(size = 11))

figures_out <- file.path(project_dir, "output", "figures")
dir.create(figures_out, recursive = TRUE, showWarnings = FALSE)
path <- file.path(figures_out, "swing_value_by_state.png")
ggsave(path, chart, width = 6.5, height = 5.6, dpi = 150, bg = "white")
cat("Saved", path, "\n")
