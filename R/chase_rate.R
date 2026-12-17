# How much more or less than the league a batter chases, from several counts, against what a
# league-average batter would have chased on the same balls.

# `stats`: one row per batter, season and count group (`chases`, `expected`); `k` is an
# average batter's weight in expected chases. No history means ratio 1.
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
