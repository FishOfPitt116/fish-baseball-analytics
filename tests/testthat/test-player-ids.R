# A made-up slice of the Chadwick register.
fake_register <- function() {
  paste0(
    "key_person,key_uuid,key_mlbam,key_retro,key_bbref,key_bbref_minors,key_fangraphs,name_last,name_first,",
    "birth_year,mlb_played_first,mlb_played_last\n",
    "aaaa0001,u1,111111,smitj001,smithjo01,,1234,Smith,John,1990,2015,2023\n",
    "aaaa0002,u2,222222,,,,,Doe,Jane,1995,2024,2025\n",
    "aaaa0003,u3,,,,minor01,,Minor,Leaguer,1998,,\n"
  )
}

test_that("player_ids downloads the register once, keeps MLB players and caches them", {
  local_temp_cache()
  urls <- character()
  local_mocked_bindings(fb_download = function(url, dest, what = url, tries = 3) {
    urls <<- c(urls, url)
    # Every file but the first is empty apart from the header.
    body <- if (grepl("people-0", url)) fake_register() else sub("\n.*", "\n", fake_register())
    writeLines(body, dest, sep = "")
    invisible(dest)
  })
  ids <- suppressMessages(player_ids())
  expect_length(urls, 16)
  expect_equal(nrow(ids), 2)
  expect_equal(ids$name, c("Jane Doe", "John Smith"))
  smith <- ids[ids$name_last == "Smith", ]
  expect_equal(smith$mlbam_id, 111111L)
  expect_equal(smith$retro_id, "smitj001")
  expect_equal(smith$fangraphs_id, 1234L)
  expect_true(is.na(ids$retro_id[ids$name_last == "Doe"]))

  again <- player_ids(cols = c("mlbam_id", "name"))
  expect_equal(names(again), c("mlbam_id", "name"))
  expect_length(urls, 16)
})
