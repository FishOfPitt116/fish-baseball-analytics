# fish-baseball-analytics

R baseball analytics. The repo is a small R package (`fishball`) of data loaders, plus
one folder per analysis under `projects/`. Data sources: Lahman, Retrosheet and Statcast.

## Commands

```sh
Rscript -e 'devtools::test()'                              # offline tests, ~10s, default
FISHBALL_ONLINE_TESTS=true Rscript -e 'devtools::test()'   # also downloads real 2023 Retrosheet data
Rscript -e 'devtools::document()'                          # regenerate man/ and NAMESPACE after changing roxygen comments
Rscript projects/<name>/run_all.R                          # run every step of a project, in order
Rscript projects/<name>/run_all.R 5                        # step 5 onward, reusing earlier output
Rscript projects/<name>/02_<step>.R                        # run one step (the steps before it must have run)
```

In Claude Code cloud sessions, use the **R** environment: its setup script installs R,
tidyverse, Lahman, arrow, duckdb, devtools, testthat, baseballr, xgboost and glmnet, and it allows
`www.retrosheet.org` and `baseballsavant.mlb.com`.

## Project structure

Every analysis is a folder under `projects/`, laid out the same way:

```
projects/<short-name>/
├── README.md                # question, data, steps, findings so far, next ideas
├── run_all.R                # runs every numbered step in order (copy it unchanged)
├── 01_build_dataset.R       # numbered steps, run in number order
├── 02_<what_it_makes>.R
└── output/                  # everything the steps generate; git-ignored
```

- **Steps are numbered** (`01_`, `02_`, ...) and named for what they produce,
  for example `02_pitch_outcome_charts.R`. Each step reads only the loaders and
  earlier steps' files in `output/`, and writes only to `output/`.
- **`run_all.R` finds the numbered steps itself**, so adding a step never
  means editing it. Each step runs in its own R process, as if run alone.
- **Each step can run on its own** once the steps before it have run, so
  redrawing a chart doesn't mean rebuilding a dataset. If a step needs an
  earlier step's file and it's missing, stop with a message naming that step.
- **The README is where anyone, person or agent, starts.** It records the
  question, the data and definitions, a table of steps (what each reads and
  writes), the findings so far and what's next. Update it whenever a step is
  added or a result changes.
- A polished write-up, when wanted, is another numbered step, for example
  `03_report.Rmd`, rendered to HTML in `output/`.

## Starting a project

1. Copy `projects/example-2023-hr-leaders/` to `projects/<short-name>/`, named
   for the question (for example `projects/2024-pitcher-aging/`), and rewrite
   its README and step.
2. Each step starts with:

   ```r
   pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
   library(tidyverse)
   ```

3. Load data only through the loaders, asking for just the seasons and columns needed:

   ```r
   plays  <- retro_plays(2015:2024, cols = c("gid", "gametype", "pitcher", "event"))
   people <- lahman_tbl("People", cols = c("retroID", "nameFirst", "nameLast"))
   ```

4. Run `run_all.R`, then show the user what it produced (see "Showing results").

## Expanding a project

1. Read its README first.
2. Add the next numbered step, reading earlier steps' output rather than
   repeating their work.
3. Rebuild only what changed: `run_all.R <step>`, giving the earliest step you
   added or changed, reuses the earlier steps' output. For a change in `R/`, start
   at the earliest step that uses it. Run every step only if earlier output is
   missing or out of date (for example, new data).
4. Update the README's step table and findings.

## Data loaders

| Function | Data | Cached |
|---|---|---|
| `lahman_tables()`, `lahman_tbl(table, cols)` | Lahman tables, from the CRAN `Lahman` package | No (small, ships with the package) |
| `retro_gamelogs(seasons, cols, refresh)` | Retrosheet game logs, one row per regular-season game, 1871 on | Yes |
| `retro_plays(seasons, cols, refresh)` | Retrosheet parsed play-by-play, one row per play, 1897 on | Yes |
| `statcast_pitches(seasons, cols, refresh, from)` | Statcast, one row per regular-season pitch, 2015 on, all ~119 Savant columns | Yes |
| `player_ids(cols, refresh)` | Chadwick Bureau register: one row per MLB player, `mlbam_id`, `retro_id`, `bbref_id`, `fangraphs_id`, names | Yes |

