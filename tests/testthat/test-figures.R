# Helpers behind the article figures in projects/3-0-count-decisions/figures/.

figures_dir <- rprojroot::find_package_root_file("projects", "3-0-count-decisions", "figures")

load_figure_helpers <- function() {
  skip_if_not(dir.exists(dirname(figures_dir)), "project folders are not available")
  # Measuring text needs a graphics device; don't let it write Rplots.pdf.
  grDevices::pdf(NULL)
  withr::defer(grDevices::dev.off(), envir = parent.frame())
  env <- new.env()
  sys.source(file.path(figures_dir, "theme.R"), envir = env)
  env
}

test_that("swing_rate_by_season() gives each season's share of swings with an interval", {
  h <- load_figure_helpers()
  pitches <- data.frame(season = rep(c(2017L, 2016L), c(200, 100)),
                        swung_3_0 = c(rep(1:0, c(20, 180)), rep(1:0, c(25, 75))))
  s <- h$swing_rate_by_season(pitches)
  expect_equal(s$season, c(2016L, 2017L))
  expect_equal(s$n, c(100L, 200L))
  expect_equal(s$swings, c(25L, 20L))
  expect_equal(s$rate, c(0.25, 0.10))
  expect_true(all(s$lo < s$rate & s$rate < s$hi))
})

test_that("add_footnote_key() puts the key on the footnote's row", {
  h <- load_figure_helpers()
  p <- ggplot2::ggplot() + ggplot2::labs(caption = "* a note")
  g <- h$add_footnote_key(p, "95% interval", "#4cc469")
  caption <- g$layout[g$layout$name == "caption", ]
  key <- g$layout[g$layout$name == "footnote_key", ]
  expect_equal(nrow(key), 1)
  expect_equal(key$t, caption$t)
  expect_equal(key$r, caption$r)
})

test_that("add_footnote_key() stops when the chart has no footnote", {
  h <- load_figure_helpers()
  expect_error(h$add_footnote_key(ggplot2::ggplot(), "95% interval", "#4cc469"), "footnote")
})
