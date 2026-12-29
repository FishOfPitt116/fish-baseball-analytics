# Who is responsible for each batted ball: the fielder who made the out or the
# error, or, for a hit, the positions that usually make outs where it went.

#' Share of outs made by each position, by zone
#'
#' Among outs, the share fielded first by each position (`hit_location`) in each
#' zone. A cell with fewer than `min_outs` outs borrows from a wider group: the
#' same cell over all seasons, then over both batter hands, then the spray bin
#' alone (rings pooled).
#'
#' @param outs Outs, with `season`, `stand`, `bb_type`, `zone` and
#'   `hit_location`.
#' @param min_outs Fewest outs a cell needs to stand on its own.
#' @param balls Balls whose cells need shares (all balls in play, hits
#'   included), with `season`, `stand`, `bb_type` and `zone`. Defaults to
#'   `outs`. A cell where no out was ever made gets the shares of a wider group.
#' @return A tibble with `season`, `stand`, `bb_type`, `zone`, `position`,
#'   `share` and `level` (which group the shares came from: `"season"`,
#'   `"all_seasons"`, `"both_hands"` or `"spray_bin"`), with shares summing to 1
#'   in every season, hand, ball type and zone seen in `balls`, as long as
#'   outs were made somewhere in its spray bin for that ball type.
#' @export
zone_shares <- function(outs, min_outs = 30, balls = outs) {
  outs <- outs[!is.na(outs$hit_location) & !is.na(outs$zone), ]
  outs$spray <- zone_spray(outs$zone)
  levels <- list(
    season = c("season", "stand", "bb_type", "zone"),
    all_seasons = c("stand", "bb_type", "zone"),
    both_hands = c("bb_type", "zone"),
    spray_bin = c("bb_type", "spray")
  )
  tally <- lapply(levels, function(by) {
    n <- dplyr::count(outs, dplyr::across(dplyr::all_of(c(by, "hit_location"))), name = "n")
    n <- dplyr::mutate(n, total = sum(.data$n), share = .data$n / .data$total, .by = dplyr::all_of(by))
    dplyr::rename(n, position = "hit_location")
  })
  balls <- balls[!is.na(balls$zone), ]
  balls$spray <- zone_spray(balls$zone)
  cells <- dplyr::distinct(balls, .data$season, .data$stand, .data$bb_type, .data$zone, .data$spray)
  cells$level <- NA_character_
  for (lv in names(levels)) {
    by <- levels[[lv]]
    totals <- dplyr::distinct(tally[[lv]][, c(by, "total")])
    hit <- dplyr::left_join(cells, totals, by = by)
    pick <- is.na(cells$level) & !is.na(hit$total) & (hit$total >= min_outs | lv == "spray_bin")
    cells$level[pick] <- lv
  }
  out <- lapply(names(levels), function(lv) {
    by <- levels[[lv]]
    dplyr::inner_join(cells[cells$level == lv, ], tally[[lv]], by = by, relationship = "many-to-many")
  })
  out <- dplyr::bind_rows(out)
  out$position <- as.integer(out$position)
  tibble::as_tibble(out[, c("season", "stand", "bb_type", "zone", "position", "share", "level")])
}

#' Responsible positions for each ball in play
#'
#' - An **out** belongs to the fielder who first touched the ball
#'   (`hit_location`), share 1.
#' - An **error**, or a **fielder's choice with no out**, belongs to the
#'   fielder who touched it, share 1: he had the ball and didn't get an out.
#' - A **hit** is split across positions by the shares of outs in its zone, from
#'   [zone_shares()]. So is an error or fielder's choice with no `hit_location`.
#'
#' @param balls Balls in play with `out`, `events`, `hit_location`, `season`,
#'   `stand`, `bb_type`, `zone` and the `key` columns.
#' @param shares From [zone_shares()].
#' @param key Columns that identify a ball.
#' @return A tibble with one row per ball and responsible position: `key`,
#'   `position`, `share` and `kind` (`"out"`, `"touched"` or `"zone"`). Shares
#'   sum to 1 for every ball whose zone has shares.
#' @export
ball_opportunities <- function(balls, shares, key = c("game_pk", "at_bat_number", "pitch_number")) {
  touched <- !is.na(balls$hit_location) & (balls$out | balls$events %in% c("field_error", "fielders_choice"))
  direct <- tibble::tibble(
    balls[touched, key],
    position = as.integer(balls$hit_location[touched]),
    share = 1,
    kind = ifelse(balls$out[touched], "out", "touched")
  )
  zoned <- balls[!touched, c(key, "season", "stand", "bb_type", "zone")]
  zoned <- dplyr::inner_join(zoned, shares[, c("season", "stand", "bb_type", "zone", "position", "share")],
    by = c("season", "stand", "bb_type", "zone"), relationship = "many-to-many"
  )
  zoned <- tibble::tibble(zoned[, key], position = zoned$position, share = zoned$share, kind = "zone")
  dplyr::bind_rows(direct, zoned)
}
