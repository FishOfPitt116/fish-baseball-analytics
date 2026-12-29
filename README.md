# fish-baseball-analytics

R baseball analytics: a small R package, `fishball`, of data loaders for Lahman,
Retrosheet and Statcast, and one folder per analysis under `projects/`. Each
analysis loads only the data it needs, through the loaders.

The first project, [`3-0-count-decisions`](projects/3-0-count-decisions/), asks
whether a 3-0 count should be an automatic take. Its findings are in a separate
write-up; the folder holds the code and an interactive take-or-swing page.

## Data loaders

| Function | Data | Rows | Cached? |
|---|---|---|---|
| `lahman_tbl(table, cols)` | One Lahman table, such as `"Batting"`, `"Pitching"` or `"People"`. `lahman_tables()` lists them. | Varies | No (comes with the `Lahman` package) |
| `retro_gamelogs(seasons, cols)` | Retrosheet game logs: one row per regular-season game, 1871 onward. | About 2,430 per modern season | Yes |
| `retro_plays(seasons, cols)` | Retrosheet play-by-play: one row per play, 1897 onward, including All-Star and postseason games (filter on `gametype`). | About 190,000 per modern season | Yes |
| `statcast_pitches(seasons, cols)` | Statcast: one row per regular-season pitch, 2015 onward, with all of Baseball Savant's columns (pitch type, speed, location, count, result, batted-ball data). | About 700,000 per season | Yes |
| `player_ids(cols)` | Every MLB player's IDs in each system (MLB/Statcast, Retrosheet, Baseball-Reference, FanGraphs) and their name, from the Chadwick Bureau register. | About 24,000 | Yes |
| `oaa_leaderboard(seasons, position, cols)` | Baseball Savant's Outs Above Average, 2016 onward: one row per fielder, season and position (`"all"`, `"1B"` ... `"RF"`; no catchers), with opportunities, directional and batter-hand splits, and success rates. | About 550 players a season, plus their rows at each position | Yes |

**Game state** (`R/game_state.R`), for Retrosheet play-by-play loaded with
`cols = union(your_cols, game_state_columns)`:
- `add_base_out_state(plays)`: runners on each base, a base code such as
  `"1_3"`, and a base-out state such as `"1_3 2"`, before and after each play.
- `add_runs_rest_of_inning(plays)`: runs from each play to the end of its
  half-inning (`runs_roi`), the half-inning's total, and whether it reached
  three outs. These are the ingredients of run expectancy.

**Run expectancy** (`R/run_expectancy.R`):
- `re_matrix(plays, by = NULL)`: expected runs to the end of the inning from
  each of the 24 base-out states, built from complete half-innings. Use
  `by = "season"` for one matrix per season.
- `add_run_values(rows, matrix)`: looks up run expectancy before and after each
  play and adds `re24`, the runs it added. Build the matrix from all plays,
  then apply it to any subset.

**Pitches and count-aware run expectancy** (`R/count_state.R`), for plays
loaded with `cols = union(your_cols, pitch_columns)`:
- `expand_pitches(plays)`: one row per pitch, with the count before and after
  it, swing or take, and the bases and outs when it was thrown.
- `re_count_matrix(pitches, by = NULL)`: expected runs for each base-out state
  and count (288 states).
- `add_pitch_run_values(pitches, matrix)`: the runs each pitch added or cost.

**Statcast game state** (`R/statcast_state.R`), for whole seasons of Statcast
pitches loaded with `cols = union(your_cols, statcast_state_columns)`:
- `statcast_game_state(pitches)`: adds the same columns as the Retrosheet
  helpers (base-out state, count before and after, swing or take, runs to the
  end of the inning, whether the half-inning finished), so `re_count_matrix()`
  and `add_pitch_run_values()` work on Statcast pitches too. For 2019 its
  count-aware matrix matches Retrosheet's to within 0.01 runs.
- `statcast_pitch_result(description)`: the same labels as `pitch_result()`
  (Ball, Called strike, Foul, ...).

Each loader takes:
- `seasons`: one season or a range, for example `2023` or `2015:2024`.
- `cols`: the columns to keep. Leave it out to get all of them.
- `refresh = TRUE`: download again even if the season is already cached.

The first time you ask for a Retrosheet season, it's downloaded and saved as a
Parquet file in `data/` (for example `data/retrosheet/plays/season=2023.parquet`).
After that, it's read from there, which takes about a second. `data/` is never
committed. Set the `FISHBALL_DATA_DIR` environment variable to keep the cache
somewhere else.

