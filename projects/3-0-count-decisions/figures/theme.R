# Shared by the article figures in this folder: colors, the base theme, the key
# drawn on the footnote's row, and the numbers behind simple charts. Each figure
# script sources this file.

# Red = took, green = swung, as in step 2's pie charts.
take_red <- "#a8231c"
swing_green <- "#4cc469"
swing_green_dark <- "#2e8b47"
text_dark <- "#191919"
text_muted <- "#666666"

theme_figure <- function(base_size = 13) {
  ggplot2::theme_minimal(base_size = base_size) +
    ggplot2::theme(
      plot.title = ggplot2::element_text(face = "bold", colour = text_dark),
      plot.title.position = "plot",
      plot.caption = ggplot2::element_text(colour = text_muted, hjust = 0, size = 9,
                                           margin = ggplot2::margin(t = 7)),
      plot.background = ggplot2::element_rect(fill = "white", colour = NA),
      plot.margin = ggplot2::margin(8, 8, 8, 8),
      panel.grid.minor = ggplot2::element_blank()
    )
}

# Adds a shaded-swatch key at the bottom right, on the same row as the chart's
# footnote (its caption), so it stays there at any image size. Returns a gtable:
# save it with ggsave(), or draw it with grid::grid.draw().
add_footnote_key <- function(plot, label, fill, alpha = 0.25) {
  table <- ggplot2::ggplotGrob(plot)
  caption <- table$layout[table$layout$name == "caption", ]
  if (inherits(table$grobs[[which(table$layout$name == "caption")]], "zeroGrob")) {
    stop("The chart needs a footnote (a caption) to put the key beside.", call. = FALSE)
  }
  style <- grid::gpar(fontsize = 9, col = text_muted)
  text <- grid::textGrob(label, x = grid::unit(1, "npc"), y = grid::unit(0, "npc"),
                         just = c("right", "bottom"), gp = style)
  swatch <- grid::rectGrob(
    x = grid::unit(1, "npc") - grid::grobWidth(text) - grid::unit(5, "pt"),
    y = grid::unit(0, "npc") - grid::unit(1, "pt"),
    width = grid::unit(22, "pt"), height = grid::unit(10, "pt"),
    just = c("right", "bottom"),
    gp = grid::gpar(fill = fill, alpha = alpha, col = NA)
  )
  gtable::gtable_add_grob(table, grid::grobTree(swatch, text), t = caption$t, l = caption$l,
                          r = caption$r, clip = "off", name = "footnote_key")
}

# Each season's share of 3-0 pitches swung at, with a 95% interval.
swing_rate_by_season <- function(pitches) {
  seasons <- sort(unique(pitches$season))
  n <- vapply(seasons, function(s) sum(pitches$season == s), integer(1))
  swings <- vapply(seasons, function(s) as.integer(sum(pitches$swung_3_0[pitches$season == s])),
                   integer(1))
  interval <- mapply(function(x, size) stats::prop.test(x, size)$conf.int[1:2], swings, n)
  data.frame(season = seasons, n = n, swings = swings, rate = swings / n,
             lo = interval[1, ], hi = interval[2, ])
}
