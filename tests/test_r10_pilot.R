# =============================================================================
# tests/test_r10_pilot.R -- regression tests for r10_portal_pilot.R
#
# EVERY PAGE USED HERE IS MADE UP. Nothing in this file comes from the ASEAN
# portal: the pages are written by this script into a temporary directory,
# from HP's backlog and the crosswalk, in the layout the addendum describes.
# They exercise the parser's code paths and the logic of the acceptance tests;
# they say nothing about what the real pages look like.
#
# No network request is made: the online mode runs against a stub transport.
# Nothing is written under data/ or output/.
#
#   Rscript tests/test_r10_pilot.R        (from the repository root)
#
# Exit status 0 if every check passes, 1 otherwise.
# =============================================================================

Sys.setenv(R10_PILOT_SOURCE_ONLY = "1")
suppressMessages(source("r10_portal_pilot.R"))
MIN_GAP <- 0   # the stub is not a network; spacing has its own check below

results <- list()
check <- function(name, cond, detail = "") {
  ok <- isTRUE(tryCatch(cond, error = function(e) FALSE))
  results[[length(results) + 1]] <<- data.frame(check = name, ok = ok, stringsAsFactors = FALSE)
  cat(sprintf("%s  %s%s\n", if (ok) "ok  " else "FAIL", name, if (!ok && nzchar(detail)) paste0("  [", detail, "]") else ""))
  invisible(ok)
}

# --- fixtures ---------------------------------------------------------------------
bk_all <- read_chr(BK_PATH)
SC <- build_scope()$scope
fin <- readRDS(FINAL_PATH)
FI <- fin[!duplicated(fin$instrument_id), ]
NAMES <- c(BRN = "Brunei Darussalam", KHM = "Cambodia", IDN = "Indonesia", LAO = "Lao PDR",
           MYS = "Malaysia", MMR = "Myanmar", PHL = "Philippines", SGP = "Singapore",
           THA = "Thailand", VNM = "Viet Nam", TLS = "Timor-Leste")
ACT_LABEL <- c(ratification = "Instrument of Ratification", acceptance = "Instrument of Acceptance",
               approval = "Instrument of Approval", accession = "Instrument of Accession",
               notification = "Instrument of Notification")
fmt_date <- function(d) {
  d <- as.Date(d)
  sprintf("%d %s %s", as.integer(format(d, "%d")), month.name[as.integer(format(d, "%m"))], format(d, "%Y"))
}
# ids for the four pilot instruments that have none on file (made up, for the test)
FAKE_ID <- c("53.5" = "901", "53.7" = "902", "61" = "903", "61.6" = "904")
did_of <- function(id) {
  x <- SC$portal_detail_id[match(id, SC$instrument_id)]
  ifelse(is.na(x), unname(FAKE_ID[id]), x)
}
title_of <- function(id) clean_txt(gsub("\\([^)]*\\)", "", SC$short_title[match(id, SC$instrument_id)]))
pdf_href <- function(id, member, d) {
  if (member == "BRN" && id %in% c("61.19", "61.21") && identical(as.character(d), "2019-11-20"))
    return("/media/download/20191121093000.pdf")              # the one joint instrument on file
  ix <- match(id, SC$instrument_id)
  sprintf("/media/download/%s%02d%02d%02d.pdf", format(as.Date(d) + 1, "%Y%m%d"),
          10L + (ix %/% 60L), ix %% 60L, match(member, names(NAMES)))
}
dep_rows <- function(id) {
  b <- bk_all[bk_all$instrument_id == id & !bk_all$absent %in% "1", ]
  rows <- lapply(seq_len(nrow(b)), function(i) list(
    member = NAMES[[b$member[i]]], date = fmt_date(b$d_rat[i]),
    type = if (is.na(b$act_type[i])) "Instrument" else ACT_LABEL[[b$act_type[i]]],
    href = pdf_href(id, b$member[i], b$d_rat[i])))
  # where every backlog row says "no record" (61.5, 61.7) the made-up page
  # still shows one row, for a member the backlog does not cover: a table with
  # no row at all cannot confirm an absence (see the checks further down)
  if (!length(rows)) {
    m <- setdiff(names(NAMES)[1:10], bk_all$member[bk_all$instrument_id == id])[1]
    rows <- list(list(member = NAMES[[m]], date = "1 January 2010", type = "Instrument of Ratification",
                      href = pdf_href(id, m, "2010-01-01")))
  }
  rows
}
ONLY_ABSENT <- names(which(tapply(bk_all$absent %in% "1", bk_all$instrument_id, all)))
row_html <- function(r) sprintf("<tr><td>%s</td><td>%s</td><td><a href=\"%s\">%s</a></td></tr>",
                                r$member, r$date, r$href, if (is.null(r$link)) r$type else r$link)
