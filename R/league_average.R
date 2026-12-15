# Which part of the take-or-swing formula does the answer lean on most? Each
# input takes every player's value, one input at a time.

# Each player with enough pitches: how many, their average and its sampling
# variance (from the variance within players, pooled).
player_samples <- function(value, player, min_n) {
  by_player <- split(value, player)
  by_player <- by_player[lengths(by_player) >= min_n]
  n <- lengths(by_player)
  within <- sum(vapply(by_player, function(x) sum((x - mean(x))^2), numeric(1))) / (sum(n) - length(n))
  list(n = n, means = vapply(by_player, mean, numeric(1)), noise = within / n)
}

#' How much a stat really differs between players
#'
#' Players' averages spread out partly from real differences and partly from
#' luck in small samples. The luck (each player's sampling variance) is taken
#' out of the spread, leaving an estimate of the real one.
#'
#' @param value One number per pitch, such as 1 for a chase and 0 for a take.
#' @param player Who each pitch belongs to.
#' @param min_n Players with fewer pitches are left out of the spread.
#' @return A tibble with `mean` (over every pitch), `sd` (the real spread
#'   between players, 0 if luck explains it all) and `players`.
#' @export
player_spread <- function(value, player, min_n = 50) {
  s <- player_samples(value, player, min_n)
  between <- stats::var(s$means) - mean(s$noise)
  tibble::tibble(mean = mean(value), sd = sqrt(max(between, 0)), players = length(s$n))
}

#' Each player's value, spread as much as players really differ
#'
#' A player's average is pulled toward the others in proportion to how much of
#' it could be luck, then all are stretched so their spread matches
#' [player_spread()]'s. Plain averages would spread too wide, and pulled ones
#' alone too narrow.
#'
#' @inheritParams player_spread
#' @return One value per player with at least `min_n` pitches, named by player,
#'   centered on the average over every pitch.
#' @export
player_values <- function(value, player, min_n = 50) {
  s <- player_samples(value, player, min_n)
  spread <- player_spread(value, player, min_n)
  trust <- spread$sd^2 / (spread$sd^2 + s$noise)
  trust[is.nan(trust)] <- 0
  pulled <- trust * (s$means - mean(s$means))
  pulled <- pulled - mean(pulled)
  if (stats::sd(pulled) > 0) pulled <- pulled * spread$sd / stats::sd(pulled)
  spread$mean + pulled
}