- **Statcast comes from private release files.** The GitHub Actions workflow in the private
  `FishOfPitt116/fishbaseball-statcast` repo downloads each season from Baseball Savant once
  (Actions > download-statcast > Run workflow) and publishes `statcast-<season>` releases:
  one Parquet file per month plus `manifest.json` with checksums. `statcast_pitches()` reads
  those through GitHub's API (no token needed in cloud sessions; `FISHBALL_GITHUB_TOKEN`
  elsewhere) and falls back to Savant through baseballr if they can't be reached. Cloud
  sessions can't create releases, so new seasons are always added by that workflow, never
  from a session. Column types are fixed in two places, the workflow's
  `scripts/download_season.R` and `R/statcast.R`; keep them in step.
- **Never commit or publish Statcast data**, not even a few rows as a test fixture: it
  belongs to MLB Advanced Media. Tests use made-up rows. This repo may become public; the
  data never will.
- **Statcast player IDs are MLB IDs**, not Retrosheet or Lahman IDs. `player_ids()` maps
  `mlbam_id` to `retro_id` and gives names.
- **Statcast game state** (`R/statcast_state.R`): `statcast_game_state(pitches)` adds the
  columns `expand_pitches()` + the Retrosheet game-state helpers add (`state_pre`,
  `state_post`, `count_pre`, `count_post`, `swing`, `pa_end`, `runs`, `runs_roi`,
  `inning_complete`), so `re_count_matrix()` and `add_pitch_run_values()` work unchanged.
  Load whole seasons with `cols = union(your_cols, statcast_state_columns)` and call it
  **before** filtering. Plate appearances are `game_pk` + `at_bat_number`.
  `statcast_pitch_result(description)` gives `pitch_result()`'s labels.