detail_html <- function(title, rows, heading = "Instruments of Ratification", tag = "h3",
                        header = TRUE, before = "", row_fun = row_html) {
  paste0("<!DOCTYPE html><html><head><title>ASEAN Legal Instruments</title></head><body>",
         "<h1>", title, "</h1>", before,
         "<", tag, ">", heading, "</", tag, ">",
         "<table>", if (header) "<tr><th>Member State</th><th>Date</th><th>Document Type</th></tr>" else "",
         paste(vapply(rows, row_fun, character(1)), collapse = ""),
         "</table><p>ASEAN Secretariat (made-up test page)</p></body></html>")
}
faithful_detail <- function(id) detail_html(title_of(id), dep_rows(id))
STATUS_TXT <- c(in_force = "In Force", not_yet_in_force = "Not Yet In Force",
                terminated = "Terminated", expired = "Expired")
listing_rows <- function(ids = SC$instrument_id) lapply(ids, function(id) {
  f <- FI[match(id, FI$instrument_id), ]
  st <- if (is.na(f$inst_status)) "In Force" else STATUS_TXT[[f$inst_status]]
  eif <- if (f$eif_verify_flag %in% 1 && !is.na(coalesce(f$d_eif_verified, f$d_eif_final)))
    fmt_date(coalesce(f$d_eif_verified, f$d_eif_final)) else ""
  list(num = SC$portal_id[match(id, SC$instrument_id)], title = title_of(id),
       pdf = sprintf("/media/download/200001011200%02d.pdf", match(id, SC$instrument_id)),
       sig = "Bangkok, Thailand, 15 December 1995",
       clause = "This Protocol shall enter into force upon the deposit of instruments of ratification or acceptance by all signatory governments with the Secretary-General of ASEAN.",
       status = st, did = did_of(id), eif = eif)
})
lrow_html <- function(r) sprintf(
  "<tr><td>%s</td><td><a href=\"%s\">%s</a></td><td>%s</td><td>%s</td><td><a href=\"/agreement/detail/%s.html\">%s</a></td><td>%s</td></tr>",
  r$num, r$pdf, r$title, r$sig, r$clause, r$did, r$status, r$eif)
listing_html <- function(rows, header = TRUE, row_fun = lrow_html)
  paste0("<!DOCTYPE html><html><head><title>ASEAN Legal Instruments</title></head><body><h1>ASEAN Legal Instruments</h1><table>",
         if (header) "<tr><th>No.</th><th>Title</th><th>Place and Date of Signature</th><th>Entry into Force Provision</th><th>Status</th><th>Date of Entry into Force</th></tr>" else "",
         paste(vapply(rows, row_fun, character(1)), collapse = ""), "</table></body></html>")

new_dir <- function(hold = NULL) {
  root <- tempfile("r10test_"); dir.create(root)
  PORTAL_DIR <<- file.path(root, "portal"); REVIEW_DIR <<- file.path(root, "review")
  RAW <<- file.path(PORTAL_DIR, "raw"); REJECTED <<- file.path(RAW, "_rejected")
  HOLD_FILE <<- file.path(PORTAL_DIR, "HOLD.txt"); PROV_FILE <<- file.path(RAW, "_provenance.csv")
  FETCH_LOG <<- file.path(RAW, "_fetch_log.csv")
  STATUS_FILE <<- file.path(REVIEW_DIR, "r10_pilot_status.txt"); LOG_FILE <<- file.path(REVIEW_DIR, "r10_pilot_log.txt")
  dir.create(RAW, recursive = TRUE); dir.create(REVIEW_DIR, recursive = TRUE)
  net$last <- Sys.time() - 3600; net$n <- 0L; net$gap <- MIN_GAP; net$halt <- NA_character_
  net$rules <- list(disallow = character(0), crawl_delay = NA_real_)
  if (!is.null(hold)) writeLines(c("hold: yes", paste("since:", hold), "reported_by: test", "reason: made-up hold for the test."), HOLD_FILE)
  invisible(root)
}
put <- function(file, html) writeLines(html, file.path(RAW, file), useBytes = TRUE)
run <- function(args = character(0)) {
  code <- NA_integer_
  out <- capture.output(code <- tryCatch({ main(args); 0L }, r10_exit = function(e) e$code))
  list(code = code, out = out,
       status = if (file.exists(STATUS_FILE)) readLines(STATUS_FILE, warn = FALSE) else NA_character_)
}
rd <- function(name, dir = REVIEW_DIR) {
  f <- file.path(dir, name)
  if (!file.exists(f)) return(NULL)
  read.csv(f, colClasses = "character", na.strings = "", stringsAsFactors = FALSE)
}
res_of <- function(chk, test_prefix, id, member = NULL, note = NULL) {
  x <- chk[startsWith(chk$test, test_prefix) & chk$instrument_id %in% id, , drop = FALSE]
  if (!is.null(member)) x <- x[x$member %in% member, , drop = FALSE]
  if (!is.null(note)) x <- x[grepl(note, x$note), , drop = FALSE]
  x
}

