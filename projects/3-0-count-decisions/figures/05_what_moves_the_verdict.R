# Article figure: which input the league-average take-or-swing answer leans on.
#
# The prefix says which step's data it draws: output/league_sensitivity.csv,
# built by step 5. Writes output/figures/what_moves_the_verdict.png.
#   Rscript projects/3-0-count-decisions/figures/05_what_moves_the_verdict.R

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
suppressMessages(library(tidyverse))

project_dir <- rprojroot::find_package_root_file("projects", "3-0-count-decisions")
source(file.path(project_dir, "figures", "theme.R"))

data_path <- file.path(project_dir, "output", "league_sensitivity.csv")
if (!file.exists(data_path)) {
  stop("Run projects/3-0-count-decisions/05_league_average_decision.R first.", call. = FALSE)
}
moved <- read_csv(data_path, show_col_types = FALSE) |>
  arrange(width) |>
  mutate(row = row_number())

# Row names: the variable as the article writes it, then a few words.
row_names <- as.expression(lapply(seq_len(nrow(moved)), function(i) {
  if (moved$input[i] == "state") {
    bquote("Situation:" ~ .(moved$description[i]))
  } else {
    bquote(italic(.(moved$variable[i])) * ":" ~ .(moved$description[i]))
  }
}))

# A box is red where taking is ahead and green where swinging is, in lighter
# shades than the other charts, since these fill large areas.
boxes <- bind_rows(
  moved |> filter(p25 < 0) |> mutate(from = p25, to = pmin(p75, 0), side = "take"),
  moved |> filter(p75 > 0) |> mutate(from = pmax(p25, 0), to = p75, side = "swing")
)
half <- 0.3

chart <- ggplot(moved) +
  geom_vline(xintercept = 0, colour = text_muted, linewidth = 0.5) +
  geom_segment(aes(x = p05, xend = p25, y = row, yend = row), colour = text_muted) +
  geom_segment(aes(x = p75, xend = p95, y = row, yend = row), colour = text_muted) +
  geom_segment(aes(x = p05, xend = p05, y = row - half / 2, yend = row + half / 2), colour = text_muted) +
  geom_segment(aes(x = p95, xend = p95, y = row - half / 2, yend = row + half / 2), colour = text_muted) +
  geom_rect(data = boxes, aes(xmin = from, xmax = to, ymin = row - half, ymax = row + half, fill = side)) +
  geom_segment(aes(x = median, xend = median, y = row - half, yend = row + half), colour = text_dark, linewidth = 0.8) +
  scale_fill_manual(values = c(take = "#e8928a", swing = "#8ecf9c"), breaks = c("take", "swing"),
                    labels = c("Take is better", "Green light is better"), name = NULL) +
  scale_y_continuous(breaks = moved$row, labels = row_names) +
  labs(
    title = "Impact of Each Variable on the 3-0 Decision",
    x = "Green light minus auto-take (runs per pitch)",
    y = NULL
  ) +
  theme_figure() +
  theme(
    panel.grid.major.y = element_blank(), axis.title.x = element_text(size = 11, margin = margin(t = 10)),
    # Below everything, in the image's bottom left corner.
    legend.position = "bottom", legend.location = "plot", legend.justification = "left",
    legend.key.size = grid::unit(10, "pt"), legend.text = element_text(size = 10, colour = text_muted),
    legend.margin = margin(0, 0, 0, 0), legend.box.spacing = grid::unit(6, "pt")
  )

figures_out <- file.path(project_dir, "output", "figures")
dir.create(figures_out, recursive = TRUE, showWarnings = FALSE)
path <- file.path(figures_out, "what_moves_the_verdict.png")
ggsave(path, chart, width = 9, height = 4.8, dpi = 150, bg = "white")
cat("Saved", path, "\n")
