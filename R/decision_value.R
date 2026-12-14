#' Compare an automatic take with a green light on a 3-0 pitch
#'
#' An automatic take is a called strike or a walk. A green light swings at every
#' pitch in the zone and chases some of the others. All values are runs gained
#' or lost from the 3-0 count.
#'
#' @param p Chance the pitch is in the zone.
#' @param value_if_strike,value_if_ball Taking a strike, and ball four, from
#'   [add_take_values()].
#' @param swing_value Swinging at a pitch in the zone.
#' @param chase_rate Chance of swinging at a pitch outside the zone.
#' @param chase_value Swinging at a pitch outside the zone.
#' @return A tibble with `take`, `green_light` and `difference` (green light
#'   minus take, so positive favors the green light). Arguments are recycled.
#' @export
compare_decisions <- function(p, value_if_strike, value_if_ball, swing_value, chase_rate, chase_value) {
  take <- p * value_if_strike + (1 - p) * value_if_ball
  green_light <- p * swing_value + (1 - p) * (chase_rate * chase_value + (1 - chase_rate) * value_if_ball)
  tibble::tibble(take = take, green_light = green_light, difference = green_light - take)
}

#' What a kind of swing is worth on 3-0, by base-out state
#'
#' Prices how often each result happened, across all states, with what that
#' result is worth in each state. Steadier than averaging the swings seen in
#' each state, which are few.
#'
#' @param result Swing results (from [swing_result()]).
#' @param prices Output of [price_swing_results()].
#' @return A tibble with `state` and `value` (runs from the 3-0 count). A result
#'   never seen in a state is priced as a foul or miss there.
#' @export
price_results_by_state <- function(result, prices) {
  rates <- as.numeric(table(factor(result, levels = swing_results))) / sum(!is.na(result))
  states <- unique(prices$state)
  value <- vapply(states, function(s) {
    at <- prices[prices$state == s, ]
    v <- at$value[match(swing_results, at$result)]
    v[is.na(v)] <- v[swing_results == "foul_or_miss"]
    sum(rates * v)
  }, numeric(1))
  tibble::tibble(state = states, value = unname(value))
}

#' The chase rate at which a green light and an automatic take come out even
#'
#' @param p Chance the pitch is in the zone.
#' @param gain Swinging at a strike, less taking it.
#' @param cost Chasing a ball, less taking it (below zero when chasing hurts).
#' @return The chase rate, between 0 and 1: the green light is ahead below it. 0
#'   when swinging at strikes gains nothing. Arguments are recycled.
#' @export
break_even_chase <- function(p, gain, cost) {
  n <- max(length(p), length(gain), length(cost))
  p <- rep_len(p, n)
  gain <- rep_len(gain, n)
  cost <- rep_len(cost, n)
  even <- ifelse(cost < 0, pmin(p * gain / ((1 - p) * -cost), 1), 1)
  ifelse(gain > 0, even, 0)
}
