# How much more or less than the league a batter chases, from several counts.
#
# Counts differ a lot in how often anyone chases, so a batter is measured by
# chases against what a league-average batter would have chased on the same
# balls. The level a green light would bring is then a separate choice.

# `stats`: one row per batter, season and count group, with `chases` and
# `expected`. Only the `window` seasons before `season` are used. A group's
# weight scales its pitches; `k` is the weight of an average batter, in expected
# chases. A batter with nothing to go on is average (ratio 1).
chase_ratio <- function(stats, season, weights, k, window = 3) {
  history <- stats[stats$season < season & stats$season >= season - window, ]
  w <- unname(weights[history$group])
  w[is.na(w)] <- 0
  history$chases <- history$chases * w
  history$expected <- history$expected * w
  total <- dplyr::summarise(history, chases = sum(.data$chases), expected = sum(.data$expected), .by = "batter")
  total$ratio <- (total$chases + k) / (total$expected + k)
  total$ratio[total$expected + k == 0] <- 1
  total[c("batter", "ratio")]
}
