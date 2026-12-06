# Example project: 2023 home run leaders.
#
# Shows the usual pattern for a project in this repo:
#   1. Load the fishball helpers (no data is loaded yet).
#   2. Ask each loader for just the seasons and columns you need. The first
#      run downloads and caches them; later runs read the cache.
#   3. Analyze with ordinary tidyverse code.
#
# Run from anywhere inside the repository:
#   Rscript projects/example-2023-hr-leaders/01_hr_leaders.R

pkgload::load_all(rprojroot::find_package_root_file(), quiet = TRUE)
suppressMessages(library(tidyverse))

# Retrosheet play-by-play: one row per play. Keep regular-season plays only.
plays <- retro_plays(2023, cols = c("gid", "gametype", "batter", "batteam", "hr", "pa")) |>
  filter(gametype == "regular")

# Lahman People: names, matched to Retrosheet's player IDs through retroID.
people <- lahman_tbl("People", cols = c("retroID", "nameFirst", "nameLast"))

leaders <- plays |>
  summarise(hr = sum(hr), pa = sum(pa), team = last(batteam), .by = batter) |>
  slice_max(hr, n = 15, with_ties = FALSE) |>
  left_join(people, by = c("batter" = "retroID")) |>
  mutate(
    player = paste(nameFirst, nameLast),
    pa_per_hr = round(pa / hr, 1)
  )

print(select(leaders, player, team, hr, pa, pa_per_hr), n = Inf)

chart <- ggplot(leaders, aes(hr, fct_reorder(player, hr))) +
  geom_col(fill = "steelblue") +
  geom_text(aes(label = hr), hjust = -0.3, size = 3.5) +
  scale_x_continuous(expand = expansion(mult = c(0, 0.08))) +
  labs(
    title = "2023 home run leaders",
    subtitle = "Regular season. Source: Retrosheet play-by-play, names from Lahman",
    x = "Home runs", y = NULL
  ) +
  theme_minimal(base_size = 12)

# Generated files go in the project's output/ folder, which git ignores.
out_dir <- rprojroot::find_package_root_file("projects", "example-2023-hr-leaders", "output")
dir.create(out_dir, showWarnings = FALSE)
out <- file.path(out_dir, "hr_leaders_2023.png")
ggsave(out, chart, width = 8, height = 6, dpi = 150, bg = "white")
message("Saved ", out)
