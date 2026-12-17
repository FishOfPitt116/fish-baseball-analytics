# Builds the demo app: the page plus the data it loads, from step results.
# It fits nothing. Needs green_light_states.csv and decision_by_batter_state.parquet
# (the green light step), the zone model and its 2025 matchups, all_pitches/, and 2025 Statcast pitches for each player's team, read
# from the data cache beside the results folder when there is one.
#
# Run from the repo, optionally naming the folder holding those two files:
#   Rscript projects/3-0-count-decisions/app/export_data.R [results folder]
# The site goes to output/app/. To look at it:
#   python3 -m http.server -d projects/3-0-count-decisions/output/app
# Tests for the page's math:  node --test projects/3-0-count-decisions/app/*.test.js

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)

project <- rprojroot::find_package_root_file("projects", "3-0-count-decisions")
source(file.path(project, "app", "build_data.R"))
args <- commandArgs(trailingOnly = TRUE)
results <- if (length(args) > 0) args[1] else file.path(project, "output")
need <- file.path(results, c(
  "decision_by_batter_state.parquet", "green_light_states.csv", "zone_model_final.rds",
  "decision_matchups_2025.parquet", "all_pitches"
))
if (!all(file.exists(need))) {
  stop("Missing ", paste(need[!file.exists(need)], collapse = ", "), ". Run the green light step first.", call. = FALSE)
}

# Another checkout's results come with its cached pitches: no need to download them.
cache <- file.path(results, "..", "..", "..", "data")
if (!nzchar(Sys.getenv("FISHBALL_DATA_DIR")) && dir.exists(cache)) Sys.setenv(FISHBALL_DATA_DIR = normalizePath(cache))
pitches <- statcast_pitches(
  2025, cols = c("batter", "pitcher", "game_date", "game_pk", "home_team", "away_team", "inning_topbot")
)
decisions <- arrow::read_parquet(need[1])
# Leave out batters with no earlier seasons unless they played regularly:
# pitchers and rookies who barely played would show as average hitters.
listed <- site_batters(decisions, pitches)
cat("Batters listed:", length(listed), "of", length(unique(decisions$batter)), "\n")
decisions <- decisions[decisions$batter %in% listed, ]
states <- readr::read_csv(need[2], show_col_types = FALSE)

# The pieces of the strike chance, for choosing a pitcher.
model <- readRDS(need[3])
pitchers <- arrow::read_parquet(need[4], col_select = c("pitcher", "pitcher_name"))
pitchers <- pitchers[!duplicated(pitchers$pitcher), ]
pitchers <- tibble::tibble(
  pitcher = as.character(pitchers$pitcher), name = pitchers$pitcher_name,
  p_throws = dplyr::coalesce(unname(model$throws[as.character(pitchers$pitcher)]), "R"),
  team = unname(latest_team(pitches, "pitcher")[as.character(pitchers$pitcher)])
)
# The rest of the situation, held at its average over 2025's 3-0 pitches.
seen <- arrow::open_dataset(need[5]) |>
  dplyr::filter(season == 2025, count_pre == "3-0") |>
  dplyr::select(score_margin, inning, n_thruorder_pitcher, pitcher_home) |>
  dplyr::collect()
situation <- list(
  season = 2025,
  score_margin = mean(pmin(pmax(seen$score_margin, -5), 5)), inning = mean(pmin(seen$inning, 10)),
  n_thruorder_pitcher = mean(pmin(pmax(seen$n_thruorder_pitcher, 1), 4)), pitcher_home = mean(seen$pitcher_home)
)
stands <- function(batter, p_throws) dplyr::coalesce(unname(model$stands[paste(batter, p_throws)]), "R")
zone <- zone_parts(
  function(rows) zone_chance(model, rows, level = NULL)$p,
  as.character(unique(decisions$batter)), pitchers, states$state, stands, situation
)

site <- file.path(project, "output", "app")
dir.create(site, recursive = TRUE, showWarnings = FALSE)
data <- build_app_data(decisions, states, latest_team(pitches, "batter"), zone, pitchers)
jsonlite::write_json(data, file.path(site, "data.json"), auto_unbox = TRUE, digits = NA)
pages <- file.path(project, "app", c("index.html", "style.css", "app.js", "formula.js", "picker.js", "player.js", "teams.js", "favicon.svg"))
invisible(file.copy(pages, site, overwrite = TRUE))
cat(length(data$batters), "batters,", length(data$pitchers), "pitchers,", round(file.size(file.path(site, "data.json")) / 1024), "KB of data, in", site, "\n")
