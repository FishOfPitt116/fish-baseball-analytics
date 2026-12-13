# Runs every step of this project in order: each numbered script (01_*.R,
# 02_*.R, ...) in this folder, from the first to the last. A new step only
# needs the next number; nothing here changes. Then the numbered figure scripts
# in figures/, if the project has any.
#
# Run from anywhere in the repo:
#   Rscript projects/<project>/run_all.R        # every step
#   Rscript projects/<project>/run_all.R 5      # step 5 and everything after it
# Starting later reuses what the earlier steps already wrote to output/, so give
# the first step you added or changed.
# Each step can also be run on its own once the steps before it have run.

# This script's folder, whether it's run with Rscript or source()d in RStudio.
project_dir <- local({
  args <- commandArgs(trailingOnly = FALSE)
  file_arg <- sub("^--file=", "", grep("^--file=", args, value = TRUE))
  if (length(file_arg) == 1) {
    return(dirname(normalizePath(file_arg)))
  }
  for (i in rev(seq_len(sys.nframe()))) {
    sourced <- sys.frame(i)$ofile
    if (!is.null(sourced)) {
      return(dirname(normalizePath(sourced)))
    }
  }
  stop("Run this with Rscript, or source() it.", call. = FALSE)
})

steps <- sort(list.files(project_dir, pattern = "^[0-9]{2}_.*\\.R$", full.names = TRUE))
if (length(steps) == 0) stop("No numbered steps (01_*.R, ...) found in ", project_dir, call. = FALSE)

# Figure scripts draw from what the steps wrote, so they run last. Shared code
# in figures/ (no number) isn't run on its own.
figures <- sort(list.files(file.path(project_dir, "figures"), pattern = "^[0-9]{2}_.*\\.R$",
                           full.names = TRUE))

# An optional step number: skip the scripts numbered below it.
from <- commandArgs(trailingOnly = TRUE)
if (length(from) > 0) {
  if (length(from) != 1 || !grepl("^[0-9]{1,2}$", from)) {
    stop("Give one step number to start from, such as 5.", call. = FALSE)
  }
  from_step <- function(paths) paths[as.integer(substr(basename(paths), 1, 2)) >= as.integer(from)]
  steps <- from_step(steps)
  figures <- from_step(figures)
  if (length(steps) == 0) stop("No step numbered ", from, " or higher.", call. = FALSE)
}

# Each script runs in its own fresh R process, exactly as if run on its own.
rscript <- file.path(R.home("bin"), "Rscript")
for (step in c(steps, figures)) {
  message("\n== ", basename(step), " ==")
  status <- system2(rscript, shQuote(step))
  if (status != 0) {
    stop(basename(step), " failed, so the later steps weren't run.", call. = FALSE)
  }
}
message("\nAll ", length(steps), " step(s) and ", length(figures), " figure(s) finished.")
