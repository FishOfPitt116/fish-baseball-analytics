# fish-baseball-analytics

R baseball analytics. The repo is a small R package (`fishball`) of data loaders, plus
one folder per analysis under `projects/`. Data sources so far: Lahman and Retrosheet.
Statcast is planned.

## Commands

```sh
Rscript -e 'devtools::test()'                              # offline tests, ~10s, default
FISHBALL_ONLINE_TESTS=true Rscript -e 'devtools::test()'   # also downloads real 2023 Retrosheet data
Rscript -e 'devtools::document()'                          # regenerate man/ and NAMESPACE after changing roxygen comments
Rscript projects/<name>/analysis.R                         # run a project, from anywhere in the repo
```

In Claude Code cloud sessions, use the **R** environment: its setup script installs R,
tidyverse, Lahman, arrow, duckdb, devtools and testthat, and it allows
`www.retrosheet.org`.

## Starting a project

Follow these steps for every new analysis:

1. Create `projects/<short-name>/`, named for the question, for example
   `projects/2024-pitcher-aging/`.
2. Add `analysis.R` (or `analysis.qmd` for a report) that starts with:

   ```r
   pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
   library(tidyverse)
   ```

3. Load data only through the loaders, asking for just the seasons and columns needed:

   ```r
   plays  <- retro_plays(2015:2024, cols = c("gid", "gametype", "pitcher", "event"))
   people <- lahman_tbl("People", cols = c("retroID", "nameFirst", "nameLast"))
   ```

4. Write charts, tables and other generated files to `projects/<short-name>/output/`.
   Git ignores it; the script recreates it.
5. Run the script, then show the user what it produced (see "Showing results").

`projects/example-2023-hr-leaders/` is a complete example to copy.

## Data loaders

| Function | Data | Cached |
|---|---|---|
| `lahman_tables()`, `lahman_tbl(table, cols)` | Lahman tables, from the CRAN `Lahman` package | No (small, ships with the package) |
| `retro_gamelogs(seasons, cols, refresh)` | Retrosheet game logs, one row per regular-season game, 1871 on | Yes |
| `retro_plays(seasons, cols, refresh)` | Retrosheet parsed play-by-play, one row per play, 1897 on | Yes |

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
  Loaders go through `cache_exists()`, `cache_write()` and `cache_read()` only, so remote
  storage (needed for Statcast's size) can be added here without touching any loader.
- `R/utils.R`: `fb_download()` (retries network and 5xx/429 errors; a 404 fails at once
  with a clear message), `check_seasons()`, `to_integer_cols()`.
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