cat("\n== arguments and the hold ==\n")
new_dir()
r <- run("--ofline")
check("a mistyped flag stops the script (exit 2) and nothing is written",
      r$code == 2 && !file.exists(STATUS_FILE) && !file.exists(file.path(PORTAL_DIR, "pilot_scope.csv")))
r <- run(c("--online", "--offline"))
check("--online with --offline is refused (exit 2)", r$code == 2)
r <- run("--scope")
check("--scope writes the scope and stops (exit 0)", r$code == 0 && file.exists(file.path(PORTAL_DIR, "pilot_scope.csv")))
sc_file <- rd("pilot_scope.csv", PORTAL_DIR)
check("the scope has 36 instruments and text labels that survive a spreadsheet",
      nrow(sc_file) == 36 && "corpus 61.10" %in% sc_file$corpus_label && "portal 20.10" %in% sc_file$portal_label)
check("detail-page ids come from the seed and from HP's status-source cells (32 of 36)",
      sum(!is.na(sc_file$portal_detail_id)) == 32 && identical(sc_file$portal_detail_id[sc_file$instrument_id == "76"], "234"))

stub <- new.env(); stub$calls <- character(0); stub$times <- numeric(0); stub$responder <- function(url) stop("no responder")
http_get <- function(url) {
  stub$calls <- c(stub$calls, url); stub$times <- c(stub$times, as.numeric(Sys.time()))
  stub$responder(url)
}
reset_stub <- function(responder) { stub$calls <- character(0); stub$times <- numeric(0); stub$responder <- responder }
ok_html <- function(html, st = 200, ct = "text/html; charset=utf-8", loc = NA_character_)
  list(ok = TRUE, status = st, content_type = ct, location = loc, body = charToRaw(html))
good_site <- function(url) {
  p <- url_path(url)
  if (p == "/robots.txt") return(list(ok = TRUE, status = 200, content_type = "text/plain", location = NA_character_,
                                      body = charToRaw("User-agent: *\nDisallow: /admin/\n")))
  if (p == "/") return(ok_html(listing_html(listing_rows())))
  m <- regmatches(p, regexec("^/agreement/detail/([0-9]+)\\.html$", p))[[1]]
  if (length(m) == 2) {
    id <- c(SC$instrument_id[match(m[2], SC$portal_detail_id)], names(FAKE_ID)[match(m[2], FAKE_ID)])
    id <- id[!is.na(id)][1]
    if (!is.na(id)) return(ok_html(faithful_detail(id)))
  }
  ok_html("<html><body>Not found. ASEAN.</body></html>", st = 404)
}

new_dir(hold = "2026-11-29")
reset_stub(good_site)
r <- run("--online")
check("under the hold --online is refused with no request at all (exit 3)",
      r$code == 3 && length(stub$calls) == 0 && grepl("^HOLD", r$status) && !file.exists(FETCH_LOG))
put("detail_331.html", faithful_detail("61.21"))
r <- run()
check("under the hold a saved page without a capture date is not read (exit 3)",
      r$code == 3 && grepl("none qualifies", r$status) && is.null(rd("r10_pilot_checks.csv")))
write.csv(data.frame(file = "detail_331.html", captured_on = "2026-11-30", source = "browser save", saved_by = "test", note = ""),
          PROV_FILE, row.names = FALSE)
r <- run()
check("under the hold a page captured on or after the hold date is not read", r$code == 3)
write.csv(data.frame(file = "detail_331.html", captured_on = "2026-10-01", source = "browser save", saved_by = "test", note = ""),
          PROV_FILE, row.names = FALSE)
r <- run()
chk <- rd("r10_pilot_checks.csv")
check("under the hold a page captured before the hold date is read (exit 0), and the status says so",
      r$code == 0 && grepl("hold in force", r$status) && nrow(res_of(chk, "1 ", "61.21")) > 0)
dp <- rd("pilot_deposits.csv", PORTAL_DIR)
check("the capture date of a hand-saved page comes from the provenance file, not the file's time stamp",
      all(dp$capture_time == "2026-10-01"))

cat("\n== faithful pages (offline) ==\n")
new_dir()
put("listing_all.html", listing_html(listing_rows()))
for (id in unique(bk_all$instrument_id)) put(sprintf("detail_%s.html", did_of(id)), faithful_detail(id))
r <- run()
chk <- rd("r10_pilot_checks.csv"); mm <- rd("r10_pilot_mismatch.csv")
ins <- rd("pilot_instruments.csv", PORTAL_DIR); dp <- rd("pilot_deposits.csv", PORTAL_DIR)
t1 <- chk[startsWith(chk$test, "1 "), ]; t2 <- chk[startsWith(chk$test, "2 "), ]
check("faithful pages: the run completes (exit 0)", r$code == 0)
check("faithful pages: test 1 covers the 80 table rows and all agree",
      sum(t1$note %in% c("date", "the member has no row in the table read under its heading")) == 80 && all(t1$result == "same"),
      paste(table(t1$result), collapse = "/"))
