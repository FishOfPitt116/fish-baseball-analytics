# What a hitter's quality does to the chances of each swing result, learned from
# swings at strikes in every count and applied to 3-0.

#' Fit the swing adjustment
#'
#' A multinomial regression of the swing's result on a level for each count and a
#' smooth effect of hitter quality (a natural spline), fitted on swings from
#' every count. Each count keeps its own baseline, so what other counts' swings
#' teach is only how quality moves the results.
#'
#' @param swings Swings at strikes with `result` and `count_pre`; at least one
#'   must be a 3-0 swing.
#' @param quality A quality score for each swing, from [hitter_quality()].
#' @param df Degrees of freedom of the spline.
#' @return A model for [predict_swing_adjustment()], with `center` (the average
#'   quality of 3-0 swingers).
#' @export
fit_swing_adjustment <- function(swings, quality, df = 4) {
  check_has_cols(swings, c("result", "count_pre"))
  if (!any(swings$count_pre == "3-0")) stop("The swings include no 3-0 swing to centre on.", call. = FALSE)
  basis <- splines::ns(quality, df = df)
  counts <- sort(setdiff(unique(swings$count_pre), "3-0"))
  design <- cbind(unclass(basis), count_dummies(swings$count_pre, counts))
  colnames(design)[seq_len(df)] <- paste0("q", seq_len(df))
  rates <- function(count) {
    r <- swings$result[swings$count_pre == count]
    as.numeric(table(factor(r, levels = swing_results))) / length(r)
  }
  all_counts <- sort(unique(swings$count_pre))
  list(
    basis = basis, counts = counts, df = df, chances = fit_result_chances(design, swings$result),
    league = stats::setNames(lapply(all_counts, rates), all_counts),
    centers = vapply(all_counts, function(count) mean(quality[swings$count_pre == count]), numeric(1)),
    center = mean(quality[swings$count_pre == "3-0"])
  )
}

adjust_design <- function(model, quality, count) {
  basis <- unclass(stats::predict(model$basis, quality))
  colnames(basis) <- paste0("q", seq_len(model$df))
  cbind(basis, count_dummies(rep(count, length(quality)), model$counts))
}

#' A hitter's result chances on a swing at a strike
#'
#' The league's rates in `count` moved on the log-odds scale by what hitter
#' quality does to each result, centred so a hitter of that count's average
#' quality gets exactly the league's rates (no adjustment).
#'
#' @param model From [fit_swing_adjustment()].
#' @param quality Quality scores, one per hitter.
#' @param count The count to predict for, `"3-0"` by default.
#' @return A matrix with a row per hitter and a column per [swing_results], each
#'   row summing to 1.
#' @export
predict_swing_adjustment <- function(model, quality, count = "3-0") {
  if (!count %in% names(model$league)) stop("The model has no swings in count ", count, ".", call. = FALSE)
  logp <- function(q) log(predict_result_chances(model$chances, adjust_design(model, q, count)))
  shift <- logp(quality) - matrix(logp(model$centers[[count]]), length(quality), length(swing_results), byrow = TRUE)
  shift[!is.finite(shift)] <- 0
  z <- sweep(shift, 2, log(model$league[[count]]), "+")
  z[is.nan(z)] <- -Inf
  p <- exp(z - apply(z, 1, max))
  colnames(p) <- swing_results
  p / rowSums(p)
}

#' The value of a swing at a strike, for each hitter and state
#'
#' @param chances Result chances from [predict_swing_adjustment()].
#' @param state The base-out state of each row.
#' @param prices What each result is worth in each state (`state`, `result`,
#'   `value`, as step 13 saves them).
#' @return `S`, runs gained from 3-0, one number per row.
#' @export
adjusted_S <- function(chances, state, prices) {
  value <- matrix(NA_real_, length(state), length(swing_results), dimnames = list(NULL, swing_results))
  for (r in swing_results) {
    p <- prices[prices$result == r, ]
    value[, r] <- p$value[match(state, p$state)]
  }
  if (anyNA(value[, colSums(chances) > 0, drop = FALSE])) stop("Some states have no price.", call. = FALSE)
  value[is.na(value)] <- 0
  rowSums(chances * value)
}
