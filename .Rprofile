# Runs when R starts in this folder (for example, opening the RStudio project).
# It loads the fishball helper functions only. No data is loaded until a
# project calls a loader such as retro_plays() or lahman_tbl().
if (interactive() && requireNamespace("pkgload", quietly = TRUE)) {
  pkgload::load_all(quiet = TRUE)
  message("fishball loaded. Data loaders: lahman_tbl(), retro_gamelogs(), retro_plays()")
}