check("faithful pages: test 2 covers the 81 notes rows and all agree",
      sum(t2$note %in% c("date", "the member has no row in the table read under its heading")) == 81 &&
        all(t2$result %in% c("same", "listed")),
      paste(table(t2$result), collapse = "/"))
check("faithful pages: a portal row for a member HP's notes do not cover is listed, not failed",
      sum(t2$result == "listed") == length(ONLY_ABSENT) && all(t2$instrument_id[t2$result == "listed"] %in% ONLY_ABSENT))
check("faithful pages: one row per pilot instrument, every one with a listing row", nrow(ins) == 36 && all(ins$listing_row == "TRUE"))
check("faithful pages: test 3 has no difference and test 4 captures all 36 clauses",
      !any(chk$result[startsWith(chk$test, "3 ")] == "DIFFERS") && sum(chk$result[startsWith(chk$test, "4 ")] == "same") == 36)
check("faithful pages: the status line gives a verdict per test", grepl("Test 1: PASS", r$status) && grepl("Test 2: PASS", r$status))
check("faithful pages: the joint instrument on file is found through its shared PDF address",
      any(chk$test == "joint instrument" & chk$result == "same") &&
        all(dp$joint_instrument[dp$member == "BRN" & dp$instrument_id %in% c("61.19", "61.21") & dp$d_rat == "2019-11-20"] == "1") &&
        sum(dp$joint_instrument == "1") == 2)
check("faithful pages: the mismatch file holds no difference", !any(mm$result == "DIFFERS"), paste(unique(mm$note[mm$result == "DIFFERS"]), collapse = "; "))
check("faithful pages: nothing is written outside the two redirected directories",
      !file.exists(file.path(PORTAL_DIR, "..", "..", "data")) )

cat("\n== one kind of page missing ==\n")
new_dir()
for (id in c("61.21", "61.19")) put(sprintf("detail_%s.html", did_of(id)), faithful_detail(id))
r <- run(); chk <- rd("r10_pilot_checks.csv")
check("detail pages only: no crash, files written, tests 3 and 4 'not tested'",
      r$code == 0 && !is.null(rd("r10_pilot_mismatch.csv")) &&
        all(chk$result[startsWith(chk$test, "3 ")] == "not tested") && all(chk$result[startsWith(chk$test, "4 ")] == "not tested"))
check("detail pages only: the two instruments' table rows still agree",
      all(res_of(chk, "1 ", c("61.21", "61.19"))$result == "same") && nrow(res_of(chk, "1 ", c("61.21", "61.19"))) >= 20)
new_dir()
put("listing_all.html", listing_html(listing_rows()))
r <- run(); chk <- rd("r10_pilot_checks.csv")
check("listing pages only: no crash, tests 1 and 2 'not tested' for want of a detail page",
      r$code == 0 && all(chk$result[startsWith(chk$test, "1 ") | startsWith(chk$test, "2 ")] == "not tested") &&
        grepl("Test 1: INCOMPLETE", r$status))
new_dir()
writeLines("BLOCKED 2026-11-29: earlier record.", STATUS_FILE)
r <- run()
check("no page at all: exit 6, and an earlier BLOCKED record is not overwritten",
      r$code == 6 && identical(readLines(STATUS_FILE), "BLOCKED 2026-11-29: earlier record.") &&
        any(grepl("NOT RUN", readLines(LOG_FILE))) && any(grepl("BLOCKED 2026-11-29", readLines(LOG_FILE))))

cat("\n== pages that cannot be trusted must not pass a 'no record' row ==\n")
new_dir()
put("listing_all.html", listing_html(listing_rows()))
put(sprintf("detail_%s.html", did_of("61.7")),
    "<html><head><title>ASEAN</title></head><body><h1>Site under maintenance</h1><p>Please come back later. ASEAN Secretariat.</p></body></html>")
put(sprintf("detail_%s.html", did_of("61.5")), detail_html(title_of("61.5"), list()))        # table filled by script: empty in the source
r21 <- dep_rows("61.21"); r21[[length(r21) + 1]] <- list(member = "Myanmar", date = "5 Jul. 2025", type = "Instrument of Ratification", href = "/media/download/20250706101010.pdf")
put(sprintf("detail_%s.html", did_of("61.21")), detail_html(title_of("61.21"), r21))
r <- run(); chk <- rd("r10_pilot_checks.csv")
x7 <- res_of(chk, "2 ", "61.7"); x5 <- res_of(chk, "2 ", "61.5")
check("a page with no table: its rows are 'not tested', none agrees", nrow(x7) > 0 && all(x7$result == "not tested"), paste(table(x7$result), collapse = "/"))
check("a page whose table has no rows: its rows are 'not tested', none agrees", nrow(x5) > 0 && all(x5$result == "not tested"), paste(table(x5$result), collapse = "/"))
xm <- res_of(chk, "1 ", "61.21", "MMR")
check("a record dated '5 Jul. 2025' where the backlog has none is read and reported as a difference",
      nrow(xm) == 1 && xm$result == "DIFFERS" && grepl("2025-07-05", xm$scraped))