- **Intentional walks in Statcast:** from 2023 an intentional walk appears as four
  `automatic_ball` pitches, so it looks like a plate appearance that went through 3-0. Leave
  them out with `events == "intent_walk"` (on the plate appearance's last pitch). Pitch-clock
  violations are also `automatic_ball` / `automatic_strike`: no batter decision.
- **Game state** (`R/game_state.R`): `add_base_out_state()` adds runners on
  base (`on1_pre`, ...), base codes (`bases_pre`, e.g. `"1_3"`) and base-out
  states (`state_pre`, e.g. `"1_3 2"`), before and after each play.
  `add_runs_rest_of_inning()` adds `runs_roi` (runs from the play to the end of
  its half-inning), `inning_runs` and `inning_complete`. Load plays with
  `cols = union(your_cols, game_state_columns)`, and call these **before**
  filtering rows: `add_runs_rest_of_inning()` needs every play of each
  half-inning. Leave incomplete half-innings (walk-offs, shortened games) out of
  run expectancy estimates.
- **Run expectancy** (`R/run_expectancy.R`): `re_matrix(plays, by = NULL)` builds the
  24-state matrix (`state`, `bases`, `outs`, `re`, `n`) from game-state plays; pass
  `by = "season"` for one per season. Build it from **all** plays of whole seasons,
  then apply it to any subset with `add_run_values(rows, matrix)`, which adds `re_pre`,
  `re_post` and `re24`. `base_out_states` lists the 24 states in matrix order.
- **Pitches and count-aware run expectancy** (`R/count_state.R`): `expand_pitches()`
  turns game-state plays (loaded with `cols = union(your_cols, pitch_columns)`) into one
  row per pitch with `count_pre`, `count_post`, `swing`, `pa_end` and `pa_pn` (the `pn`
  of the plate appearance's final play). `re_count_matrix(pitches, by)` builds the
  288-state matrix (base-out state x count); `add_pitch_run_values(pitches, matrix)`
  adds `re_pre`, `re_post` and `run_value`. The matrix works on Retrosheet pitches
  (plate appearances keyed by `gid` + `pn`) or Statcast ones (`game_pk` + `at_bat_number`). `count_states` lists the 12 counts;
  `pitch_result(code)` labels pitch codes (Ball, Called strike, Foul, ...).
- **Pitch strings:** a play during a plate appearance (stolen base, wild pitch) gets its
  own row, and the batter's later row repeats its pitches, then `.`, then the rest. From
  2023, strings also contain `.` with no earlier row, so never split on `.` alone.
- **Play order is `pn`, not row order.** Rows can come back out of game order;
  sort by `gid` and `pn` when order matters.
- **Never download data any other way.** If a source or data set is missing, add a
  loader to `R/` with tests, rather than downloading inside a project.
- **`retro_plays()` includes All-Star and postseason games.** Filter on `gametype`
  (`"regular"`, `"wildcard"`, `"divisionseries"`, `"lcs"`, `"worldseries"`, `"allstar"`).
  Game logs are regular season only.
- **Joining Retrosheet to Lahman:** Retrosheet player IDs (`batter`, `pitcher`,
  `h_bat1_id`, ...) match Lahman's `People$retroID`.
- **Column types are fixed** so seasons combine: IDs and text are character, counts are
  integer, `date` is a Date. A non-numeric value in an integer column becomes `NA` with a
  warning, except `balls`/`strikes`, where old seasons record an unknown count.
- Column references: game logs <https://www.retrosheet.org/gamelogs/glfields.txt>
  (named here with `v_`/`h_` prefixes, e.g. `v_score`, `h_bat1_name`); play-by-play
  <https://www.retrosheet.org/downloads/csvcontents.html>.

## Architecture

- `R/cache.R`: the only code that knows where data lives. One Parquet file per data set
  and season, at `<FISHBALL_DATA_DIR or data/>/<source>/<dataset>/season=<year>.parquet`.
  Loaders go through `cache_exists()`, `cache_write()` and `cache_read()` only.
- `R/utils.R`: `fb_download()` (retries network and 5xx/429 errors; a 404 fails at once
  with a clear message), `check_seasons()`, `to_integer_cols()`.
- `R/game_state.R`, `R/run_expectancy.R`, `R/count_state.R`: helpers that add
  game-state columns to play-by-play, expand it to pitches, and build and apply run
  expectancy matrices (see "Data loaders").
- `R/statcast_state.R`: game state for Statcast pitches. `R/player_ids.R`: the Chadwick
  register.
- `R/statcast.R`: the Statcast loader, the release-file download (GitHub API, checksums)
  and the Baseball Savant fallback.
- `R/lahman.R`, `R/retrosheet.R`: the loaders. Each Retrosheet loader downloads and caches
  only the requested seasons that aren't cached yet, then reads every requested season
  from the cache.
- `tests/testthat/`: offline tests use the small sample zips in `fixtures/` and mock
  `fb_download()`; `test-online.R` runs only with `FISHBALL_ONLINE_TESTS=true`.
- `data/` (the cache) and `projects/*/output/` are git-ignored. Never commit either.

## Git workflow

- **Commit straight to `main`** for small, low-risk changes: doc updates, bug fixes to
  existing behavior, small additions to an existing loader, tweaks to an existing project.
- **Branch + PR** for anything else: a new loader or data source, changes to the cache
  layout or column types, new projects, or anything that warrants review before landing.
- **One commit per PR.** Squash before pushing, so each PR is a single commit.
- **Commit messages are one line of plain natural language.** No file or function names,
  no code. Say what changed in a sentence a non-programmer could follow. Rationale,
  test results and other detail go in the PR description, never the commit message.
- **No Claude attribution.** No `Co-Authored-By` or `Claude-Session` lines in commits, and
  no "Generated with Claude Code" line in PR descriptions. Commits are authored by
  `FishOfPitt116 <robbie.fishel6@gmail.com>`.
- **Don't merge results the user hasn't seen.** For a new or changed project, show the
  output first and wait for the user's go-ahead.
- Before committing changes under `R/`, run `devtools::test()` (and `devtools::document()`
  if roxygen comments changed). All tests must pass.

## Showing results

The user often works from an iPad and may not see terminal output. After running a
project or anything else with results:
- Paste the key printed output (tables, summary numbers) into your reply.
- Send charts as image files.
- Say what to look for, and flag anything surprising in the numbers.

## Data credits

Keep this notice wherever Retrosheet data is published (already in `README.md` and
`R/retrosheet.R`): "The information used here was obtained free of charge from and is
copyrighted by Retrosheet. Interested parties may contact Retrosheet at
"www.retrosheet.org"."

Player IDs from the Chadwick Bureau register are under the Open Data Commons Attribution
License; keep the credit in `README.md`.
