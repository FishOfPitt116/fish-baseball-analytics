# Example: 2023 home run leaders

A small, complete project to copy when starting a new one.

**Question:** who led the majors in home runs in 2023, and how often did they
homer?

**Data:** Retrosheet play-by-play for 2023 (regular season), with names from
Lahman.

## Steps

Run everything: `Rscript projects/example-2023-hr-leaders/run_all.R`

| Step | Reads | Writes to `output/` |
|---|---|---|
| `01_hr_leaders.R` | Retrosheet plays, Lahman People | `hr_leaders_2023.png` |

## Findings

The top 15 match the official 2023 leaderboard: Matt Olson 54, Kyle
Schwarber 47, Pete Alonso 46, Shohei Ohtani 44, Ronald Acuña 41, ...