ins <- rd("pilot_instruments.csv", PORTAL_DIR)
check("the count of usable detail pages counts readable tables, not files",
      sum(ins$detail_usable %in% "TRUE") == 1 && grepl("1 with a usable detail page", r$status))

cat("\n== reading rules ==\n")
new_dir()
put("detail_308.htm", faithful_detail("61.19"))
r <- run(); chk <- rd("r10_pilot_checks.csv")
check("a page saved as .htm is attributed to its instrument", all(res_of(chk, "1 ", "61.19")$result == "same") && nrow(res_of(chk, "1 ", "61.19")) >= 10)

new_dir()
rows <- dep_rows("61.27")
alt <- function(r) { r$link <- "Download"; r }
rows <- lapply(rows, alt)
i_lao <- which(vapply(rows, function(r) r$member == "Lao PDR", logical(1)))
rows[[i_lao]]$type <- "Instrument of Ratification"                       # backlog: acceptance
rows[[length(rows) + 1]] <- list(member = "Brunei Darussalam", date = "1 March 2021", type = "Instrument of Ratification", href = "/media/download/20210302101010.pdf", link = "Download")
rows[[length(rows) + 1]] <- list(member = "Timor-Leste", date = "24 November 2025", type = "Instrument of Accession", href = "/media/download/20251125101010.pdf", link = "Download")
typed_row <- function(r) sprintf("<tr><td>%s</td><td>%s</td><td>%s</td><td><a href=\"%s\">%s</a></td></tr>", r$member, r$date, r$type, r$href, r$link)
put(sprintf("detail_%s.html", did_of("61.27")),
    sub("<th>Document Type</th>", "<th>Document Type</th><th>File</th>", detail_html(title_of("61.27"), rows, row_fun = typed_row), fixed = TRUE))
r <- run(); chk <- rd("r10_pilot_checks.csv")
xl <- res_of(chk, "1 ", "61.27", "LAO", "act type")
check("test 1 compares the document type too: a wrong type is a difference under test 1 (link text 'Download')",
      nrow(xl) == 1 && xl$result == "DIFFERS" && xl$expected == "acceptance" && xl$scraped == "ratification")
check("a second portal row for one member is reported", nrow(res_of(chk, "1 ", "61.27", "BRN", "more than one portal row")) == 1)
xt <- res_of(chk, "1 ", "61.27", "TLS")
check("a Timor-Leste row is listed for the footnote and does not fail the test", nrow(xt) == 1 && xt$result == "listed")
xa <- chk[chk$instrument_id %in% "61.27" & chk$member %in% "LAO" & chk$result == "DIFFERS", ]
check("one act-type disagreement gives one row, not two", nrow(xa) == 1)

new_dir()
lr <- listing_rows()
set_row <- function(lr, id, ...) { i <- match(id, SC$instrument_id); lr[[i]] <- modifyList(lr[[i]], list(...)); lr }
lr <- set_row(lr, "61.5", status = "Not Yet In Force", eif = "", clause = "This Protocol shall enter into force upon the deposit of instruments of ratification by all signatory governments, not later than 30 September 2002.")
lr <- set_row(lr, "61", status = "Terminated", eif = "5 April 2021")
lr <- set_row(lr, "70", eif = "1 January 1990")
lr <- set_row(lr, "61.2", status = "Entered into Force")
put("listing_all.html", listing_html(lr))
r <- run(); chk <- rd("r10_pilot_checks.csv"); ins <- rd("pilot_instruments.csv", PORTAL_DIR)
check("with a header row: a date quoted in the clause is not taken for the EIF date", is.na(ins$d_eif[ins$instrument_id == "61.5"]))
check("test 3: HP's 'not yet in force, no EIF date' against a portal row with none agrees",
      all(res_of(chk, "3 ", "61.5")$result == "same"))
x61 <- res_of(chk, "3 ", "61")
check("test 3 lists the portal's values where HP's cells are blank, instead of saying nothing",
      any(x61$result == "listed" & grepl("terminated", x61$scraped)) && any(grepl("2021-04-05", x61$scraped)))
x70 <- res_of(chk, "3 ", "70", note = "EIF date")
check("test 3: a portal EIF date on an instrument HP codes not yet in force is a difference",
      nrow(x70) == 1 && x70$result == "DIFFERS" && x70$scraped == "1990-01-01")
check("the status wording 'Entered into Force' is read as in force", ins$status_norm[ins$instrument_id == "61.2"] == "in_force")
put("listing_all.html", listing_html(lr, header = FALSE))
r <- run(); ins2 <- rd("pilot_instruments.csv", PORTAL_DIR)
check("without a header row: the clause date is still not the EIF date, and the other columns are read",
      is.na(ins2$d_eif[ins2$instrument_id == "61.5"]) && ins2$d_eif[ins2$instrument_id == "61"] == "2021-04-05" &&
        ins2$d_signature[ins2$instrument_id == "61"] == "1995-12-15" && all(ins2$clause_like %in% "TRUE") &&
        all(grepl("row rules", ins2$row_parse)))

