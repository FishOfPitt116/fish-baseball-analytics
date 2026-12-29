# Step 6: charts of the comparison with Savant's Outs Above Average.
# Writes output/oae_vs_oaa_scatter.png and output/correlation_by_position.png.

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
library(tidyverse)

out_dir <- file.path(rprojroot::find_package_root_file(), "projects", "outs-above-expected", "output")
for (f in c("oaa_check_players.parquet", "oaa_check.csv")) {
  if (!file.exists(file.path(out_dir, f))) stop("Run 05_oaa_check.R first.", call. = FALSE)
}

positions <- c("1B", "2B", "3B", "SS", "LF", "CF", "RF")
ink <- "#191919"
ink_2 <- "#666666"
grid <- "#e6e6e6"
series <- c(coarse = "#257de0", rich = "#f47230", naive = "#00b894")
labels <- c(coarse = "Coarse (minor-league inputs)", rich = "Rich (adds Statcast measurements)", naive = "Counting outs")

theme_chart <- theme_minimal(base_size = 12) +
  theme(
    text = element_text(colour = ink),
    axis.text = element_text(colour = ink_2),
    panel.grid.major = element_line(colour = grid, linewidth = 0.4),
    panel.grid.minor = element_blank(),
    plot.title = element_text(face = "bold"),
    plot.subtitle = element_text(colour = ink_2),
    plot.caption = element_text(colour = ink_2, hjust = 0),
    strip.text = element_text(face = "bold", size = 12),
    legend.position = "top", legend.justification = "left"
  )

# 1. Coarse OAE against OAA, one panel per position.
players <- arrow::read_parquet(file.path(out_dir, "oaa_check_players.parquet")) |>
  filter(savant_opps >= 150) |>
  mutate(position = factor(position, positions))
results <- read_csv(file.path(out_dir, "oaa_check.csv"), show_col_types = FALSE) |>
  filter(sample == "2016-2025")
r_labels <- results |>
  filter(rating == "coarse") |>
  mutate(position = factor(position, positions), label = sprintf("r = %.2f", r))

scatter <- ggplot(players, aes(c_oaa, c_coarse)) +
  geom_hline(yintercept = 0, colour = ink_2, linewidth = 0.3) +
  geom_vline(xintercept = 0, colour = ink_2, linewidth = 0.3) +
  geom_point(aes(size = savant_opps), colour = series[["coarse"]], alpha = 0.35, stroke = 0) +
  geom_smooth(method = "lm", formula = y ~ x, mapping = aes(weight = savant_opps), se = FALSE, colour = ink, linewidth = 0.6) +
  geom_text(data = r_labels, aes(x = -Inf, y = Inf, label = label), hjust = -0.15, vjust = 1.6, colour = ink, size = 3.8, inherit.aes = FALSE) +
  facet_wrap(~position, nrow = 2) +
  scale_size_area(max_size = 3, name = "Savant opportunities") +
  labs(
    title = "Coarse outs above expected against Savant's Outs Above Average",
    subtitle = "One point per player, season and position, 2016-2025, 150+ opportunities. Both centered within position and season.",
    x = "Savant OAA, centered", y = "Coarse OAE, centered",
    caption = "Line: fit weighted by opportunities. r: correlation weighted by opportunities. Source: Statcast and Baseball Savant (MLB Advanced Media)."
  ) +
  theme_chart
ggsave(file.path(out_dir, "oae_vs_oaa_scatter.png"), scatter, width = 12, height = 7, dpi = 200, bg = "white")

# 2. Correlation with OAA by position, three ratings, against the 0.70 pass line.
bars <- results |>
  filter(rating %in% names(series)) |>
  mutate(position = factor(position, positions), rating = factor(rating, names(series)))

corr <- ggplot(bars, aes(position, r, fill = rating)) +
  geom_col(position = position_dodge(width = 0.8), width = 0.75, colour = "white", linewidth = 0.6) +
  geom_errorbar(aes(ymin = r_lo, ymax = r_hi), position = position_dodge(width = 0.8), width = 0, colour = ink_2, linewidth = 0.4) +
  geom_hline(yintercept = 0.70, colour = ink, linewidth = 0.5, linetype = "dashed") +
  annotate("text", x = 0.45, y = 0.72, label = "Pass line, 0.70 (1B not judged)", hjust = 0, vjust = 0, colour = ink, size = 3.6) +
  scale_fill_manual(values = series, labels = labels, name = NULL) +
  scale_y_continuous(limits = c(0, 0.9), breaks = seq(0, 0.9, 0.1), expand = expansion(mult = c(0, 0.02))) +
  labs(
    title = "Only center field reaches the pass line",
    subtitle = "Correlation with centered Savant OAA, weighted by opportunities, 2016-2025, players with 150+ opportunities. Bars: 90% intervals.",
    x = NULL, y = "Correlation with OAA",
    caption = "In the infield even the rich model falls short, so the weak link is how blame is assigned, not the inputs. Source: Statcast and Baseball Savant (MLB Advanced Media)."
  ) +
  theme_chart +
  theme(panel.grid.major.x = element_blank())
ggsave(file.path(out_dir, "correlation_by_position.png"), corr, width = 11, height = 6, dpi = 200, bg = "white")

cat("Wrote oae_vs_oaa_scatter.png and correlation_by_position.png\n")
