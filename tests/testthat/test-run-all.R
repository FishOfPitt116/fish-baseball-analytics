# projects/<name>/run_all.R: the numbered steps, then the numbered figure scripts.

projects_dir <- rprojroot::find_package_root_file("projects")

# A throwaway project whose scripts each add their name to a log.
run_fake_project <- function(scripts) {
  dir <- withr::local_tempdir(.local_envir = parent.frame())
  file.copy(file.path(projects_dir, "example-2023-hr-leaders", "run_all.R"), dir)
  log <- file.path(dir, "log.txt")
  for (script in scripts) {
    path <- file.path(dir, script)
    dir.create(dirname(path), showWarnings = FALSE)
    writeLines(sprintf("cat('%s\\n', file = '%s', append = TRUE)", script, log), path)
  }
  system2(file.path(R.home("bin"), "Rscript"), shQuote(file.path(dir, "run_all.R")),
          stdout = FALSE, stderr = FALSE)
  readLines(log)
}

test_that("run_all.R runs the steps, then the figures, and skips shared figure code", {
  skip_if_not(dir.exists(projects_dir), "project folders are not available")
  ran <- run_fake_project(c("02_b.R", "figures/theme.R", "figures/01_chart.R", "01_a.R"))
  expect_equal(ran, c("01_a.R", "02_b.R", "figures/01_chart.R"))
})

test_that("run_all.R works in a project without figures", {
  skip_if_not(dir.exists(projects_dir), "project folders are not available")
  expect_equal(run_fake_project("01_a.R"), "01_a.R")
})

test_that("every project has the same run_all.R", {
  skip_if_not(dir.exists(projects_dir), "project folders are not available")
  copies <- list.files(projects_dir, pattern = "^run_all\\.R$", recursive = TRUE, full.names = TRUE)
  expect_length(unique(unname(tools::md5sum(copies))), 1)
})