new_dir()
lr <- listing_rows()
lr <- set_row(lr, "61.10", num = "20.1")                                 # the page drops the trailing zero
put("listing_all.html", listing_html(lr))
r <- run(); chk <- rd("r10_pilot_checks.csv"); ins <- rd("pilot_instruments.csv", PORTAL_DIR)
xx <- chk[chk$test == "crosswalk" & chk$instrument_id %in% "61.10", ]
check("two rows printing 20.1: still one row per instrument, matched on the detail-page id",
      nrow(ins) == 36 && !any(duplicated(ins$instrument_id)) &&
        ins$detail_id_page[ins$instrument_id == "61.10"] == "195" && ins$detail_id_page[ins$instrument_id == "61.1"] == "379")
check("... and the lost zero is reported as a crosswalk difference on 61.10",
      any(xx$result == "DIFFERS" & xx$expected == "20.10" & xx$scraped == "20.1"))

new_dir()
lr <- listing_rows()
i <- match("61", SC$instrument_id)
shortclause <- function(r) sprintf(
  "<tr><td>%s</td><td>%s <a href=\"%s\">Download</a></td><td>%s</td><td>%s</td><td><a href=\"/agreement/detail/%s.html\">%s</a></td><td>%s</td></tr>",
  r$num, r$title, r$pdf, r$sig, r$clause, r$did, r$status, r$eif)
lr[[i]]$clause <- "Upon notification."
put("listing_all.html", listing_html(lr[i], header = FALSE, row_fun = shortclause))
r <- run(); ins <- rd("pilot_instruments.csv", PORTAL_DIR)
check("a title cell with a 'Download' link is not taken for the clause; a short clause is captured",
      ins$eif_clause_text[ins$instrument_id == "61"] == "Upon notification." &&
        grepl("Trade in Services", ins$title[ins$instrument_id == "61"]))

cat("\n== dates, upload stamps, attribution ==\n")
nb <- function(s) gsub(" ", NBSP, s, fixed = TRUE)
check("a date typed with non-breaking spaces is read", identical(as.character(find_dates(nb("26 January 2015"))), "2015-01-26"))
check("'5 Jul. 2025' is read", identical(as.character(find_dates("5 Jul. 2025")), "2025-07-05"))
check("a two-digit year is not read as the year 19", length(find_dates("20/11/19")) == 0)
check("an impossible date is not read", length(find_dates("31/02/2019")) == 0)
check("two dates in one string come back in order", identical(as.character(find_dates("note 12 November 2019, received 20 November 2019")), c("2019-11-12", "2019-11-20")))
new_dir()
rows <- dep_rows("61.19")
i_brn <- which(vapply(rows, function(r) r$member == "Brunei Darussalam", logical(1)))
two_dates <- function(r) sprintf("<tr><td>%s</td><td>%s</td><td>%s</td><td><a href=\"%s\">%s</a></td></tr>",
                                 r$member, if (r$member == "Brunei Darussalam") "12 November 2019" else "", r$date, r$href, r$type)
page <- detail_html(title_of("61.19"), rows, row_fun = two_dates)
put("detail_308.html", sub("<th>Member State</th><th>Date</th>", "<th>Member State</th><th>Note dated</th><th>Date of deposit</th>", page, fixed = TRUE))
r <- run(); chk <- rd("r10_pilot_checks.csv")
xb <- res_of(chk, "1 ", "61.19", "BRN", "^date")
check("a row with a note date before the deposit date: the mismatch says the expected date is on the row",
      nrow(xb) == 1 && (xb$result == "same" || grepl("another date on the same row", xb$note)), paste(xb$result, xb$note))
new_dir()
rows <- dep_rows("61.21")
rows[[1]]$href <- "/media/download/20151201101010.PDF"; rows[[2]]$href <- "/media/download/20161101101010_signed.pdf"
rows[[3]]$href <- "/media/download/19990101101010.pdf"
put("detail_331.html", detail_html(title_of("61.21"), rows))
r <- run(); dp <- rd("pilot_deposits.csv", PORTAL_DIR); chk <- rd("r10_pilot_checks.csv")
check("upload stamps are read from .PDF and from names with a suffix",
      sum(dp$upload_ts %in% c("2015-12-01 10:10:10", "2016-11-01 10:10:10")) == 2)
check("an upload stamp earlier than the date on the row is reported", any(chk$test == "upload stamp" & chk$result == "DIFFERS"))

new_dir()
lr <- listing_rows(); lr <- set_row(lr, "61.19", did = "999")
put("listing_all.html", listing_html(lr))
put("detail_999.html", faithful_detail("61.19"))
r <- run(); chk <- rd("r10_pilot_checks.csv"); dp <- rd("pilot_deposits.csv", PORTAL_DIR)
xd <- chk[chk$test == "crosswalk" & chk$instrument_id %in% "61.19", ]
check("seed id 308, listing link 999: both ids are reported", any(xd$expected == "308" & xd$scraped == "999"))
check("... and the deposits of the page the listing links to are attributed to the instrument, flagged",
      sum(dp$instrument_id %in% "61.19") >= 10 && all(grepl("the id on file is 308", dp$attributed_by[dp$instrument_id %in% "61.19"])))

