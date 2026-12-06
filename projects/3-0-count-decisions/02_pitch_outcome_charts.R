# 3-0 count decisions, step 2: pie charts of what happens on the 3-0 pitch.
#
#   1. Took vs swung
#   2. Result of the 3-0 pitch when the batter took it
#   3. Result of the 3-0 pitch when the batter swung
#
# Reads output/three_oh_pas.parquet (built by step 1) and writes three PNGs
# to output/. Run from anywhere in the repo:
#   Rscript projects/3-0-count-decisions/02_pitch_outcome_charts.R

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
suppressMessages(library(tidyverse))

out_dir <- rprojroot::find_package_root_file("projects", "3-0-count-decisions", "output")
data_path <- file.path(out_dir, "three_oh_pas.parquet")
if (!file.exists(data_path)) {
  stop("Run projects/3-0-count-decisions/01_build_dataset.R first to build the dataset.", call. = FALSE)
}
three_oh <- arrow::read_parquet(data_path)

# Red = took, green = swung. Each breakdown uses shades of its decision's color.
# The red is darker than the green so the pair stays distinct for colorblind
# readers, and the key names every shade.
take_red <- "#a8231c"
swing_green <- "#4cc469"

# Foul tips (T) and foul bunts (L) count as fouls, and missed bunt attempts
# (M) as swinging strikes: at 3-0, each moves the count to 3-1 the same way.
pitch_result <- c(
  C = "Called strike", B = "Ball", H = "Hit by pitch",
  X = "Put in play", F = "Foul", T = "Foul", L = "Foul",
  S = "Swinging strike", M = "Swinging strike"
)

# A pie with each slice's share and count printed on it, and a key naming the
# slices to the right. Slices under 5% are labeled just outside the pie.
pie_chart <- function(counts, fills, title) {
  counts <- counts |>
    mutate(
      share = n / sum(n),
      label = sprintf("%.1f%%\n(%s)", 100 * share, scales::comma(n)),
      end = cumsum(share),
      mid = end - share / 2,
      outside = share < 0.05,
      text_col = if_else(group %in% names(fills)[fills_dark(fills)], "white", "#191919")
    )
  # The white gaps between slices are drawn as straight lines from the center
  # out, with flat ends, so none of them pokes past the center point (slice
  # outlines would, where their corners meet there).
  dividers <- tibble(y = 1 - c(0, head(counts$end, -1)))
  ggplot(counts, aes(x = 1, y = share, fill = group)) +
    geom_col(width = 1, colour = NA) +
    geom_segment(
      data = dividers, inherit.aes = FALSE,
      aes(x = 0.5, xend = 1.5, y = y, yend = y),
      colour = "white", linewidth = 0.9, lineend = "butt"
    ) +
    geom_text(
      data = filter(counts, !outside),
      aes(x = 1.15, y = 1 - mid, label = label, colour = text_col),
      size = 4.2, lineheight = 0.95
    ) +
    geom_segment(
      data = filter(counts, outside),
      aes(x = 1.5, xend = 1.6, y = 1 - mid, yend = 1 - mid),
      colour = "#666666", linewidth = 0.4
    ) +
    geom_text(
      data = filter(counts, outside),
      aes(x = 1.66, y = 1 - mid, label = label),
      colour = "#191919", size = 3.8, lineheight = 0.95, hjust = 0
    ) +
    scale_y_continuous(trans = "reverse") +
    scale_x_continuous(limits = c(0.5, 1.8)) +
    scale_fill_manual(values = fills, breaks = names(fills), name = NULL) +
    scale_colour_identity() +
    coord_polar(theta = "y", start = 0, direction = -1, clip = "off") +
    labs(title = title) +
    theme_void(base_size = 14) +
    theme(
      plot.title.position = "plot",
      plot.title = element_text(face = "bold", colour = "#191919", margin = margin(b = 8)),
      legend.position = "right",
      legend.text = element_text(colour = "#191919", size = 13),
      legend.key.size = unit(0.9, "cm"),
      legend.margin = margin(l = 24),
      plot.background = element_rect(fill = "white", colour = NA),
      plot.margin = margin(16, 16, 16, 16)
    )
}

# Which fills are dark enough to need white text.
fills_dark <- function(fills) {
  rgb <- grDevices::col2rgb(fills) / 255
  lum <- 0.2126 * rgb[1, ] + 0.7152 * rgb[2, ] + 0.0722 * rgb[3, ]
  lum < 0.45
}

save_chart <- function(plot, name) {
  path <- file.path(out_dir, name)
  ggsave(path, plot, width = 8.5, height = 6, dpi = 150, bg = "white")
  message("Saved ", path)
}

# 1. Took vs swung --------------------------------------------------------------

decisions <- three_oh |>
  count(group = if_else(swung_3_0 == 1, "Swung", "Took")) |>
  mutate(group = factor(group, levels = c("Took", "Swung"))) |>
  arrange(group)

save_chart(
  pie_chart(decisions, c(Took = take_red, Swung = swing_green), "Took vs. swung on 3-0"),
  "pie_1_took_vs_swung.png"
)

# 2. Result when the batter took the 3-0 pitch -------------------------------------

took <- three_oh |>
  filter(swung_3_0 == 0) |>
  count(group = pitch_result[pitch_3_0]) |>
  mutate(group = factor(group, levels = c("Called strike", "Ball", "Hit by pitch"))) |>
  arrange(group)

save_chart(
  pie_chart(
    took,
    c("Called strike" = take_red, "Ball" = "#e0877d", "Hit by pitch" = "#f3c4be"),
    "Result when taking on 3-0"
  ),
  "pie_2_took_results.png"
)

# 3. Result when the batter swung at the 3-0 pitch ---------------------------------

swung <- three_oh |>
  filter(swung_3_0 == 1) |>
  count(group = pitch_result[pitch_3_0]) |>
  mutate(group = factor(group, levels = c("Put in play", "Foul", "Swinging strike"))) |>
  arrange(group)

save_chart(
  pie_chart(
    swung,
    c(
      "Put in play" = "#1f7a3a", "Foul" = swing_green, "Swinging strike" = "#a6e0b4"
    ),
    "Result when swinging on 3-0"
  ),
  "pie_3_swung_results.png"
)

# Numbers behind the charts.
for (tbl in list(decisions, took, swung)) {
  print(mutate(tbl, share = sprintf("%.1f%%", 100 * n / sum(n))))
}