**Statcast** comes from Baseball Savant. `statcast_pitches()` first tries release
files the author keeps in a private GitHub repo (`FishOfPitt116/fishbaseball-statcast`,
seconds a season, with `FISHBALL_GITHUB_TOKEN` set to a token that can read it).
Without access it downloads the season from Savant directly instead: one request
at a time, about 30-40 minutes a season, once, and it needs the `baseballr`
package. `FISHBALL_STATCAST_REPO` points the loader at a different repo of
release files. Statcast data belongs to MLB Advanced Media: never commit it or
publish the files. Player IDs in Statcast are MLB IDs, not Retrosheet IDs.

**Outs Above Average** also comes from Baseball Savant, eight small requests a
season about 5 seconds apart, the first time it's asked for. A player who played
more than one position has a row for each, plus his total (`position == "all"`);
compare a rating built at one position with that position's rows. OAA is a
whole number, measured against league-wide expected outs, so the players at one
position needn't sum to zero. Savant revises past seasons now and then:
`refresh = TRUE` fetches them again.

Column descriptions:
- Statcast: [csv-docs](https://baseballsavant.mlb.com/csv-docs).
- Game logs: [glfields.txt](https://www.retrosheet.org/gamelogs/glfields.txt).
  Names here use `v_` for the visiting team and `h_` for the home team, for
  example `v_score`, `h_bat1_name` and `ump_hp_name`.
- Play-by-play: [csvcontents.html](https://www.retrosheet.org/downloads/csvcontents.html).
- Lahman: `?Lahman::Batting` and the other help pages in the `Lahman` package.

Retrosheet player IDs (`batter`, `pitcher`, `h_bat1_id` and so on) match the
`retroID` column of `lahman_tbl("People")`, which is how to join the two.
`player_ids()` links Statcast's MLB IDs to Retrosheet IDs and gives names.

## Projects

Each analysis is a folder under `projects/` with a README (the question, the
layout and the steps), numbered steps (`01_build_dataset.R`,
`02_pitch_outcome_charts.R`, ...) and a `run_all.R` that runs them in order.
A project can also have a `figures/` folder of chart scripts, numbered for the
step whose output they draw, which `run_all.R` runs after the steps.
Generated files go to the project's `output/` folder, which git ignores.

```sh
Rscript projects/3-0-count-decisions/run_all.R       # run every step
Rscript projects/3-0-count-decisions/run_all.R 9     # step 9 onward, reusing earlier output
Rscript projects/3-0-count-decisions/02_pitch_outcome_charts.R   # or one step
```

To start a new project, make a folder under `projects/` with a copy of
`projects/3-0-count-decisions/run_all.R` (unchanged) and numbered steps. Each
step starts with:

```r
pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
library(tidyverse)

plays  <- retro_plays(2023, cols = c("gid", "gametype", "batter", "event", "hr"))
people <- lahman_tbl("People", cols = c("retroID", "nameFirst", "nameLast"))
```

Opening `fish-baseball-analytics.Rproj` in RStudio loads the loaders
automatically through `.Rprofile`. It doesn't load any data.

| Project | Question |
|---|---|
| [`3-0-count-decisions`](projects/3-0-count-decisions/) | On 3-0, how much does taking help versus swinging? |
| [`outs-above-expected`](projects/outs-above-expected/) | Can a fielding rating built from minor-league-style data match Savant's Outs Above Average? Stopped: it only matches in center field. |

## Setup

Needs R 4.1 or later. From the repo folder:

```r
install.packages(c("devtools", "tidyverse"))
devtools::install_deps(dependencies = TRUE)  # everything in DESCRIPTION, including baseballr
```

The steps also load `tidyverse` and `pkgload`. Node.js 18 or later is needed
only for the web page's tests.

## Tests

```sh
Rscript -e 'devtools::test()'                                  # offline, about 15 seconds
FISHBALL_ONLINE_TESTS=true Rscript -e 'devtools::test()'       # also downloads real 2023 data
node --test projects/3-0-count-decisions/app/*.test.js projects/3-0-count-decisions/infra/*.test.js   # the web page and its hosting
```

## Data credits

The information used here was obtained free of charge from and is copyrighted
by Retrosheet. Interested parties may contact Retrosheet at
"www.retrosheet.org".

Lahman data comes from the Lahman Baseball Database, by Sean Lahman, via the
`Lahman` R package.

Statcast data is from Baseball Savant and belongs to MLB Advanced Media. None of
it is included in this repository, and this project isn't affiliated with or
endorsed by MLB.

Player IDs come from the [Chadwick Bureau register](https://github.com/chadwickbureau/register),
under the Open Data Commons Attribution License.

## License

MIT. See `LICENSE.md`.