new_dir()
put("detail_195.html", detail_html("ASEAN Framework Agreement on Services", dep_rows("61.1")))      # the wrong page under 61.10's name
put("detail_204.html", detail_html("Protocol to Implement the Fifth Package of Commitments under the ASEAN Framework Agreement on Services", dep_rows("61.11")))  # general-track page under the air-transport id
r <- run(); chk <- rd("r10_pilot_checks.csv")
check("a page whose title is another instrument's is reported",
      any(chk$test == "crosswalk" & chk$instrument_id %in% "61.10" & chk$result == "DIFFERS"))
x11 <- res_of(chk, "1 ", "61.11")
check("a general-track page saved under an air-transport id is not used for the test",
      nrow(x11) > 0 && all(x11$result == "not tested") && all(grepl("title", x11$note)))

new_dir()
sig_tab <- "<p>Signatories</p><table><tr><td>Brunei Darussalam</td><td>15 November 2019</td></tr><tr><td>Myanmar</td><td>15 November 2019</td></tr></table>"
put(sprintf("detail_%s.html", did_of("61.27")), detail_html(title_of("61.27"), dep_rows("61.27"), tag = "div", before = sig_tab))
r <- run(); chk <- rd("r10_pilot_checks.csv"); dp <- rd("pilot_deposits.csv", PORTAL_DIR)
check("heading in a plain block, signatories table first: the deposit table is the one read",
      all(res_of(chk, "1 ", "61.27")$result == "same") && !any(dp$d_rat %in% "2019-11-15") && all(dp$table_found_by == "heading"))
new_dir()
put(sprintf("detail_%s.html", did_of("61.27")), detail_html(title_of("61.27"), dep_rows("61.27"), heading = "Deposits"))
r <- run(); chk <- rd("r10_pilot_checks.csv")
x <- res_of(chk, "1 ", "61.27")
check("no 'Instruments of Ratification' heading: the fallback table is not allowed to carry the test",
      nrow(x) > 0 && all(x$result == "not tested"))
new_dir()
put("detail_777.html", faithful_detail("61.21"))
put("detail_331.html", faithful_detail("61.21"))
r <- run(); dp <- rd("pilot_deposits.csv", PORTAL_DIR); chk <- rd("r10_pilot_checks.csv")
check("a detail page linked to no instrument is reported and does not make a joint instrument",
      any(chk$test == "crosswalk" & grepl("detail_777.html", chk$scraped)) && !any(dp$joint_instrument == "1"))

cat("\n== robots.txt ==\n")
rb <- function(txt) parse_robots(charToRaw(txt))
al <- function(path, txt) robots_allows(path, rb(txt))
check("a literal prefix is honoured", !al("/agreement/detail/5.html", "User-agent: *\nDisallow: /agreement/detail/") && al("/media/x", "User-agent: *\nDisallow: /agreement/detail/"))
check("a wildcard pattern is honoured", !al("/agreement/detail/5.html", "User-agent: *\nDisallow: /agreement/detail/*"))
check("an end anchor is honoured", !al("/a/b.html", "User-agent: *\nDisallow: /*.html$") && al("/a/b.html?x=1", "User-agent: *\nDisallow: /*.html$"))
check("'Disallow: *' forbids everything", !al("/", "User-agent: *\nDisallow: *"))
check("a byte-order mark does not hide the first group",
      !robots_allows("/agreement/x", parse_robots(c(as.raw(c(0xEF, 0xBB, 0xBF)), charToRaw("User-agent: *\nDisallow: /agreement/")))))
check("CR-only line ends are read", !al("/agreement/x", "User-agent: *\rDisallow: /agreement/\r"))
check("two User-agent lines with a comment between them stay one group",
      !al("/x/1", "User-agent: somebot\n# a comment\nUser-agent: *\nDisallow: /x/"))
check("rules addressed to this agent by name apply", !al("/y/1", "User-agent: asean-ratification-research-pilot\nDisallow: /y/\n\nUser-agent: *\nDisallow:"))
check("rules for another agent do not apply", al("/z/1", "User-agent: otherbot\nDisallow: /z/\n\nUser-agent: *\nDisallow:"))
check("Crawl-delay is read", identical(rb("User-agent: *\nCrawl-delay: 10\nDisallow: /a")$crawl_delay, 10))
check("an empty Disallow allows everything", al("/anything", "User-agent: *\nDisallow:"))

cat("\n== online mode against a stub (no network) ==\n")
new_dir(); reset_stub(good_site)
r <- run("--online"); chk <- rd("r10_pilot_checks.csv"); fl <- rd("_fetch_log.csv", RAW)
check("a healthy site: robots.txt, the root, 32 detail pages on file, then 4 found on the listing (38 requests)",
      r$code == 0 && length(stub$calls) == 38 && stub$calls[1] == paste0(BASE, "/robots.txt") && stub$calls[2] == paste0(BASE, "/"),
      as.character(length(stub$calls)))
check("... every request is logged, robots.txt included, and each page was fetched once",
      nrow(fl) == 38 && fl$file[1] == "robots.txt" && !any(duplicated(stub$calls)))
check("... and all four tests pass on the faithful pages", all(vapply(1:4, function(k) grepl(sprintf("Test %d: PASS", k), r$status), logical(1))), r$status)
n0 <- length(stub$calls)
net$n <- 0L; net$halt <- NA_character_
r <- run("--online")
check("a second run fetches no cached page again (robots.txt only)", length(stub$calls) == n0 + 1)

new_dir(); reset_stub(function(url) if (url_path(url) == "/robots.txt") ok_html("Too many requests", st = 429, ct = "text/plain") else good_site(url))
r <- run("--online")
check("robots.txt answered 429: one request, BLOCKED, exit 4", r$code == 4 && length(stub$calls) == 1 && grepl("^BLOCKED", r$status))
new_dir(); reset_stub(function(url) list(ok = FALSE, error = "Timeout was reached"))
r <- run("--online")
check("a time-out on the first request: one request, BLOCKED, exit 4", r$code == 4 && length(stub$calls) == 1 && grepl("^BLOCKED", r$status))
new_dir(); reset_stub(function(url) if (url_path(url) == "/robots.txt") ok_html("<!DOCTYPE html><html><body>Hacked</body></html>") else good_site(url))
r <- run("--online")
check("an HTML page at /robots.txt: STOPPED, exit 5, nothing else requested", r$code == 5 && length(stub$calls) == 1 && grepl("^STOPPED", r$status))
new_dir(); reset_stub(function(url) if (url_path(url) == "/robots.txt") ok_html("", st = 302, loc = "https://elsewhere.example/robots.txt") else good_site(url))
r <- run("--online")
check("robots.txt redirected to another host: not followed, STOPPED, exit 5", r$code == 5 && length(stub$calls) == 1)
new_dir(); reset_stub(function(url) if (url_path(url) == "/robots.txt")
  list(ok = TRUE, status = 200, content_type = "text/plain", location = NA_character_, body = charToRaw("User-agent: *\nDisallow: /agreement/detail/*\n")) else good_site(url))
r <- run("--online")
check("robots.txt disallows the detail pages by wildcard: STOPPED, exit 5, no page requested", r$code == 5 && length(stub$calls) == 1)
new_dir(); k <- 0L
reset_stub(function(url) { if (grepl("/agreement/detail/", url)) { k <<- k + 1L; if (k == 3L) return(ok_html("Too many requests", st = 429)) }; good_site(url) })
r <- run("--online")
check("a 429 in mid-run ends the requests of that run", sum(grepl("/agreement/detail/", stub$calls)) == 3 && grepl("Requests ended early", r$status))
new_dir(); reset_stub(function(url) if (url_path(url) == "/") ok_html("", st = 301, loc = "https://evil.example/") else good_site(url))
r <- run("--online")
check("the root redirects to another host: not followed and the requests end", length(stub$calls) == 2 && !file.exists(file.path(RAW, "listing_home.html")))
new_dir(); reset_stub(function(url) if (url_path(url) == "/") ok_html("", st = 302, loc = "/home/") else if (url_path(url) == "/home/") ok_html(listing_html(listing_rows())) else good_site(url))
r <- run("--online")
check("a redirect inside the host is followed as a request of its own", stub$calls[3] == paste0(BASE, "/home/") && file.exists(file.path(RAW, "listing_home.html")))
new_dir(); reset_stub(function(url) if (grepl("/agreement/detail/", url)) ok_html(paste0("<html><body>", strrep("Access denied. ", 30), "</body></html>")) else good_site(url))
r <- run("--online")
check("a substitute page served with HTTP 200 is not cached under the expected name",
      length(list.files(RAW, pattern = "^detail_")) == 0 && length(list.files(REJECTED)) > 0)
new_dir(); MIN_GAP <- 0.3; net$gap <- 0.3
reset_stub(good_site)
for (u in sprintf("%s/agreement/detail/%s.html", BASE, c("195", "204", "196", "201"))) fetch_page(u, basename(u), "detail")
check("requests start at least the gap apart", all(diff(stub$times) >= 0.29), paste(round(diff(stub$times), 2), collapse = " "))
MIN_GAP <- 0

res <- do.call(rbind, results)
cat(sprintf("\n%d check(s): %d passed, %d FAILED.\n", nrow(res), sum(res$ok), sum(!res$ok)))
if (any(!res$ok)) { cat("FAILED:\n"); cat(paste0("  - ", res$check[!res$ok]), sep = "\n"); quit(save = "no", status = 1) }
quit(save = "no", status = 0)
