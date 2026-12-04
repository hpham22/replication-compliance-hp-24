# =============================================================================
# tests/test_r10_pilot.R -- regression tests for r10_portal_pilot.R
#
# EVERY PAGE USED HERE IS MADE UP. No page in this file was served by the
# ASEAN portal: the pages are written by this script into a temporary
# directory, from HP's backlog and the crosswalk. Their LAYOUT copies the
# portal's real pages as first seen on 2026-12-03 (the markup of one listing
# page and one detail page); their content is invented. They exercise the
# parser's code paths and the logic of the acceptance tests. Whether the
# parser reads the portal correctly is shown by the pilot's run on the real
# pages, not here.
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
SHIPPED <- list(MIN_GAP = MIN_GAP, MAX_REQUESTS = MAX_REQUESTS, MAX_HOPS = MAX_HOPS, COOL_OFF = COOL_OFF,
                MAX_CRAWL_DELAY = MAX_CRAWL_DELAY, REPO_HOLD = REPO_HOLD, REPO_WINDOWS = REPO_WINDOWS)   # the values as shipped
MIN_GAP <- 0   # the stub is not a network; spacing has its own checks below
# Nothing in this file may reach the network, whatever the script does: the
# real transport function is swapped for a stub at once, and httr's own GET
# is replaced by a function that stops.
real_http_get <- http_get
utils::assignInNamespace("GET", function(...) stop("THE TESTS MUST NOT TOUCH THE NETWORK"), ns = "httr")
# R's own readers take an address as readily as a file (xml2 opens it through curl::curl): that door is shut and watched too
curl_hits <- 0L
if (requireNamespace("curl", quietly = TRUE))
  utils::assignInNamespace("curl", function(...) { curl_hits <<- curl_hits + 1L; stop("THE TESTS MUST NOT TOUCH THE NETWORK") }, ns = "curl")
stub <- new.env(); stub$calls <- character(0); stub$times <- numeric(0)
stub$responder <- function(url) stop("no responder set")
http_get <- function(url, getter = NULL) {
  stub$calls <- c(stub$calls, url); stub$times <- c(stub$times, as.numeric(Sys.time()))
  stub$responder(url)
}
reset_stub <- function(responder) { stub$calls <- character(0); stub$times <- numeric(0); stub$responder <- responder }

repo_snapshot <- function() {
  f <- list.files(c("data", "output"), recursive = TRUE, full.names = TRUE, all.files = TRUE)
  i <- file.info(f)
  paste(f, i$size, as.numeric(i$mtime))
}
SNAP0 <- repo_snapshot()
results <- list()
check <- function(name, cond, detail = "") {
  ok <- isTRUE(tryCatch(cond, error = function(e) FALSE))
  results[[length(results) + 1]] <<- data.frame(check = name, ok = ok, stringsAsFactors = FALSE)
  cat(sprintf("%s  %s%s\n", if (ok) "ok  " else "FAIL", name, if (!ok && nzchar(detail)) paste0("  [", detail, "]") else ""))
  invisible(ok)
}

# --- fixtures ---------------------------------------------------------------------
# The made-up pages follow the portal's real layout as first seen on
# 2026-12-03 (see the header of r10_portal_pilot.R): a listing table whose
# title cell spans two columns, sub-instruments' rows with their number in the
# first of the two, the EIF date in the status cell after the status, the
# deposit list of each row inside an HTML comment; a detail page with a
# numbered deposit table under "Instruments of Ratification" and the
# instrument's own details inside a commented-out block. A second, plainer
# layout (layout = "columns": one column per field, an EIF date column of its
# own) is kept for the rules that read a table without the portal's header.
bk_all <- read_chr(BK_PATH)
SCOPE <- build_scope()
SC <- SCOPE$scope; REF <- SCOPE$ref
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
  sprintf("%02d %s %s", as.integer(format(d, "%d")), month.name[as.integer(format(d, "%m"))], format(d, "%Y"))
}
# ids for the four pilot instruments that have none on file (made up, for the test)
FAKE_ID <- c("53.5" = "901", "53.7" = "902", "61" = "903", "61.6" = "904")
did_of <- function(id) {
  x <- SC$portal_detail_id[match(id, SC$instrument_id)]
  ifelse(is.na(x), unname(FAKE_ID[id]), x)
}
title_of <- function(id) clean_txt(gsub("\\([^)]*\\)", "", REF$title[match(id, REF$instrument_id)]))   # the title on file
sign_of <- function(id) REF$d_sign[match(id, REF$instrument_id)]                                       # the signing date on file
pdf_href <- function(id, member, d) {
  if (member == "BRN" && id %in% c("61.19", "61.21") && identical(as.character(d), "2019-11-20"))
    return("https://agreement.asean.org/media/download/20191121093000.pdf")              # the one joint instrument on file
  ix <- match(id, SC$instrument_id)
  sprintf("https://agreement.asean.org/media/download/%s%02d%02d%02d.pdf", format(as.Date(d) + 1, "%Y%m%d"),
          10L + (ix %/% 60L), ix %% 60L, match(member, names(NAMES)))
}
dep_rows <- function(id) {
  b <- bk_all[bk_all$instrument_id == id & !bk_all$absent %in% "1", ]
  rows <- lapply(seq_len(nrow(b)), function(i) list(
    member = NAMES[[b$member[i]]], date = fmt_date(b$d_rat[i]),
    type = if (is.na(b$act_type[i])) "Instrument" else ACT_LABEL[[b$act_type[i]]],
    href = pdf_href(id, b$member[i], b$d_rat[i])))
  # where every backlog row says "no record" (61.5, 61.7) the made-up page
  # shows one row, for a member the backlog does not cover (the table with no
  # row at all has checks of its own further down)
  if (!length(rows) && id %in% bk_all$instrument_id) {
    m <- setdiff(names(NAMES)[1:10], bk_all$member[bk_all$instrument_id == id])[1]
    rows <- list(list(member = NAMES[[m]], date = "01 January 2010", type = "Instrument of Ratification",
                      href = pdf_href(id, m, "2010-01-01")))
  }
  rows
}
ONLY_ABSENT <- names(which(tapply(bk_all$absent %in% "1", bk_all$instrument_id, all)))
CLAUSE <- "This Protocol shall enter into force upon the deposit of instruments of ratification or acceptance by all signatory governments with the Secretary-General of ASEAN."
STATUS_TXT <- c(in_force = "In Force (IF)", not_yet_in_force = "Not In Force (NIF)",
                terminated = "Terminated", expired = "Expired")
listing_rows <- function(ids = SC$instrument_id) lapply(ids, function(id) {
  f <- FI[match(id, FI$instrument_id), ]
  st <- if (is.na(f$inst_status)) "In Force (IF)" else STATUS_TXT[[f$inst_status]]
  eif <- if (f$eif_verify_flag %in% 1 && !is.na(coalesce(f$d_eif_verified, f$d_eif_final)))
    fmt_date(coalesce(f$d_eif_verified, f$d_eif_final)) else ""
  list(num = SC$portal_id[match(id, SC$instrument_id)], title = title_of(id),
       pdf = sprintf("https://agreement.asean.org/media/download/200001011200%02d.pdf", match(id, SC$instrument_id)),
       place = "Bangkok, Thailand", sigdate = fmt_date(sign_of(id)), clause = CLAUSE,
       status = st, did = did_of(id), eif = eif, deps = dep_rows(id), linked = TRUE)
})
row_of <- function(id) listing_rows(id)[[1]]

# -- a detail page --
row_html <- function(r) sprintf(
  "<tr><td style=\"width: 200px; text-align: center;\">%s</td><td style=\"text-align: center; width: 150px;\">%s</td><td style=\"width: 200px;\"><a target=\"_blank\" href=\"%s\">%s</a></td></tr>",
  r$member, r$date, r$href, if (is.null(r$link)) r$type else r$link)
block_html <- function(title, info = NULL, did = NULL) paste0(
  "<!-- <p class=\"asean-title-top\">Document Details</p><hr /> -->\n<!--\n<p class=\"asean-title-top\">", title, "</p>",
  if (is.null(did)) "" else sprintf("<div style=\"text-align: left;\"><a target=\"_blank\" href=\"https://agreement.asean.org/feed/detail/%s.html\">Feed</a></div>", did),
  if (is.null(info)) "" else paste0(
    "<table class=\"asean-agreement-info\">",
    "<tr><td>Pillar</td><td>:</td><td>ASEAN ECONOMIC COMMUNITY</td></tr>",
    "<tr><td>Place of Signature</td><td>:</td><td>", info$place, "</td></tr>",
    "<tr><td>Date of Signature</td><td>:</td><td>", info$sigdate, "</td></tr>",
    "<tr><td>Ratification/Acceptance/Notification</td><td>:</td><td>", info$clause, "</td></tr>",
    "<tr><td>Document/External Information Source</td><td>:</td><td><a href='", info$pdf, "'>Download</a></td></tr>",
    "<tr><td>Status</td><td>:</td><td>", info$status, "</td></tr>",
    "<tr><td>Date of Entry Into Force (EIF)</td><td>:</td><td>", info$eif, "</td></tr></table>"),
  "<hr />\n-->\n")
detail_html <- function(title, rows, heading = "Instruments of Ratification", tag = "p",
                        header = TRUE, before = "", row_fun = row_html, title_in = "comment", info = NULL, did = NULL) {
  body_rows <- vapply(seq_along(rows), function(k)
    sub("^<tr>", sprintf("<tr><td style=\"text-align: center;\">%d. </td>", k), row_fun(rows[[k]])), character(1))
  paste0("<!DOCTYPE html><html><head><title>Document Detail</title></head><body>",
         "<div class=\"asean-header\"><p class=\"asean-header-title\"><b>ASEAN</b> Legal Instruments</p></div>",
         if (title_in == "comment") block_html(title, info, did) else if (title_in == "h1") paste0("<h1>", title, "</h1>") else "",
         before,
         "<", tag, " class=\"asean-place-title\">", heading, "</", tag, ">",
         "<div><table id=\"table_id\" class=\"table asean-list-table\">",
         if (header) "<thead><tr><th>No.</th><th>Member State</th><th>Date</th><th>Document Type</th></tr></thead>" else "",
         "<tbody>", paste(body_rows, collapse = ""),
         "</tbody></table></div><div class=\"footer\">Treaty Division (made-up test page)</div></body></html>")
}
faithful_detail <- function(id) detail_html(title_of(id), dep_rows(id), info = row_of(id), did = did_of(id))

# -- a listing page --
listed_html <- function(deps) if (!length(deps)) "" else paste0(
  "<ol style=\"text-align: left;\">", paste(vapply(deps, function(d) sprintf(
    "<li><a id=\"ajax_load\" href=\"https://agreement.asean.org/search/advance.html?id_country=1&type=ins\">%s</a>: %s <div>(<a target=\"_blank\" href=\"%s\">%s</a>)</div></li>",
    d$member, d$date, d$href, d$type), character(1)), collapse = ""), "</ol>")
lrow_html <- function(r) {
  title_cell <- sprintf("<a target=\"_blank\" href=\"%s\">%s</a>", r$pdf, r$title)
  first <- if (grepl(".", r$num, fixed = TRUE))
    sprintf("<td></td><td>%s.</td><td style=\"width: 190px;\">%s</td>", r$num, title_cell)
  else sprintf("<td style=\"text-align: center;\">%s. </td><td style=\"width: 190px;\" colspan=\"2\">%s</td>", r$num, title_cell)
  status <- if (isTRUE(r$linked))
    sprintf("<div style='font-weight: bold;'><a id='ajax_load' data-title='Document Detail' href='https://agreement.asean.org/agreement/detail/%s.html'>%s</a></div>", r$did, r$status)
  else sprintf("<div style=\"text-align: left\">%s</div>", r$status)
  paste0("<tr>", first,
         sprintf("<td style=\"text-align: center; width: 150px;\"><div style=\"font-weight: bold;\"><a id='ajax_load' href='https://agreement.asean.org/search/advances.html?signature_place=%s&type=docs'>%s</a></div> %s</td>",
                 r$place, r$place, r$sigdate),
         "<td>", r$clause, "</td>",
         "<td style=\"width: 220px; text-align: center;\">", status, "\n", r$eif,
         "\n<!-- Into Force -->\n<!--\n", listed_html(r$deps), "\n-->\n<!-- End of Into Force -->\n</td>",
         "<!-- <td><a title=\"Detail of Instrument\" href=\"https://agreement.asean.org/agreement/detail/", r$did, ".html\">Detail</a></td> -->",
         "</tr>")
}
# the plainer layout: one cell per field, the EIF date in a column of its own
lrow_cols <- function(r) sprintf(
  "<tr><td>%s</td><td><a href=\"%s\">%s</a></td><td>%s, %s</td><td>%s</td><td><a href=\"/agreement/detail/%s.html\">%s</a></td><td>%s</td></tr>",
  r$num, r$pdf, r$title, r$place, r$sigdate, r$clause, r$did, r$status, r$eif)
pager_html <- function(page, last) paste0(
  "<div class=\"pagination pagination-centered\"><ul>",
  paste(vapply(seq_len(last), function(k) if (k == page) sprintf("<li class=\"active\"><span>%d</span></li>", k)
               else sprintf("<li class=\"disable\"><a href=\"https://agreement.asean.org/home/index/%d.html\">%d</a></li>", k, k), character(1)), collapse = ""),
  if (page < last) sprintf("<li class=\"disable\"><a href=\"https://agreement.asean.org/home/index/%d.html\">Last &rsaquo;</a></li>", last) else "",
  "</ul></div>")
listing_html <- function(rows, header = TRUE, row_fun = NULL,
                         layout = if (is.null(row_fun) && header) "real" else "columns", page = 1L, last = 1L) {
  if (layout == "real") return(paste0(
    "<script type=\"text/javascript\">$(document).ready(function(){ });</script><hr />",
    "<div class=\"index-list-box\"><h4>List of Instruments</h4>",
    "<table id=\"table_id\" class=\"table sortable\"><thead><tr><th style=\"width: 20px;\">No.</th><th colspan=\"2\" width=\"30%\">Name of Instrument</th>",
    "<th>Signature</th><th width=\"30%\">Ratification/Acceptance/ Notification</th><th>Status</th><!-- <th>Actions</th> --></tr></thead><tbody>",
    "<tr><td colspan=\"7\"><strong style=\"font-size:18px\">ASEAN ECONOMIC COMMUNITY</strong></td></tr>",
    paste(vapply(rows, if (is.null(row_fun)) lrow_html else row_fun, character(1)), collapse = ""),
    "</tbody></table>", pager_html(page, last), "</div>"))
  paste0("<!DOCTYPE html><html><head><title>ASEAN Legal Instruments</title></head><body><h1>ASEAN Legal Instruments</h1><table>",
         if (header) "<tr><th>No.</th><th>Title</th><th>Place and Date of Signature</th><th>Entry into Force Provision</th><th>Status</th><th>Date of Entry into Force</th></tr>" else "",
         paste(vapply(rows, if (is.null(row_fun)) lrow_cols else row_fun, character(1)), collapse = ""), "</table></body></html>")
}

new_dir <- function(hold = NULL) {
  root <- tempfile("r10test_"); dir.create(root)
  PORTAL_DIR <<- file.path(root, "portal"); REVIEW_DIR <<- file.path(root, "review")
  RAW <<- file.path(PORTAL_DIR, "raw"); REJECTED <<- file.path(RAW, "_rejected")
  HOLD_FILE <<- file.path(PORTAL_DIR, "HOLD.txt"); PROV_FILE <<- file.path(RAW, "_provenance.csv")
  WINDOWS_FILE <<- file.path(PORTAL_DIR, "suspect_windows.csv")
  FETCH_LOG <<- file.path(RAW, "_fetch_log.csv")
  STATUS_FILE <<- file.path(REVIEW_DIR, "r10_pilot_status.txt"); LOG_FILE <<- file.path(REVIEW_DIR, "r10_pilot_log.txt")
  dir.create(RAW, recursive = TRUE); dir.create(REVIEW_DIR, recursive = TRUE)
  REPO_HOLD <<- file.path(root, "no_repo_hold.txt")   # the repository's real hold is not this test's subject
  REPO_WINDOWS <<- file.path(root, "no_repo_windows.csv")   # nor is its record of the period 2026-11-29 to 2026-12-03
  net_reset()
  if (!is.null(hold)) writeLines(c("hold: yes", paste("since:", hold), "reported_by: test", "reason: made-up hold for the test."), HOLD_FILE)
  invisible(root)
}
put <- function(file, html) writeLines(html, file.path(RAW, file), useBytes = TRUE)
run <- function(args = character(0)) {
  # any R error of main() gives code -1 and its message, so that a broken rule shows as a FAILED check and not as a stopped test file
  code <- NA_integer_; err <- NA_character_
  out <- capture.output(code <- tryCatch({ main(args); 0L }, r10_exit = function(e) e$code,
                                         error = function(e) { err <<- conditionMessage(e); -1L }))
  list(code = code, out = out, err = err,
       status = if (file.exists(STATUS_FILE)) readLines(STATUS_FILE, warn = FALSE) else NA_character_)
}
# a page may be asked for only inside an online run: a test that calls fetch_page() by itself opens one first
open_run <- function() { net_reset(); net$open <- TRUE }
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

ok_html <- function(html, st = 200, ct = "text/html; charset=utf-8", loc = NA_character_)
  list(ok = TRUE, status = st, content_type = ct, location = loc, body = charToRaw(html))
# the made-up site: robots.txt, a root that is only a shell, the listing on two
# pages, the explanatory notes, and a detail page per pilot instrument
LIST_ROWS <- listing_rows(); HALF <- ceiling(length(LIST_ROWS) / 2)
listing_page <- function(n) listing_html(if (n == 1) LIST_ROWS[seq_len(HALF)] else LIST_ROWS[-seq_len(HALF)], page = n, last = 2L)
NOTES_HTML <- paste0("<!DOCTYPE html><html><head><title>Explanatory Notes</title></head><body><h4>Explanatory Notes</h4><p>",
                     "1. The Matrix covers legal instruments by which the consent to be bound is expressed through signature, or through signature subject to ratification and/or acceptance. ",
                     strrep("A made-up explanatory note for the test. ", 8), "</p></body></html>")
SHELL_HTML <- paste0("<!DOCTYPE html><html><head><title>List of Agreements</title></head><body><div id=\"search_result\"></div>",
                     "<script>load(\"https://agreement.asean.org/search/ajax_list_data/1.html\",\"#search_result\");</script><p>",
                     strrep("ASEAN Legal Instruments. ", 12), "</p></body></html>")
good_site <- function(url) {
  p <- url_path(url)
  if (p == "/robots.txt") return(list(ok = TRUE, status = 200, content_type = "text/plain", location = NA_character_,
                                      body = charToRaw("User-agent: *\nDisallow: /admin/\n")))
  if (p == "/") return(ok_html(SHELL_HTML))
  if (p == NOTES_PATH) return(ok_html(NOTES_HTML))
  lm <- regmatches(p, regexec("^/search/ajax_list_data/([12])\\.html$", p))[[1]]
  if (length(lm) == 2) return(ok_html(listing_page(as.integer(lm[2]))))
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
      sum(grepl("^date|^the member has no row", t1$note)) == 80 && all(t1$result == "same"),
      paste(table(t1$result), collapse = "/"))
check("faithful pages: test 2 covers the 81 notes rows and all agree",
      sum(grepl("^date|^the member has no row", t2$note)) == 81 &&
        all(t2$result %in% c("same", "listed")),
      paste(table(t2$result), collapse = "/"))
check("faithful pages: a portal row for a member HP's notes do not cover is listed, not failed",
      sum(t2$result == "listed") == length(ONLY_ABSENT) && all(t2$instrument_id[t2$result == "listed"] %in% ONLY_ABSENT))
check("faithful pages: one row per pilot instrument, every one with a listing row", nrow(ins) == 36 && all(ins$listing_row == "TRUE"))
check("faithful pages: test 3 has no difference and test 4 captures all 36 clauses",
      !any(chk$result[startsWith(chk$test, "3 ")] == "DIFFERS") && sum(chk$result[startsWith(chk$test, "4 ")] == "same") == 36)
check("faithful pages: tests 1 and 4 get a verdict; tests 2 and 3 are comparisons with their differences counted",
      grepl("Test 1: PASS", r$status) && grepl("Test 2: COMPARED, 0 difference(s) listed", r$status, fixed = TRUE) &&
        grepl("Test 3: COMPARED", r$status) && grepl("Test 4: PASS", r$status) && grepl("other checks not made: 0", r$status))
check("faithful pages: every usable page has its title confirmed", all(grepl("^confirmed", ins$detail_identity[ins$detail_usable %in% "TRUE"])))
check("faithful pages: the joint instrument on file is found through its shared PDF address",
      any(chk$test == "joint instrument" & chk$result == "same") &&
        all(dp$joint_instrument[dp$member == "BRN" & dp$instrument_id %in% c("61.19", "61.21") & dp$d_rat == "2019-11-20"] == "1") &&
        sum(dp$joint_instrument == "1") == 2)
check("faithful pages: the mismatch file holds no difference", !any(mm$result == "DIFFERS"), paste(unique(mm$note[mm$result == "DIFFERS"]), collapse = "; "))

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
check("no page at all: exit 6; the status says NOT RUN and carries the earlier BLOCKED record, which stays in the log",
      r$code == 6 && grepl("^NOT RUN", r$status) && grepl("Earlier record: BLOCKED 2026-11-29: earlier record.", r$status, fixed = TRUE) &&
        any(grepl("BLOCKED 2026-11-29", readLines(LOG_FILE))))

cat("\n== pages that cannot be trusted must not pass a 'no record' row ==\n")
new_dir()
put("listing_all.html", listing_html(listing_rows()))
put(sprintf("detail_%s.html", did_of("61.7")),
    "<html><head><title>ASEAN</title></head><body><h1>Site under maintenance</h1><p>Please come back later. ASEAN Secretariat.</p></body></html>")
put(sprintf("detail_%s.html", did_of("61.5")), detail_html(title_of("61.5"), list(), header = FALSE))   # a bare, empty table: nothing says it was read
r21 <- dep_rows("61.21"); r21[[length(r21) + 1]] <- list(member = "Myanmar", date = "5 Jul. 2025", type = "Instrument of Ratification", href = "/media/download/20250706101010.pdf")
put(sprintf("detail_%s.html", did_of("61.21")), detail_html(title_of("61.21"), r21))
r <- run(); chk <- rd("r10_pilot_checks.csv")
x7 <- res_of(chk, "2 ", "61.7"); x5 <- res_of(chk, "2 ", "61.5")
check("a page with no table: its rows are 'not tested', none agrees", nrow(x7) > 0 && all(x7$result == "not tested"), paste(table(x7$result), collapse = "/"))
check("a page whose table has neither a header row nor a record: its rows are 'not tested', none agrees", nrow(x5) > 0 && all(x5$result == "not tested"), paste(table(x5$result), collapse = "/"))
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
        ins2$d_signature[ins2$instrument_id == "61"] == sign_of("61") && all(ins2$clause_like %in% "TRUE") &&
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
  "<tr><td>%s</td><td>%s <a href=\"%s\">Download</a></td><td>%s, %s</td><td>%s</td><td><a href=\"/agreement/detail/%s.html\">%s</a></td><td>%s</td></tr>",
  r$num, r$title, r$pdf, r$place, r$sigdate, r$clause, r$did, r$status, r$eif)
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
x19 <- res_of(chk, "1 ", "61.19", note = "^date")
check("a note-date column before the deposit-date column: the deposit date is taken on all ten rows",
      nrow(x19) == 10 && all(x19$result == "same") && all(grepl("date column", x19$note)), paste(table(x19$result), collapse = "/"))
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
pg <- rd("pilot_instruments.csv", PORTAL_DIR)
check("no 'Instruments of Ratification' heading: a fallback table is found, and it is not allowed to carry the test",
      nrow(x) > 0 && all(x$result == "not tested") &&
        grepl("^fallback", pg$detail_table_found_by[pg$instrument_id == "61.27"]) && all(grepl("fallback", x$note)))
new_dir()
put("detail_777.html", faithful_detail("61.21"))
put("detail_331.html", faithful_detail("61.21"))
r <- run(); dp <- rd("pilot_deposits.csv", PORTAL_DIR); chk <- rd("r10_pilot_checks.csv")
check("a detail page linked to no instrument is reported, counted in the status line, and makes no joint instrument",
      any(chk$test == "crosswalk" & grepl("detail_777.html", chk$scraped)) && !any(dp$joint_instrument == "1") &&
        grepl("other checks not made: [1-9]", r$status))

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
check("a healthy site: robots.txt, the two listing pages, 32 detail pages on file, 4 found on the listing by their titles, the notes (40 requests)",
      r$code == 0 && length(stub$calls) == 40 && stub$calls[1] == paste0(BASE, "/robots.txt") &&
        identical(stub$calls[2:3], c(listing_url(1), listing_url(2))) && tail(stub$calls, 1) == paste0(BASE, NOTES_PATH),
      as.character(length(stub$calls)))
check("... the site root is never asked for (it is a shell), and the last listing page comes from the pager",
      !paste0(BASE, "/") %in% stub$calls && all(file.exists(file.path(RAW, c(listing_file(1), listing_file(2))))) &&
        !file.exists(file.path(RAW, listing_file(3))))
check("... every request is logged, robots.txt included, and each page was fetched once",
      nrow(fl) == 40 && fl$file[1] == "robots.txt" && !any(duplicated(stub$calls)))
check("... the explanatory notes are saved, and are not read as a listing or a detail page",
      file.exists(file.path(RAW, NOTES_FILE)) && grepl("2 listing page(s) and 36 detail page(s) read", r$status, fixed = TRUE))
check("... and on the faithful pages tests 1 and 4 pass and tests 2 and 3 list no difference",
      grepl("Test 1: PASS", r$status) && grepl("Test 4: PASS", r$status) &&
        grepl("Test 2: COMPARED, 0 difference(s) listed", r$status, fixed = TRUE) &&
        grepl("Test 3: COMPARED, 0 difference(s) listed", r$status, fixed = TRUE), r$status)
n0 <- length(stub$calls)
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
L1 <- url_path(listing_url(1))
new_dir(); reset_stub(function(url) if (url_path(url) == L1) ok_html("", st = 301, loc = "https://evil.example/") else good_site(url))
r <- run("--online")
check("the first listing page redirects to another host: not followed and the requests end", length(stub$calls) == 2 && !file.exists(file.path(RAW, listing_file(1))))
new_dir(); reset_stub(function(url) if (url_path(url) == L1) ok_html("", st = 302, loc = "/search/ajax_list_data/1/") else
  if (url_path(url) == "/search/ajax_list_data/1/") ok_html(listing_page(1)) else good_site(url))
r <- run("--online")
check("a redirect inside the host is followed as a request of its own", stub$calls[3] == paste0(BASE, "/search/ajax_list_data/1/") && file.exists(file.path(RAW, listing_file(1))))
new_dir(); reset_stub(function(url) if (grepl("/agreement/detail/", url)) ok_html(paste0("<html><body>", strrep("Access denied. ", 30), "</body></html>")) else good_site(url))
r <- run("--online")
check("a substitute page served with HTTP 200 is not cached under the expected name",
      length(list.files(RAW, pattern = "^detail_")) == 0 && length(list.files(REJECTED)) > 0)
new_dir(); MIN_GAP <- 0.3; open_run(); net$gap <- 0.3
reset_stub(good_site)
for (u in sprintf("%s/agreement/detail/%s.html", BASE, c("195", "204", "196", "201"))) fetch_page(u, basename(u), "detail")
check("requests start at least the gap apart", all(diff(stub$times) >= 0.29), paste(round(diff(stub$times), 2), collapse = " "))
MIN_GAP <- 0


cat("\n== findings of the review of 2026-11-29: the hold and the capture dates ==\n")
prov <- function(...) writeLines(c("file,captured_on,source,saved_by,note", ...), PROV_FILE)
hold_reads <- function(lines) {   # is detail_331.html read under a hold since 2026-11-29?
  new_dir(hold = "2026-11-29"); put("detail_331.html", faithful_detail("61.21")); prov(lines)
  run()$code == 0
}
check("a capture date written day first (30/11/2026) is not taken for a date: the page is not read", !hold_reads("detail_331.html,30/11/2026,browser save,test,"))
check("a two-digit-year date (26-11-30) is not taken for a date", !hold_reads("detail_331.html,26-11-30,browser save,test,"))
check("a date typed with a space before it is read as the date it is (2026-11-30: not before the hold)", !hold_reads("detail_331.html, 2026-11-30, browser save, test,"))
check("... and a date before the hold, typed with spaces, lets the page through", hold_reads("detail_331.html, 2026-10-01, browser save, test,"))
check("two rows for one file: the later date counts, whatever the order", !hold_reads(c("detail_331.html,2026-11-30,browser save,test,", "detail_331.html,2026-10-01,browser save,test,")))
check("a row without a date beside a dated row: the page is undated", !hold_reads(c("detail_331.html,2026-10-01,browser save,test,", "detail_331.html,,browser save,test,")))
check("a note with commas and a quote mark does not break the provenance file",
      hold_reads('detail_331.html,2026-10-01,browser save,test,saved twice, once in Chrome, "again" in Firefox'))
new_dir(); put("detail_331.html", faithful_detail("61.21")); writeLines(c("name,date", "detail_331.html,2026-10-01"), PROV_FILE)
r <- run()
check("a provenance file with the wrong first line stops the run with a message (exit 7)", r$code == 7 && grepl("^STOPPED", r$status) && grepl("first line", r$status))
new_dir(); put("detail_331.html", faithful_detail("61.21")); invisible(file.create(PROV_FILE))
check("an empty provenance file is no rows, not an error", run()$code == 0)
fetch_row <- function(time, md5) write.csv(data.frame(url = "u", file = "detail_331.html", fetch_time_utc = time, http_status = "200",
  outcome = "saved", ended_run = NA, content_type = "text/html", bytes = "1", md5 = md5), FETCH_LOG, row.names = FALSE, na = "")
new_dir(hold = "2026-11-29"); put("detail_331.html", faithful_detail("61.21"))
md5 <- unname(tools::md5sum(file.path(RAW, "detail_331.html")))
fetch_row("2026-10-01T10:00:00Z", "not-this-file")
check("a fetch record whose md5 is not the file's does not date the file", run()$code == 3)
fetch_row("2026-10-01T10:00:00Z", md5)
check("... with the file's own md5 it does", run()$code == 0)
fetch_row("2026-11-28T20:00:00Z", md5)
check("a fetch late on the eve of the hold, UTC, does not count as before the hold", run()$code == 3)
bad_hold <- function(since) {
  new_dir(); writeLines(c("hold: yes", paste("since:", since), "reported_by: test", "reason: made-up."), HOLD_FILE)
  put("detail_331.html", faithful_detail("61.21")); prov("detail_331.html,2026-10-01,browser save,test,")
  run()
}
r <- bad_hold("29/11/2026")
check("a hold whose date is not YYYY-MM-DD lets nothing through and says so", r$code == 3 && grepl("unreadable date", r$status))
check("a hold dated in the future lets nothing through", bad_hold("2206-11-29")$code == 3)
new_dir(hold = "2026-11-29"); put("detail_331.html", faithful_detail("61.21")); prov("detail_331.html,2026-10-01,browser save,test,")
r <- run(); have <- file.exists(result_files())
prov("detail_331.html,2026-11-30,browser save,test,")          # the page turns out to date from after the hold began
r2 <- run()
check("when the hold comes to exclude every page, the results of the earlier run are removed",
      r$code == 0 && all(have) && r2$code == 3 && !any(file.exists(result_files())) && grepl("were removed", r2$status))

new_dir(); touched <- 0L; net$opening <- TRUE     # as inside an online run: the hold must bind there too
fake_getter <- function(...) { touched <<- touched + 1L; stop("network function called") }
writeLines(c("hold: yes", "since: 2026-11-29"), REPO_HOLD)         # the repository's hold; this run's directories are elsewhere
x <- real_http_get(paste0(BASE, "/robots.txt"), getter = fake_getter)
check("the transport itself refuses under the repository's hold, although the directories are redirected", isTRUE(x$hold) && touched == 0L)
unlink(REPO_HOLD)
x <- real_http_get(paste0(BASE, "/robots.txt"), getter = fake_getter)
check("... and with no hold it does call the network function (here a fake that stops)", touched == 1L && !isTRUE(x$hold) && !isTRUE(x$ok))
new_dir(); writeLines(c("hold: yes", "since: 2026-11-29", "reported_by: test", "reason: made-up."), REPO_HOLD)
stub_get <- http_get; http_get <- real_http_get
r <- run("--online")
http_get <- stub_get
check("--online with redirected directories is refused by the repository's hold (exit 3, nothing requested or logged)",
      r$code == 3 && grepl("^HOLD", r$status) && grepl("does not lift it", r$status) && !file.exists(FETCH_LOG))
new_dir(); k <- 0L
reset_stub(function(url) { k <<- k + 1L; if (k == 4L) writeLines(c("hold: yes", "since: 2026-11-29"), HOLD_FILE); good_site(url) })
r <- run("--online")
check("a hold that arrives during an online run stops the requests", length(stub$calls) == 4 && grepl("a hold is in force", r$status))

cat("\n== findings of the review: addresses, redirects, refusals ==\n")
check("an address with a user name in front of another host is not this host",
      !same_host("https://agreement.asean.org:443@evil.example/x") && !same_host("https://agreement.asean.org@evil.example/"))
check("another port, plain http or another host is not this host; the host's own address is",
      !same_host("https://agreement.asean.org:8443/") && !same_host("http://agreement.asean.org/") &&
        !same_host("https://evil.example/") && same_host("https://agreement.asean.org:443/a") && same_host("HTTPS://Agreement.ASEAN.org/a"))
check("a query-only redirect resolves on the page that was asked for",
      identical(resolve_url("?page=2", "https://agreement.asean.org/a/b"), "https://agreement.asean.org/a/b?page=2"))
new_dir(); reset_stub(function(url) if (grepl("/detail/195", url)) ok_html("", st = 302, loc = L1) else good_site(url))
r <- run("--online")
check("a detail page that redirects to an address already asked for is not saved under its name, and the requests end",
      !file.exists(file.path(RAW, "detail_195.html")) && grepl("/detail/195", tail(stub$calls, 1)))
new_dir(); reset_stub(function(url) if (grepl("/detail/195", url)) ok_html("", st = 302, loc = "/") else good_site(url))
r <- run("--online"); fl <- rd("_fetch_log.csv", RAW)
check("a detail page that redirects to the site root is not saved and the root is not followed; one such page does not end the run",
      !file.exists(file.path(RAW, "detail_195.html")) && !paste0(BASE, "/") %in% stub$calls && length(stub$calls) == 40)
new_dir(); reset_stub(function(url) if (grepl("/detail/195\\.html$", url)) ok_html("", st = 301, loc = "/agreement/detail/195/") else
  if (grepl("/detail/195/$", url)) ok_html(faithful_detail("61.10")) else good_site(url))
r <- run("--online")
check("a detail page that moves to the same page under another spelling is followed and saved", file.exists(file.path(RAW, "detail_195.html")))
new_dir(); reset_stub(function(url) if (grepl("/detail/195", url)) ok_html("", st = 302, loc = url) else good_site(url))
r <- run("--online")
check("a page that redirects to itself is asked for once and ends the requests", sum(grepl("/detail/195", stub$calls)) == 1 && grepl("/detail/195", tail(stub$calls, 1)))
new_dir(); reset_stub(function(url) if (grepl("/agreement/detail/", url)) ok_html(faithful_detail("61.10")) else good_site(url))
r <- run("--online"); fl <- rd("_fetch_log.csv", RAW)
check("a detail page that carries another page's id is not saved under the asked name; two such answers in a row end the requests",
      identical(list.files(RAW, pattern = "^detail_"), "detail_195.html") && sum(grepl("/agreement/detail/", stub$calls)) == 4 &&
        sum(grepl("its own feed link names detail 195, not the page asked for", fl$outcome)) == 3 && grepl("two answers were not usable, with no page saved between them", r$status))
# one body under two addresses: the site's doing when the script fetched the first copy itself, a hand-saved copy otherwise
new_dir(); open_run(); reset_stub(function(url) ok_html(NOTES_HTML))
o_first <- fetch_page(paste0(BASE, NOTES_PATH), NOTES_FILE, "notes")
out <- fetch_page(paste0(BASE, "/explanatory/other.html"), "explanatory_other.html", "notes")   # the same bytes again, under another address
check("the same body arriving under a second address, after the script saved it under the first, is not saved, and the requests end",
      o_first == "saved" && grepl("the same body was already saved under another name", out) && !file.exists(file.path(RAW, "explanatory_other.html")) && !is.na(net$halt),
      paste(o_first, "/", out))
new_dir(); open_run(); body <- listing_page(2); writeBin(charToRaw(body), file.path(RAW, "listing_copy.html"))   # the very same bytes, saved by hand
reset_stub(function(url) ok_html(body))
out <- fetch_page(listing_url(2), listing_file(2), "listing"); fl <- read_fetch_log()
check("a hand-saved copy of the page under a name of its own does not end the run: the answer is set aside and the log says which file to rename",
      grepl("^set aside: the same body already lies in the folder as listing_copy.html", out) && is.na(net$halt) &&
        !file.exists(file.path(RAW, listing_file(2))) && grepl("rename that file to listing_page02.html and enter the day it was saved in _provenance.csv", fl$outcome[nrow(fl)]) &&
        is.na(fl$ended_run[nrow(fl)]), out)
new_dir(); reset_stub(function(url) if (url_path(url) == "/robots.txt")
  list(ok = TRUE, status = 200, content_type = "text/plain", location = NA_character_, body = charToRaw("Welcome to our site.\nNothing to see here.\n")) else good_site(url))
r <- run("--online")
check("text without one robots directive is not taken for 'no rules' (exit 5, nothing else requested)", r$code == 5 && length(stub$calls) == 1)
check("Crawl-delay '10s' is read as 10", identical(rb("User-agent: *\nCrawl-delay: 10s")$crawl_delay, 10))
check("of two Crawl-delay lines the larger counts", identical(rb("User-agent: *\nCrawl-delay: 30\nCrawl-delay: 5")$crawl_delay, 30))
check("a Crawl-delay that cannot be read is reported, not ignored", !is.na(rb("User-agent: *\nCrawl-delay: soon")$problem))
check("a group addressed to a word inside this agent's name applies", !al("/q/1", "User-agent: research\nDisallow: /q/"))
check("a rule before any User-agent line applies", !al("/p/1", "Disallow: /p/\nUser-agent: otherbot\nDisallow: /z/"))
check("a directive with a missing colon is read", !al("/m/1", "User-agent: *\nDisallow /m/"))
check("a UTF-16 file is refused", !is.na(parse_robots(as.raw(c(0xFF, 0xFE, 0x55, 0x00, 0x73, 0x00)))$problem))
new_dir(); reset_stub(function(url) if (grepl("/detail/195", url)) ok_html("Request Timeout", st = 408) else good_site(url))
r <- run("--online")
check("HTTP 408 on a page ends the requests of the run", grepl("HTTP 408", r$status) && grepl("/detail/195", tail(stub$calls, 1)))
new_dir(); reset_stub(function(url) if (url_path(url) == "/robots.txt") good_site(url) else ok_html("Forbidden", st = 403))
r <- run("--online")
check("robots.txt served, then a refusal with nothing saved: BLOCKED with the reason, exit 4", r$code == 4 && grepl("^BLOCKED", r$status) && grepl("HTTP 403", r$status))
r2 <- run("--online")
check("after a run that ended on a refusal, a new online run waits (exit 4, nothing requested)", r2$code == 4 && grepl("^WAIT", r2$status) && length(stub$calls) == 2)
new_dir(); reset_stub(function(url) if (grepl("/detail/379", url)) ok_html("<html><body>Not found</body></html>", st = 404) else good_site(url))
r <- run("--online"); n1 <- sum(grepl("/detail/379", stub$calls)); r <- run("--online")
check("a 'not found' does not end the run and is not asked for again", n1 == 1 && sum(grepl("/detail/379", stub$calls)) == 1 && length(stub$calls) > 30)
new_dir(); put("detail_195.htm", faithful_detail("61.10")); reset_stub(good_site); r <- run("--online")
check("a page already saved as .htm is not fetched again", !any(grepl("/detail/195", stub$calls)))

cat("\n== findings of the review: what a page may confirm ==\n")
new_dir(); put("listing_all.html", listing_html(listing_rows()))
rows <- dep_rows("61.21")
rows[[length(rows) + 1]] <- list(member = "Republic of Freedonia", date = "5 July 2025", type = "Instrument of Ratification", href = "/media/download/20250706101010.pdf")
put("detail_331.html", detail_html(title_of("61.21"), rows)); r <- run(); chk <- rd("r10_pilot_checks.csv")
x <- res_of(chk, "1 ", "61.21")
check("a table row whose member is not recognised makes the page unusable: nothing on it agrees",
      nrow(x) > 0 && all(x$result == "not tested") && any(grepl("could not be read", x$note)))
flag_row <- function(r) if (r$member == "Myanmar")
  sprintf("<tr><td><img src=\"/f/mm.png\" alt=\"Myanmar\"></td><td>%s</td><td><a href=\"%s\">%s</a></td></tr>", r$date, r$href, r$type) else row_html(r)
rows <- dep_rows("61.21")
rows[[length(rows) + 1]] <- list(member = "Myanmar", date = "5 July 2025", type = "Instrument of Ratification", href = "/media/download/20250706101010.pdf")
put("detail_331.html", detail_html(title_of("61.21"), rows, row_fun = flag_row)); r <- run(); chk <- rd("r10_pilot_checks.csv")
xm <- res_of(chk, "1 ", "61.21", "MMR")
check("a member shown as a flag image is read from the image's alt text", nrow(xm) == 1 && xm$result == "DIFFERS" && grepl("2025-07-05", xm$scraped))
check("member names in their variants are recognised, and an address that mentions a country is not a member cell",
      identical(member_cell(c("Phillipines", "Lao People's Democratic Republic", "Viet Nam", "Vietnam", "Republic of the Union of Myanmar")), c("PHL", "LAO", "VNM", "VNM", "MMR")) &&
        is.na(member_cell("70A Jl. Sisingamangaraja, Jakarta 12110, Indonesia")))
new_dir(); put("listing_all.html", listing_html(listing_rows()))
put(sprintf("detail_%s.html", did_of("61.5")), paste0("<html><head><title>ASEAN Legal Instruments</title></head><body><h1>", title_of("61.5"),
    "</h1><h3>Instruments of Ratification</h3><p>The list could not be loaded.</p><table><tr><td>ASEAN Secretariat</td>",
    "<td>70A Jl. Sisingamangaraja, Jakarta 12110, Indonesia, since 8 August 1967</td></tr></table></body></html>"))
r <- run(); chk <- rd("r10_pilot_checks.csv"); x5 <- res_of(chk, "2 ", "61.5")
check("an address table after the heading is not a deposit table: none of 61.5's 'no record' rows agrees",
      nrow(x5) > 0 && all(x5$result == "not tested"), paste(table(x5$result), collapse = "/"))
new_dir(); put("listing_all.html", listing_html(listing_rows()))
put(sprintf("detail_%s.html", did_of("61.7")), paste0("<html><head><title>ASEAN Legal Instruments</title></head><body><h1>", title_of("61.7"),
    "</h1><table><tr><td colspan=\"3\"><b>Instruments of Ratification</b></td></tr><tr><td>Malaysia</td><td>3 March 2006</td><td>Instrument of Ratification</td></tr></table>",
    "<table><tr><td>Lao PDR</td><td>1 January 2010</td><td>Note</td></tr></table><p>ASEAN Secretariat (made-up test page)</p></body></html>"))
r <- run(); chk <- rd("r10_pilot_checks.csv"); xm <- res_of(chk, "2 ", "61.7", "MYS")
check("a heading that is the first row of the deposit table: that table is read, not a later one",
      nrow(xm) == 1 && xm$result == "DIFFERS" && grepl("2006-03-03", xm$scraped))
new_dir(); put("listing_all.html", listing_html(listing_rows()))
put(sprintf("detail_%s.html", did_of("61.7")), detail_html(title_of("61.3"), dep_rows("61.7")))      # the Second Package's page under the Fourth Package's name
put(sprintf("detail_%s.html", did_of("75")), detail_html(title_of("76"), dep_rows("75")))            # the aircraft agreement's page under the ships agreement's name
r <- run(); chk <- rd("r10_pilot_checks.csv")
x7 <- res_of(chk, "2 ", "61.7"); x75 <- res_of(chk, "2 ", "75")
check("a sibling's page saved under another instrument's name is recognised and not used (AFAS packages; ships and aircraft)",
      nrow(x7) > 0 && all(x7$result == "not tested") && all(grepl("another instrument's title", x7$note)) &&
        nrow(x75) > 0 && all(x75$result == "not tested"))
new_dir()
put(sprintf("detail_%s.html", did_of("70")), detail_html(title_of("70"), dep_rows("70"), title_in = "none"))
r <- run(); chk <- rd("r10_pilot_checks.csv"); x70 <- res_of(chk, "2 ", "70")
check("a page that nothing identifies carries no test: none of its rows is compared, and the status says so",
      any(x70$expected == "no record") && nrow(x70) > 2 && all(x70$result == "not tested") && all(grepl("nothing confirms", x70$note)) &&
        grepl("nothing confirms whose page they are", r$status))
put("listing_all.html", listing_html(listing_rows())); r <- run(); chk <- rd("r10_pilot_checks.csv"); x70 <- res_of(chk, "2 ", "70")
check("... and the listing row that links to the page confirms it instead", nrow(x70) > 0 && all(x70$result == "same"))

cat("\n== findings of the review: listing rows, EIF cells, joint instruments, labels ==\n")
new_dir(); lr <- listing_rows()
lr <- set_row(lr, "61.5", status = "Not Yet In Force", eif = "30/09/02"); lr <- set_row(lr, "61.7", status = "Not Yet In Force", eif = "September 2004")
put("listing_all.html", listing_html(lr)); r <- run(); chk <- rd("r10_pilot_checks.csv")
x <- chk[startsWith(chk$test, "3 ") & chk$instrument_id %in% c("61.5", "61.7") & grepl("EIF", chk$note), ]
check("an EIF cell the date reader cannot read is 'not tested', never 'none shown'",
      nrow(x) == 2 && all(x$result == "not tested") && all(grepl("not read", x$note)))
put("listing_all.html", sub("<th>Date of Entry into Force</th>", "<th>Entry into Force</th>",
                            sub("<th>Entry into Force Provision</th>", "<th>EIF clause</th>", listing_html(listing_rows(), layout = "columns"), fixed = TRUE), fixed = TRUE))
r <- run(); chk <- rd("r10_pilot_checks.csv"); ins <- rd("pilot_instruments.csv", PORTAL_DIR)
check("an EIF date column headed 'Entry into Force' (no word 'date') is told from the clause column by its cells",
      sum(!is.na(ins$d_eif)) > 10 && all(ins$clause_like %in% "TRUE") && !any(chk$result[startsWith(chk$test, "3 ")] == "DIFFERS"))
put("listing_all.html", listing_html(set_row(listing_rows(), "61.5", status = "Not Yet In Force", eif = ""), header = FALSE))
r <- run(); chk <- rd("r10_pilot_checks.csv"); x <- res_of(chk, "3 ", "61.5", note = "EIF")
check("without a header row a lone date cell is the signature: the EIF comparison is 'not tested', not 'none shown'",
      nrow(x) == 1 && x$result == "not tested" && grepl("not identified", x$note))
new_dir()
icon_row <- function(r) sprintf(
  "<tr><td>%s</td><td>%s <a href=\"%s\"><img src=\"/pdf.png\"></a></td><td>%s, %s</td><td>%s</td><td><a href=\"/agreement/detail/%s.html\">%s</a></td><td>%s</td></tr>",
  r$num, r$title, r$pdf, r$place, r$sigdate, r$clause, r$did, r$status, r$eif)
put("listing_all.html", listing_html(listing_rows(), row_fun = icon_row)); r <- run(); ins <- rd("pilot_instruments.csv", PORTAL_DIR)
check("a PDF link that is an icon with no text does not stop the run; the title is read from its cell",
      r$code == 0 && sum(ins$listing_row == "TRUE") == 36 && all(ins$title_vs_file == "confirmed"))
new_dir(); put("listing_all.html", listing_html(listing_rows()))
writeLines("", file.path(RAW, "detail_331.html")); writeLines("<!DOCTYPE html>", file.path(RAW, "detail_308.html")); put("detail_374.html", faithful_detail("61.27"))
r <- run(); chk <- rd("r10_pilot_checks.csv")
check("an empty page and a doctype-only page do not stop the run: their rows are not tested, the others are",
      r$code == 0 && all(res_of(chk, "1 ", c("61.21", "61.19"))$result == "not tested") && all(res_of(chk, "1 ", "61.27")$result == "same"))
new_dir(); lr <- listing_rows()
lr <- set_row(lr, "61.10", num = "20.1"); lr <- set_row(lr, "61.20", num = "20.2")
put("listing_all.html", listing_html(lr[!SC$instrument_id %in% c("61.1", "61.2")])); r <- run()
chk <- rd("r10_pilot_checks.csv"); ins <- rd("pilot_instruments.csv", PORTAL_DIR)
check("rows printing 20.1 and 20.2 that belong to 61.10 and 61.20 are not taken for 61.1 and 61.2",
      all(ins$listing_row[ins$instrument_id %in% c("61.1", "61.2")] == "FALSE") && all(res_of(chk, "4 ", c("61.1", "61.2"))$result == "not tested") &&
        all(ins$listing_row[ins$instrument_id %in% c("61.10", "61.20")] == "TRUE"))
new_dir(); lr <- listing_rows(); lr <- set_row(lr, "61", title = title_of("70"), did = "950")
put("listing_all.html", listing_html(lr)); r <- run(); chk <- rd("r10_pilot_checks.csv"); ins <- rd("pilot_instruments.csv", PORTAL_DIR)
check("a row printing the right number but carrying another instrument's title is not used",
      ins$listing_row[ins$instrument_id == "61"] == "FALSE" && all(res_of(chk, "4 ", "61")$result == "not tested"))
new_dir(); lr <- listing_rows(); lr <- set_row(lr, "61", did = "204", status = "Terminated", eif = "5 April 2021")
put("listing_all.html", listing_html(lr)); put("detail_204.html", faithful_detail("61.11")); r <- run()
chk <- rd("r10_pilot_checks.csv"); ins <- rd("pilot_instruments.csv", PORTAL_DIR)
check("two rows link to one detail page: the row printing the instrument's own number is used, and the page stays with the id's holder",
      ins$portal_id_page[ins$instrument_id == "61.11"] == "20.11" && all(res_of(chk, "1 ", "61.11")$result == "same") &&
        !any(res_of(chk, "3 ", "61.11")$result == "DIFFERS") && ins$listing_row[ins$instrument_id == "61"] == "FALSE")
new_dir()
short_row <- function(r) sprintf("<tr><td>%s</td><td><a href=\"/agreement/detail/%s.html\">%s</a></td></tr>", r$title, r$did, r$status)
writeLines(paste0("<html><body><table>", paste(vapply(listing_rows()[1:6], short_row, character(1)), collapse = ""), "</table></body></html>"),
           file.path(RAW, "listing_home.html"))
put("listing_page1.html", listing_html(listing_rows())); r <- run(); chk <- rd("r10_pilot_checks.csv")
check("a short table on the site root beside the full listing: the fuller copy of each row is used",
      !any(chk$result[startsWith(chk$test, "3 ") | startsWith(chk$test, "4 ")] == "DIFFERS") && sum(chk$result[startsWith(chk$test, "4 ")] == "same") == 36)
new_dir(); put("listing_all.html", listing_html(listing_rows()))
r19 <- dep_rows("61.19"); r18 <- dep_rows("61.18")
ib <- which(vapply(r19, function(x) x$member == "Brunei Darussalam", logical(1)))
r19[[ib]]$href <- "/media/download/20191122111111.pdf"; r18[[1]]$href <- "/media/download/20191122111111.pdf"
put("detail_308.html", detail_html(title_of("61.19"), r19)); put("detail_331.html", faithful_detail("61.21")); put("detail_206.html", detail_html(title_of("61.18"), r18))
r <- run(); chk <- rd("r10_pilot_checks.csv"); xj <- chk[chk$test == "joint instrument", ]
check("the joint check compares the member's own two rows: two addresses are listed with the time between the uploads, not called two documents",
      nrow(xj) == 1 && xj$result == "listed" && grepl("different addresses, uploaded .* apart", xj$note) && grepl("cannot be told", xj$note))
put("detail_331.html", detail_html(title_of("61.21"), dep_rows("61.21"), heading = "Deposits"))
r <- run(); chk <- rd("r10_pilot_checks.csv"); xj <- chk[chk$test == "joint instrument", ]
check("... and a page that cannot carry a test cannot carry the joint check either", nrow(xj) == 1 && xj$result == "not tested")
acc <- bk_all[bk_all$act_type %in% "accession" & !bk_all$absent %in% "1", ][1, ]
new_dir(); put("listing_all.html", listing_html(listing_rows()))
rows <- dep_rows(acc$instrument_id); ia <- which(vapply(rows, function(x) x$member == NAMES[[acc$member]], logical(1)))
rows[[ia]]$type <- "Instrument of Ratification"
put(sprintf("detail_%s.html", did_of(acc$instrument_id)), detail_html(title_of(acc$instrument_id), rows)); r <- run(); chk <- rd("r10_pilot_checks.csv")
xa <- chk[chk$instrument_id %in% acc$instrument_id & chk$member %in% acc$member & chk$result == "DIFFERS" & !startsWith(chk$test, "portal:"), ]
check("an act-type disagreement on an accession row of the backlog is listed once, not twice", nrow(xa) == 1, as.character(nrow(xa)))
check("a label's head says what the document is; a label naming two acts is flagged",
      identical(act_of(c("Notification of completion of ratification procedures", "Instrument of Notification", "Instrument of Ratification", "Instrument of Accession")),
                c("notification", "notification", "ratification", "accession")) &&
        isTRUE(two_acts("Notification of ratification")) && !isTRUE(two_acts("Instrument of Acceptance")))
new_dir(); put("listing_all.html", listing_html(listing_rows()))
rows <- lapply(dep_rows("61.21"), function(x) { x$type <- "Notification of ratification"; x })
put("detail_331.html", detail_html(title_of("61.21"), rows)); r <- run(); chk <- rd("r10_pilot_checks.csv")
xt <- res_of(chk, "1 ", "61.21", note = "two acts")
check("a document label that names two acts: the act type is 'not tested', the dates still agree",
      nrow(xt) > 0 && all(xt$result == "not tested") && all(res_of(chk, "1 ", "61.21", note = "^date")$result == "same"))
check("numeric dates are read day first, and 'of' between day and month is read",
      identical(as.character(find_dates("07/05/2025")), "2025-05-07") && identical(as.character(find_dates("30th of September 2002")), "2002-09-30"))


cat("\n== a lifted hold leaves its period on record ==\n")
win <- function(from = "2026-11-29", until = "2026-12-03", lifted = "2026-12-03T08:30:00Z")
  writeLines(c("refuse_from,refuse_until,lifted_at_utc,reported_on,lifted_on,reported_by,reason",
               sprintf("%s,%s,%s,2026-11-29,2026-12-03,test,made-up period", from, until, lifted)), WINDOWS_FILE)
win_reads <- function(lines) {
  new_dir(); win(); put("detail_331.html", faithful_detail("61.21")); if (!is.null(lines)) prov(lines)
  run()
}
r <- win_reads("detail_331.html,2026-11-30,browser save,test,")
check("a page captured inside the period is refused for good, although no hold is in force",
      r$code == 6 && grepl("^NOT RUN", r$status) && grepl("inside the period from 2026-11-29 to 2026-12-03", r$status))
check("a page captured before the period is read", win_reads("detail_331.html,2026-10-01,browser save,test,")$code == 0)
r <- win_reads("detail_331.html,2026-12-03,browser save,test,")
check("a hand-saved page dated the day the hold was lifted is not read (no time of day is on record for it)",
      r$code == 6 && grepl("the day the hold was lifted", r$status))
check("a hand-saved page dated the day after is read", win_reads("detail_331.html,2026-12-04,browser save,test,")$code == 0)
r <- win_reads(NULL)
check("while a period is on file, a page without a capture date is not read", r$code == 6 && grepl("without a capture date", r$status))
new_dir(); win(); put("detail_331.html", faithful_detail("61.21")); md5 <- unname(tools::md5sum(file.path(RAW, "detail_331.html")))
fetch_row("2026-12-03T08:00:00Z", md5)
check("a page the script fetched before the moment the hold was lifted is refused", run()$code == 6)
fetch_row("2026-12-03T09:00:00Z", md5)
check("... and one it fetched after that moment is read", run()$code == 0)
new_dir(); win(from = "2026-11-01", until = "2026-11-10", lifted = "2026-11-10T00:00:00Z"); reset_stub(good_site); r <- run("--online")
check("with the hold lifted the online mode runs again, and the pages it fetches are read",
      r$code == 0 && length(stub$calls) == 40 && grepl("Test 1: PASS", r$status))
new_dir(); writeLines(c("refuse_from,refuse_until", "29/11/2026,2026-12-03"), WINDOWS_FILE); put("detail_331.html", faithful_detail("61.21"))
r <- run()
check("a period file with an unreadable date stops the run with a message (exit 7)", r$code == 7 && grepl("suspect_windows.csv", r$status))
new_dir(); writeLines(c("reported_on: 2026-11-29", "refuse_pages_from: 2026-11-20", "reported_by: test", "reason: made-up."), HOLD_FILE)
put("detail_331.html", faithful_detail("61.21")); prov("detail_331.html,2026-11-25,browser save,test,")
r <- run()
check("a hold file may refuse pages from before the day it was reported (refuse_pages_from)", r$code == 3 && grepl("pages refused from 2026-11-20", r$status) && grepl("reported 2026-11-29", r$status))

new_dir(); reset_stub(function(url) list(ok = FALSE, error = "CONNECT tunnel failed, response 403"))
r <- run("--online"); r2 <- run("--online")
check("a refusal by the environment's own proxy is BLOCKED (exit 4) and does not start the one-hour wait",
      r$code == 4 && grepl("^BLOCKED", r$status) && grepl("own proxy", r$status) && r2$code == 4 && grepl("^BLOCKED", r2$status) && length(stub$calls) == 2)

cat("\n== the portal's real layout (first seen 2026-12-03) ==\n")
new_dir()
put(listing_file(1), listing_html(listing_rows()))
L <- parse_listing(file.path(RAW, listing_file(1)))
n_dep_all <- sum(vapply(SC$instrument_id, function(id) length(dep_rows(id)), integer(1)))
check("real layout: 36 rows are read, none is left unread, and the pillar heading is a heading, not a row",
      nrow(L$rows) == 36 && length(L$unread) == 0 && all(L$rows$pillar == "ASEAN ECONOMIC COMMUNITY") && all(L$rows$row_parse == "header row"))
check("real layout: a sub-instrument's number is read from the first of the title's two columns, trailing zero kept",
      all(c("20", "20.1", "20.10", "20.27", "56.5") %in% L$rows$portal_id_page) && !any(is.na(L$rows$portal_id_page)))
r21 <- L$rows[L$rows$detail_id_page %in% "331", ]
check("real layout: the status is the link's text and the EIF date is what stands after it in the status cell",
      r21$status_text == "In Force (IF)" && r21$d_eif == "2020-01-19" && r21$eif_read_from == "status cell" && r21$eif_cell_text == "19 January 2020")
check("real layout: the column headed 'Ratification/Acceptance/ Notification' is read as the clause, the signature date from its own cell",
      all(L$rows$clause_like == "TRUE") && identical(L$rows$d_signature, unname(sign_of(SC$instrument_id))))
d21 <- L$deposits[L$deposits$row_key %in% r21$row_key, ]
check("real layout: the deposit list a row carries in a comment is read (member, date, type, file address)",
      nrow(L$deposits) == n_dep_all && nrow(d21) == length(dep_rows("61.21")) && !any(is.na(L$deposits$member)) && !any(is.na(L$deposits$d_rat)) &&
        all(grepl("/media/download/", L$deposits$pdf_url)) && "2019-11-20" %in% d21$d_rat[d21$member == "BRN"])
check("the portal's status wordings are read", identical(status_of(c("In Force (IF)", "Not In Force (NIF)", "Terminated")), c("in_force", "not_yet_in_force", "terminated")))
pg <- pager_of(html_doc(charToRaw(listing_html(LIST_ROWS[1:3], page = 2L, last = 5L))))
check("the pager gives the page shown and the last page", identical(pg$active, 2L) && identical(pg$last, 5L))
two_dates_item <- "<td><!-- <ol><li><a href=\"x\">Malaysia</a>: 01 March 2001 and 05 March 2001 <div>(<a href=\"/media/download/20010306101010.pdf\">Instrument of Ratification</a>)</div></li></ol> --></td>"
ld <- listed_deposits(read_html(paste0("<html><body><table><tr>", two_dates_item, "</tr></table></body></html>")), "k", "f.html")
check("an item of a row's deposit list that holds two dates is not given a date", nrow(ld) == 1 && ld$member == "MYS" && is.na(ld$d_rat))
r <- run(); ins <- rd("pilot_instruments.csv", PORTAL_DIR); inv <- rd("pilot_listing_inventory.csv", PORTAL_DIR)
check("the four instruments without a detail-page id on file are matched by their titles, the others by their ids",
      all(ins$listing_row == "TRUE") && all(grepl("^title", ins$matched_by[ins$instrument_id %in% names(FAKE_ID)])) &&
        all(ins$matched_by[!ins$instrument_id %in% names(FAKE_ID)] == "detail-page id"))
check("the listing as read is written out row by row, each with the instrument its id and its title point to",
      nrow(inv) == 36 && all(inv$in_pilot == "TRUE") && all(inv$instrument_by_title %in% SC$instrument_id) &&
        all(inv$instrument_by_detail_id == inv$instrument_by_title, na.rm = TRUE) && "portal 20.10" %in% inv$portal_label_today)

new_dir(); lr <- listing_rows()
lr <- set_row(lr, "61", status = "Terminated", eif = "", linked = FALSE)
put("listing_all.html", listing_html(lr)); r <- run(); chk <- rd("r10_pilot_checks.csv"); ins <- rd("pilot_instruments.csv", PORTAL_DIR)
x61 <- res_of(chk, "3 ", "61")
check("a row without a link to a detail page (a terminated instrument) is read, and matched by its title",
      ins$listing_row[ins$instrument_id == "61"] == "TRUE" && ins$status_norm[ins$instrument_id == "61"] == "terminated" &&
        is.na(ins$detail_id_page[ins$instrument_id == "61"]) && any(grepl("terminated", x61$scraped)) &&
        any(x61$result == "listed" & x61$scraped == "terminated; no date shown"))

new_dir(); lr <- listing_rows()
shift <- function(n) { p <- strsplit(n, ".", fixed = TRUE)[[1]]; p[1] <- as.character(as.integer(p[1]) + 1L); paste(p, collapse = ".") }
lr <- lapply(lr, function(r) { r$num <- shift(r$num); r })
put("listing_all.html", listing_html(lr))
for (id in unique(bk_all$instrument_id)) put(sprintf("detail_%s.html", did_of(id)), faithful_detail(id))
r <- run(); chk <- rd("r10_pilot_checks.csv"); ins <- rd("pilot_instruments.csv", PORTAL_DIR)
xn <- chk[chk$test == "crosswalk" & grepl("^portal number on file vs", chk$note), ]
check("every portal number moved by one: all 36 rows are still matched, and tests 1 and 4 still pass",
      all(ins$listing_row == "TRUE") && grepl("Test 1: PASS", r$status) && grepl("Test 4: PASS", r$status), r$status)
check("... each moved number is reported once as a crosswalk difference, and the status line counts them",
      nrow(xn) == 36 && all(xn$result == "DIFFERS") && grepl("0 of them print the portal number on file, 36 another number", r$status, fixed = TRUE))
x71 <- chk[chk$test == "crosswalk" & chk$instrument_id %in% "71" & grepl("is printed today on the row of", chk$note), ]
check("... a number on file that is printed on another instrument's row is listed with that instrument's name, and that row is not taken",
      nrow(x71) == 1 && x71$result == "listed" && grepl("the row of corpus 70 \\(", x71$note) &&
        ins$detail_id_page[ins$instrument_id == "71"] == "225" && ins$portal_id_page[ins$instrument_id == "71"] == "73")

new_dir(); lr <- listing_rows()
lr <- set_row(lr, "61.6", title = "Fourth Protocol", did = "960")
put("listing_all.html", listing_html(lr)); r <- run(); chk <- rd("r10_pilot_checks.csv"); ins <- rd("pilot_instruments.csv", PORTAL_DIR)
x66 <- chk[chk$test == "crosswalk" & chk$instrument_id %in% "61.6", ]
check("a row that prints the number on file but whose title cannot be confirmed is not used: the number alone matches nothing",
      ins$listing_row[ins$instrument_id == "61.6"] == "FALSE" && nrow(x66) == 1 && x66$result == "not tested" && grepl("not a key", x66$note) &&
        all(res_of(chk, "4 ", "61.6")$result == "not tested"))

new_dir(); lr <- listing_rows(); i21 <- match("61.21", SC$instrument_id)
lr[[i21]]$deps[[1]]$date <- "01 January 2001"
put("listing_all.html", listing_html(lr)); put("detail_331.html", faithful_detail("61.21")); r <- run(); chk <- rd("r10_pilot_checks.csv")
xl <- chk[startsWith(chk$test, "portal: listing row's deposit list") & chk$instrument_id %in% "61.21", ]
check("a deposit that the row's list dates differently from the detail table is listed both ways, and fails no acceptance test",
      nrow(xl) == 2 && all(xl$result == "DIFFERS") && all(res_of(chk, "1 ", "61.21")$result == "same") && grepl("Test 1: INCOMPLETE", r$status) &&
        grepl("renderings of a record", r$status))
put("listing_all.html", listing_html(listing_rows())); r <- run(); chk <- rd("r10_pilot_checks.csv")
xl <- chk[startsWith(chk$test, "portal: listing row's deposit list") & chk$instrument_id %in% "61.21", ]
check("... and where the two agree, one line says so", nrow(xl) == 1 && xl$result == "same")
info <- row_of("61.21"); info$eif <- "01 February 2020"
put("detail_331.html", detail_html(title_of("61.21"), dep_rows("61.21"), info = info)); r <- run(); chk <- rd("r10_pilot_checks.csv")
xi <- chk[startsWith(chk$test, "portal: listing row vs detail page") & chk$instrument_id %in% "61.21", ]
check("an EIF date that the detail page's block gives differently from the listing row is listed",
      nrow(xi) == 5 && sum(xi$result == "DIFFERS") == 1 && grepl("EIF date", xi$note[xi$result == "DIFFERS"]) &&
        !any(res_of(chk, "3 ", "61.21")$result == "DIFFERS"))

new_dir(); put("listing_all.html", listing_html(listing_rows()))
put(sprintf("detail_%s.html", did_of("61.5")), detail_html(title_of("61.5"), list(), info = row_of("61.5")))
r <- run(); chk <- rd("r10_pilot_checks.csv"); x5 <- res_of(chk, "2 ", "61.5"); ins <- rd("pilot_instruments.csv", PORTAL_DIR)
check("an empty table with its header row, on a page that carries the instrument's own title: 'no record' rows agree, and the note says the table is empty",
      nrow(x5) > 0 && all(x5$result == "same") && all(grepl("no record at all", x5$note)) && ins$detail_table_empty[ins$instrument_id == "61.5"] == "TRUE")
new_dir()
put(sprintf("detail_%s.html", did_of("61.5")), detail_html(title_of("61.5"), list(), title_in = "none"))
r <- run(); chk <- rd("r10_pilot_checks.csv"); x5 <- res_of(chk, "2 ", "61.5")
check("... the same empty table on a page nothing identifies confirms no absence", nrow(x5) > 0 && all(x5$result == "not tested"))
new_dir(); put("listing_all.html", listing_html(listing_rows()))
r70 <- dep_rows("70")
put(sprintf("detail_%s.html", did_of("70")), detail_html(title_of("70"), list(), info = row_of("70")))
r <- run(); chk <- rd("r10_pilot_checks.csv"); x70 <- res_of(chk, "2 ", "70")
check("... and against an empty table a dated record of the backlog is a difference, not an agreement",
      length(r70) > 0 && any(x70$result == "DIFFERS" & x70$scraped == "no record") && !any(x70$result == "same" & x70$expected != "no record"))
check("a supplementary or amending instrument signed the same day is not taken for its parent; a numbered protocol not for its sibling",
      identify_title(paste("Supplementary Agreement to the", title_of("70")), "70", REF, sign_of("70"))$verdict != "confirmed" &&
        is.na(title_owner(paste("Protocol to Amend the", title_of("70")), REF, d = sign_of("70"))) &&
        is.na(title_owner(paste("Second", title_of("63.1")), REF, d = sign_of("63.1"))) &&
        identical(title_owner(title_of("53.5"), REF, d = sign_of("53.5")), "53.5") &&
        is.na(title_owner(sub("Protocol 9", "Protocol 8", title_of("53.5")), REF, d = sign_of("53.5"))))
check("without a signature date a title is confirmed only if it has no word beyond the title on file",
      is.na(title_owner("Protocol to Implement the Fourth Package of Commitments on Financial Services Under the ASEAN Framework Agreement on Services", REF)) &&
        identify_title("Protocol to Implement the Fourth Package of Commitments on Financial Services Under the ASEAN Framework Agreement on Services", "61.13", REF)$verdict == "unclear" &&
        identical(title_owner(title_of("61.7"), REF), "61.7"))
check("headings that name two different instruments confirm neither",
      identify_title(c(title_of("61.3"), title_of("61.7")), "61.7", REF)$verdict == "unclear" &&
        identify_title(title_of("61.7"), "61.7", REF)$verdict == "confirmed")
new_dir(); put("listing_all.html", listing_html(listing_rows()))
put(sprintf("detail_%s.html", did_of("61.7")), sub("<title>Document Detail</title>", paste0("<title>", title_of("61.3"), "</title>"), faithful_detail("61.7"), fixed = TRUE))
r <- run(); chk <- rd("r10_pilot_checks.csv"); x7 <- res_of(chk, "2 ", "61.7")
check("a page whose visible title and commented-out title name different instruments: its 'no record' rows are not tested",
      nrow(x7) > 0 && all(x7$result[x7$expected == "no record"] == "not tested"))

new_dir()
bad_row <- "<tr><td>99.</td><td>A row with too few cells</td></tr>"
put("listing_all.html", sub("</tbody>", paste0(bad_row, "</tbody>"), listing_html(listing_rows()), fixed = TRUE)); r <- run(); chk <- rd("r10_pilot_checks.csv")
check("a row of the listing table that does not fit the header is reported, not passed over",
      any(chk$test == "page could not be read" & grepl("too few cells", chk$scraped)) &&
        grepl("36 listing row(s) read (1 row(s) of a listing table could not be read)", r$status, fixed = TRUE))

cat("\n== what the first run on the real pages showed (2026-12-03) ==\n")
# 1. on the portal most cells of the clause column say only "Not Required": the column is still the clause's
new_dir(); lr <- listing_rows()
for (id in setdiff(SC$instrument_id, c("61.21", "63.1", "70"))) lr <- set_row(lr, id, clause = "Not Required")
lr <- set_row(lr, "63.1", clause = "This Protocol shall enter into force upon the deposit of instruments of ratification or acceptance by all signatory governments, which shall be done not later than 1/01/1996.")
put("listing_all.html", listing_html(lr)); r <- run(); chk <- rd("r10_pilot_checks.csv"); ins <- rd("pilot_instruments.csv", PORTAL_DIR)
check("a clause column whose cells mostly say 'Not Required' is still read as the clause column, and the EIF date from the status cell",
      all(ins$eif_read_from == "status cell") && ins$eif_clause_text[ins$instrument_id == "61"] == "Not Required" &&
        grepl("not later than", ins$eif_clause_text[ins$instrument_id == "63.1"]) && is.na(ins$d_eif[ins$instrument_id == "63.1"]) &&
        ins$d_eif[ins$instrument_id == "61.21"] == "2020-01-19")
x4 <- chk[startsWith(chk$test, "4 "), ]
check("... 'Not Required' is listed as the portal's entry, neither a captured clause nor a missing one",
      sum(x4$result == "listed") == 33 && sum(x4$result == "same") == 3 && !any(x4$result == "DIFFERS") && grepl("Test 4: PASS", r$status))
# 2. titles: a short title must not claim a longer one; a date tells siblings apart; an acronym is spelled out
T12 <- "Protocol to Implement the Twelfth Package of Commitments on Air Transport Services under the ASEAN Framework Agreement on Services"
F4 <- "Protocol to Implement the Fourth Package of Commitments on Financial Services Under the ASEAN Framework Agreement on Services"
check("a protocol not on file is not taken for the framework agreement whose name its title contains, with or without a date",
      is.na(title_owner(T12, REF, d = "2022-10-17")) && is.na(title_owner(T12, REF)))
check("the framework agreement's own title names it", identical(title_owner("ASEAN Framework Agreement on Services", REF, d = sign_of("61.1")), "61.1"))
check("a title on file that is a short form of the portal's is matched through the signature date, and not given to its sibling",
      identical(title_owner(F4, REF, d = sign_of("61.13")), "61.13") && identical(title_owner(F4, REF, d = sign_of("61.7")), "61.7") &&
        identify_title(F4, "61.13", REF, sign_of("61.13"))$verdict == "confirmed" && identify_title(F4, "61.7", REF, sign_of("61.13"))$verdict == "contradicted")
check("an acronym in a title on file (AFAS) is read as the name it stands for",
      identical(title_owner("Protocol to Amend the ASEAN Framework Agreement on Services", REF, d = sign_of("61.6")), "61.6"))
v <- identify_title(title_of("61.21"), "61.21", REF, "2001-01-01")
check("the instrument's own title beside another signature date confirms nothing, and the note gives both dates",
      v$verdict == "unclear" && grepl("2001-01-01", v$note) && grepl(sign_of("61.21"), v$note, fixed = TRUE))
check("a title on file that differs from the portal's only by a space is the same title (43.13, 67), given the same signing date",
      identical(title_owner("ASEAN Framework (Amendment) Agreement for the Integration of Priority Sectors", REF, d = sign_of("43.13")), "43.13") &&
        identical(title_owner("Agreement of the Preferential Shortlisting of ASEAN Contractors", REF, d = sign_of("67")), "67") &&
        is.na(title_owner("ASEAN Framework (Amendment) Agreement for the Integration of Priority Sectors", REF, d = "1999-01-01")))
new_dir(); lr <- listing_rows(); lr <- set_row(lr, "61.21", sigdate = "01 January 2001")
put("listing_all.html", listing_html(lr)); put("detail_331.html", faithful_detail("61.21")); r <- run(); chk <- rd("r10_pilot_checks.csv"); ins <- rd("pilot_instruments.csv", PORTAL_DIR)
xs <- chk[chk$test == "crosswalk" & chk$instrument_id %in% "61.21" & grepl("^signing date on file", chk$note), ]
check("a row matched by its id whose signature date is not the one on file: the row is kept, the date is reported, its title counts as unconfirmed",
      ins$listing_row[ins$instrument_id == "61.21"] == "TRUE" && nrow(xs) == 1 && xs$result == "DIFFERS" && xs$scraped == "2001-01-01" &&
        ins$title_vs_file[ins$instrument_id == "61.21"] == "unclear")
xs <- chk[chk$test == "crosswalk" & grepl("^signing date on file", chk$note), ]
check("... and the 35 other rows carry the signing date on file", sum(xs$result == "same") == 35)
# 3. a deposit with no file: the type stands as plain text
item <- "<td><!-- <ol><li><a href=\"x\">Malaysia</a>: 22 March 2002 <div>(Notification Letter)</div></li><li><a href=\"x\">Myanmar</a>: 15 December 1997 <div>()</div></li></ol> --></td>"
ld <- listed_deposits(read_html(paste0("<html><body><table><tr>", item, "</tr></table></body></html>")), "k", "f.html")
check("a deposit-list item without a file: its type is read from the brackets, and empty brackets are no type",
      nrow(ld) == 2 && identical(ld$act_type, c("notification", NA)) && identical(ld$d_rat, c("2002-03-22", "1997-12-15")) && all(is.na(ld$pdf_url)))
new_dir(); put("listing_all.html", listing_html(listing_rows()))
rows <- dep_rows("61.21"); rows[[1]]$link <- NULL
norow <- function(r) if (identical(r$member, rows[[1]]$member)) sprintf("<tr><td>%s</td><td>%s</td><td> </td></tr>", r$member, r$date) else row_html(r)
put("detail_331.html", detail_html(title_of("61.21"), rows, row_fun = norow, info = row_of("61.21"))); r <- run(); chk <- rd("r10_pilot_checks.csv")
xe <- res_of(chk, "1 ", "61.21", note = "Document Type cell")
check("an empty Document Type cell is said to be the portal's: the line is shown for information, and the test is not called incomplete for it",
      nrow(xe) == 1 && xe$result == "listed" && xe$scraped == "empty" && !any(res_of(chk, "1 ", "61.21")$result == "not tested") &&
        grepl("1 more line(s) shown for information", r$status, fixed = TRUE))
# 4. the backlog's holds
new_dir(); put("listing_all.html", listing_html(listing_rows()))
for (id in unique(bk_all$instrument_id)) put(sprintf("detail_%s.html", did_of(id)), faithful_detail(id))
r <- run(); chk <- rd("r10_pilot_checks.csv"); xh <- chk[startsWith(chk$test, "backlog hold"), ]
n_hold <- sum(bk_all$hold %in% "1")
check("each hold of the backlog gets one line setting the portal beside HP's read and the legacy file",
      n_hold > 0 && nrow(xh) == n_hold && all(xh$result == "listed") && all(grepl("agrees with HP's read", xh$note)) && all(grepl("legacy file: ", xh$expected)))
h1 <- bk_all[bk_all$hold %in% "1" & !bk_all$absent %in% "1", ][1, ]
legacy <- sub("^.*legacy file has ([0-9-]{10}).*$", "\\1", h1$note)
rows <- dep_rows(h1$instrument_id); ih <- which(vapply(rows, function(x) x$member == NAMES[[h1$member]], logical(1)))
rows[[ih]]$date <- fmt_date(legacy)
put(sprintf("detail_%s.html", did_of(h1$instrument_id)), detail_html(title_of(h1$instrument_id), rows, info = row_of(h1$instrument_id)))
r <- run(); chk <- rd("r10_pilot_checks.csv"); xh <- chk[startsWith(chk$test, "backlog hold") & chk$instrument_id %in% h1$instrument_id & chk$member %in% h1$member, ]
check("... and where the portal shows the legacy date, the line says so and test 2 lists the difference from HP's read",
      nrow(xh) == 1 && grepl("agrees with the legacy file", xh$note) && xh$scraped == legacy &&
        any(res_of(chk, "2 ", h1$instrument_id, h1$member)$result == "DIFFERS"))

# 5. one instrument, one row: a supplementary agreement signed the same day carries its parent's title inside its own
new_dir(); lr <- listing_rows(); i70 <- match("70", SC$instrument_id)
extra <- lr[[i70]]; extra$num <- paste0(lr[[i70]]$num, ".1"); extra$did <- "970"; extra$deps <- list()
extra$title <- paste(title_of("70"), "and Related Matters")
put("listing_all.html", listing_html(c(lr, list(extra)))); r <- run(); inv <- rd("pilot_listing_inventory.csv", PORTAL_DIR); ins <- rd("pilot_instruments.csv", PORTAL_DIR)
x970 <- inv[inv$detail_id %in% "970", ]
check("of two rows that carry an instrument's title and signing date, the closer title keeps the instrument and the other is marked",
      nrow(inv) == 37 && sum(inv$instrument_by_title %in% "70") == 1 && is.na(x970$instrument_by_title) && x970$title_contains_title_of == "70" &&
        ins$detail_id_page[ins$instrument_id == "70"] == "207")

cat("\n== findings of the independent check of the real run (2026-12-03) ==\n")
# 1. the pages are UTF-8 and declare no character set
new_dir(); APO <- intToUtf8(0x2019); DASH <- intToUtf8(0x2013)
lr <- listing_rows()
lr <- set_row(lr, "61.20", clause = paste0("This Protocol shall enter into force after the ASEAN Finance Ministers", APO, " Meeting has received the instruments of ratification or acceptance of all signatory governments."))
writeLines(enc2utf8(listing_html(lr)), file.path(RAW, "listing_all.html"), useBytes = TRUE)
info <- lr[[match("61.20", SC$instrument_id)]]
writeLines(enc2utf8(detail_html(title_of("61.20"), dep_rows("61.20"), info = info)), file.path(RAW, sprintf("detail_%s.html", did_of("61.20"))), useBytes = TRUE)
r <- run(); ins <- rd("pilot_instruments.csv", PORTAL_DIR); chk <- rd("r10_pilot_checks.csv")
cl <- ins$eif_clause_text[ins$instrument_id == "61.20"]
check("a page served without a character set is read as UTF-8: an apostrophe stays one character, in the row and in the commented-out block",
      grepl(paste0("Ministers", APO, " Meeting"), cl, fixed = TRUE) && nchar(cl) == nchar(info$clause) &&
        all(chk$result[startsWith(chk$test, "portal: listing row vs detail page") & chk$instrument_id %in% "61.20"] == "same"))
d <- html_doc(charToRaw(enc2utf8(paste0("<html><body><p>Secretary", DASH, "General</p></body></html>"))))
check("... also from bytes held in memory, and bytes that are not UTF-8 do not stop the reader",
      identical(txt(html_element(d, "p")), paste0("Secretary", DASH, "General")) &&
        !is.null(html_doc(c(charToRaw("<html><body><p>caf"), as.raw(0xE9), charToRaw(" and more text</p></body></html>")))))
# 2. the date beside a "Terminated" status is not the EIF date; the commented-out Detail cell gives a second id
new_dir(); lr <- listing_rows()
lr <- set_row(lr, "61", status = "Terminated", eif = "20 June 2022", linked = FALSE)
put("listing_all.html", listing_html(lr)); r <- run(); ins <- rd("pilot_instruments.csv", PORTAL_DIR); inv <- rd("pilot_listing_inventory.csv", PORTAL_DIR); chk <- rd("r10_pilot_checks.csv")
i61 <- ins[ins$instrument_id == "61", ]; x61 <- res_of(chk, "3 ", "61")
check("the date beside a 'Terminated' status is kept apart and is not taken for the EIF date",
      is.na(i61$d_eif) && i61$status_date == "2022-06-20" && grepl("kept apart", i61$eif_read_from) &&
        any(x61$result == "listed" & grepl("terminated; the date beside the status is 2022-06-20", x61$scraped)) && !any(x61$result == "DIFFERS"))
check("a row without a visible link still gives its detail-page id from the commented-out Detail cell, in a column of its own",
      is.na(i61$detail_id_page) && i61$detail_id_commented == did_of("61") && all(inv$detail_id_commented == vapply(SC$instrument_id, did_of, character(1))) &&
        sum(is.na(inv$detail_id)) == 1)
check("the status wording of the commented-out block ('Not In Force (IF)') is read as not in force", status_of("Not In Force (IF)") == "not_yet_in_force")
# 3. a row matched by its id whose title is not confirmed carries no test
new_dir(); lr <- listing_rows(); lr <- set_row(lr, "63.1", title = "Protocol Amending the Agreement on ASEAN Energy Cooperation")
put("listing_all.html", listing_html(lr)); r <- run(); chk <- rd("r10_pilot_checks.csv"); ins <- rd("pilot_instruments.csv", PORTAL_DIR)
x3 <- res_of(chk, "3 ", "63.1"); x4 <- res_of(chk, "4 ", "63.1"); xx <- chk[chk$test == "crosswalk" & chk$instrument_id %in% "63.1", ]
check("a row found by the detail-page id on file whose title is not this instrument's: tests 3 and 4 say 'not tested', and a crosswalk line says why",
      ins$listing_row[ins$instrument_id == "63.1"] == "TRUE" && ins$title_vs_file[ins$instrument_id == "63.1"] != "confirmed" &&
        nrow(x3) == 1 && x3$result == "not tested" && nrow(x4) == 1 && x4$result == "not tested" &&
        any(xx$result == "not tested" & grepl("could not be confirmed", xx$note)), paste(xx$result, collapse = "/"))
# 4. where the legacy file's date stands under the member on another page, the hold line says so
new_dir(); put("listing_all.html", listing_html(listing_rows()))
for (id in unique(bk_all$instrument_id)) put(sprintf("detail_%s.html", did_of(id)), faithful_detail(id))
hs <- bk_all[bk_all$hold %in% "1" & bk_all$absent %in% "1", ][1, ]; leg <- sub("^.*legacy file has ([0-9-]{10}).*$", "\\1", hs$note)
other <- setdiff(unique(bk_all$instrument_id[bk_all$member == hs$member & !bk_all$absent %in% "1"]), hs$instrument_id)[1]
rows <- dep_rows(other); io <- which(vapply(rows, function(x) x$member == NAMES[[hs$member]], logical(1)))
rows[[io]]$date <- fmt_date(leg)
put(sprintf("detail_%s.html", did_of(other)), detail_html(title_of(other), rows, info = row_of(other)))
r <- run(); chk <- rd("r10_pilot_checks.csv"); xh <- chk[startsWith(chk$test, "backlog hold") & chk$instrument_id %in% hs$instrument_id & chk$member %in% hs$member, ]
check("a hold whose legacy date is the same member's record on another instrument's page says which page",
      nrow(xh) == 1 && grepl(sprintf("the legacy file's date %s is this member's record on the portal page of %s", leg, other), xh$note, fixed = TRUE), xh$note)
# 5. the status line counts comparisons, names the records, and says what is only shown
new_dir(); put("listing_all.html", listing_html(listing_rows()))
for (id in unique(bk_all$instrument_id)) put(sprintf("detail_%s.html", did_of(id)), faithful_detail(id))
r <- run(); chk <- rd("r10_pilot_checks.csv")
check("the status line gives comparisons and records for each test, and the lines shown only for information",
      grepl(sprintf("Test 1: PASS (%d comparison(s) on 80 record(s) agree, 0 differ, 0 not tested)", sum(startsWith(chk$test, "1 ") & chk$result == "same")), r$status, fixed = TRUE) &&
        grepl("on 81 record(s) agree", r$status, fixed = TRUE) && grepl("on 36 instrument(s) agree", r$status, fixed = TRUE) &&
        grepl(sprintf("%d more line(s) shown for information", sum(startsWith(chk$test, "3 ") & chk$result == "listed")), r$status, fixed = TRUE))
x66 <- res_of(chk, "3 ", "61.6")
check("an instrument that is not in the dyad file is said to be so, not to have a blank cell",
      nrow(x66) == 2 && all(x66$expected == "not in the dyad file") && all(x66$result == "listed"))

cat("\n== online: the listing pages ==\n")
new_dir(); reset_stub(function(url) if (url_path(url) == L1) ok_html(SHELL_HTML) else good_site(url))
r <- run("--online"); n1 <- length(stub$calls); r2 <- run("--online")
check("the first listing page is not a listing: STOPPED and exit 6 (the site answered; this is not a block), the answer set aside",
      r$code == 6 && grepl("^STOPPED", r$status) && grepl("answered", r$status) && !grepl("BLOCKED", r$status) && n1 == 2 &&
        file.exists(file.path(REJECTED, listing_file(1))))
check("... and such a stop starts the one-hour wait too: the next run asks nothing", r2$code == 4 && grepl("^WAIT", r2$status) && length(stub$calls) == 2)
new_dir(); reset_stub(function(url) if (url_path(url) == url_path(listing_url(2))) ok_html(sub("<h4>List of Instruments</h4>", "<h4>List of Instruments </h4>", listing_page(1), fixed = TRUE)) else good_site(url))
r <- run("--online"); fl <- rd("_fetch_log.csv", RAW)
check("a second listing page whose pager marks page 1 is not saved as page 2, and the requests end",
      !file.exists(file.path(RAW, listing_file(2))) && any(grepl("pager marks page 1", fl$outcome)) && length(stub$calls) == 3 &&
        grepl("Requests ended early: a listing page was not usable", r$status))
new_dir(); reset_stub(function(url) if (url_path(url) == L1) ok_html(listing_html(LIST_ROWS, page = 1L, last = 99L)) else good_site(url))
r <- run("--online")
check("a pager that shows more pages than a run will fetch ends the requests after the first page",
      sum(grepl("ajax_list_data", stub$calls)) == 1 && length(stub$calls) == 2 && grepl("more than this run will fetch", r$status))
new_dir(); reset_stub(function(url) if (url_path(url) == NOTES_PATH) ok_html("<html><body>Not found</body></html>", st = 404) else good_site(url))
r <- run("--online")
check("the explanatory notes missing from the site does not disturb the run", r$code == 0 && grepl("Test 1: PASS", r$status) && !grepl("Requests ended early", r$status))
new_dir(); reset_stub(good_site)
write.csv(data.frame(file = "listing_old.html", captured_on = "2026-11-30", source = "browser save", saved_by = "test", note = ""), PROV_FILE, row.names = FALSE)
writeLines(c("refuse_from,refuse_until,lifted_at_utc,reported_on,lifted_on,reported_by,reason", "2026-11-29,2026-12-03,2026-12-03T00:00:00Z,2026-11-29,2026-12-03,test,made-up period"), WINDOWS_FILE)
lr <- listing_rows(); lr <- set_row(lr, "61.6", did = "777")
put("listing_old.html", listing_html(lr)); r <- run("--online")
check("a listing page saved while the portal was reported compromised is not used to find a detail page",
      !any(grepl("/detail/777", stub$calls)) && any(grepl("/detail/904", stub$calls)))

cat("\n== conduct rules: what a run may ask, how often, and what it sends ==\n")
check("the shipped limits: 2 s between requests, 80 requests a run, 3 redirect hops, one hour's wait, 120 s as the longest crawl delay accepted",
      SHIPPED$MIN_GAP == 2 && SHIPPED$MAX_REQUESTS == 80 && SHIPPED$MAX_HOPS == 3 && SHIPPED$COOL_OFF == 3600 && SHIPPED$MAX_CRAWL_DELAY == 120)
check("the repository's hold file and period file are looked for where the script lies, by an absolute path",
      grepl("^/", SHIPPED$REPO_HOLD) && identical(SHIPPED$REPO_HOLD, file.path(getwd(), "data", "portal", "HOLD.txt")) &&
        identical(SHIPPED$REPO_WINDOWS, file.path(getwd(), "data", "portal", "suspect_windows.csv")))
root <- new_dir(); REPO_HOLD <- file.path(root, "repo", "data", "portal", "HOLD.txt"); dir.create(dirname(REPO_HOLD), recursive = TRUE)
writeLines(c("reported_on: 2026-11-29", "refuse_pages_from: 2026-11-29"), REPO_HOLD)
old_wd <- setwd(tempdir()); held <- network_hold(); setwd(old_wd)
check("a hold in the repository binds the network from whatever directory the script is started", isTRUE(held))
# what the transport sends
captured <- NULL
x <- { new_dir(); net$opening <- TRUE; real_http_get(paste0(BASE, "/robots.txt"), getter = function(...) { captured <<- list(...); stop("stop here") }) }
opts <- do.call(c, lapply(captured[-1], function(a) a$options))
hdrs <- do.call(c, lapply(captured[-1], function(a) a$headers)); other <- unlist(lapply(captured[-1], function(a) c(a$fields, a$cookies, a$auth_token)))
check("a request carries the script's fixed User-Agent and nothing personal, follows no redirect by itself, has a time-out, and sets no TLS or proxy option",
      identical(captured[[1]], paste0(BASE, "/robots.txt")) && identical(opts$useragent, UA) &&
        grepl("^asean-ratification-research-pilot/[0-9.]+ \\(academic research; at most one request every 2 s\\)$", UA) && !grepl("@", UA) &&
        identical(opts$followlocation, 0L) && !is.null(opts$timeout_ms) &&
        !any(grepl("ssl|proxy|cainfo|capath", names(opts), ignore.case = TRUE)), paste(names(opts), collapse = ","))
check("... and no header of its own, no cookie, no form field: the User-Agent is all it adds",
      length(hdrs) == 0 && length(other) == 0 && setequal(names(opts), c("useragent", "timeout_ms", "followlocation")),
      paste(c(names(hdrs), names(opts)), collapse = ","))
# the request cap
new_dir(); reset_stub(good_site); MAX_REQUESTS <- 5
r <- run("--online"); MAX_REQUESTS <- SHIPPED$MAX_REQUESTS
check("the cap on the requests of one run holds: the run stops asking at the cap and says so",
      length(stub$calls) == 5 && grepl("the request cap of this run was reached", r$status))
# the redirect limit
spell <- c("/agreement/detail/195.html", "/agreement/detail/195/", "/agreement/detail/195", "/agreement/detail/195.htm", "/agreement/detail/195.html?v=1")
new_dir(); reset_stub(function(url) { k <- match(url_path(url), spell); if (!is.na(k) && k < length(spell)) ok_html("", st = 302, loc = spell[k + 1]) else good_site(url) })
r <- run("--online")
check("a chain of redirects is followed for three hops and no further", sum(grepl("/detail/195", stub$calls)) == 4 && !file.exists(file.path(RAW, "detail_195.html")))
new_dir(); reset_stub(function(url) if (grepl("/detail/195", url)) ok_html("", st = 302, loc = paste0(url_path(url), "#x")) else good_site(url))
r <- run("--online")
check("a redirect that only adds a fragment is the same address: it is asked for once", sum(grepl("/detail/195", stub$calls)) == 1)
check("a redirect target that cannot be read as an address is no address, not an error",
      is.na(tryCatch(resolve_url(rawToChar(as.raw(c(0x2f, 0xe9, 0xff))), paste0(BASE, "/a")), error = function(e) "ERROR")) ||
        is.character(tryCatch(resolve_url(rawToChar(as.raw(c(0x2f, 0xe9, 0xff))), paste0(BASE, "/a")), error = function(e) NULL)))
# robots.txt
new_dir(); reset_stub(function(url) if (url_path(url) == "/robots.txt") ok_html("<html><body>Page not found on this site.</body></html>", st = 404) else good_site(url))
r <- run("--online"); fl <- rd("_fetch_log.csv", RAW)
check("no robots.txt on the site (HTTP 404): no rule applies, the run goes on, and the site's answer is kept",
      r$code == 0 && length(stub$calls) == 40 && grepl("no robots.txt on the site", fl$outcome[1]) && file.exists(file.path(REJECTED, "robots_not_found.html")))
check("every line of the fetch log says what the request carried", all(fl$user_agent == UA))
new_dir(); reset_stub(function(url) if (url_path(url) == "/robots.txt")
  list(ok = TRUE, status = 200, content_type = "text/plain", location = NA_character_, body = charToRaw("User-agent: *\nDisallow: /agreement/detail/195.html\n")) else good_site(url))
r <- run("--online"); fl <- rd("_fetch_log.csv", RAW)
check("an address that robots.txt disallows is left out of the run and logged as not requested; the others are asked",
      !any(grepl("/detail/195", stub$calls)) && length(stub$calls) == 39 && sum(grepl("robots.txt disallows this address", fl$outcome)) == 1 &&
        is.na(fl$user_agent[grepl("robots.txt disallows", fl$outcome)]))
new_dir(); reset_stub(function(url) if (url_path(url) == "/robots.txt") ok_html("", st = 302, loc = "/robots-file.txt") else
  if (url_path(url) == "/robots-file.txt") list(ok = TRUE, status = 200, content_type = "text/plain", location = NA_character_, body = charToRaw("User-agent: *\nDisallow: /agreement/detail/\n")) else good_site(url))
r <- run("--online")
check("robots.txt moved inside the host is followed, and its rules are obeyed (here: no detail page, so the run stops)",
      identical(stub$calls, paste0(BASE, c("/robots.txt", "/robots-file.txt"))) && r$code == 5)
new_dir(); reset_stub(function(url) if (url_path(url) == "/robots.txt")
  list(ok = TRUE, status = 200, content_type = "text/plain", location = NA_character_, body = charToRaw("User-agent: *\nCrawl-delay: 500\n")) else good_site(url))
r <- run("--online")
check("a crawl delay longer than the script will wait stops the run after robots.txt (exit 5)", r$code == 5 && length(stub$calls) == 1 && grepl("500", r$status))
new_dir(); MAX_REQUESTS <- 4
reset_stub(function(url) if (url_path(url) == "/robots.txt")
  list(ok = TRUE, status = 200, content_type = "text/plain", location = NA_character_, body = charToRaw("User-agent: *\nCrawl-delay: 0.4\n")) else good_site(url))
r <- run("--online"); MAX_REQUESTS <- SHIPPED$MAX_REQUESTS
check("a crawl delay in robots.txt becomes the gap between the requests that follow", length(stub$times) == 4 && all(diff(stub$times) >= 0.39),
      paste(round(diff(stub$times), 2), collapse = " "))
check("Request-rate is honoured as a delay, and visiting hours stop the run because they are not interpreted",
      identical(rb("User-agent: *\nRequest-rate: 1/30")$crawl_delay, 30) && identical(rb("User-agent: *\nRequest-rate: 2/1m")$crawl_delay, 30) &&
        !is.na(rb("User-agent: *\nVisit-time: 0600-0845")$problem) && !is.na(rb("User-agent: *\nRequest-rate: often")$problem))
# the gap across runs, counted from the log
new_dir(); MIN_GAP <- 2; MAX_REQUESTS <- 1
t_log <- as.POSIXct(format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"), format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
write.csv(data.frame(url = paste0(BASE, "/robots.txt"), file = NA, fetch_time_utc = format(t_log, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"), http_status = "404",
                     outcome = "no robots.txt on the site: no rules", ended_run = NA, content_type = "text/html", bytes = "1", md5 = NA, user_agent = UA),
          FETCH_LOG, row.names = FALSE, na = "")
reset_stub(good_site); r <- run("--online"); MIN_GAP <- 0; MAX_REQUESTS <- SHIPPED$MAX_REQUESTS
check("the first request of a run waits two seconds from the END of the second in which the log's last request was answered",
      length(stub$times) == 1 && stub$times[1] >= as.numeric(t_log) + 3 - 0.02, as.character(round(stub$times[1] - as.numeric(t_log), 2)))
# the wait after an early stop
ended_row <- function(age_s, time_txt = NULL) write.csv(data.frame(url = listing_url(1), file = NA,
  fetch_time_utc = if (is.null(time_txt)) format(Sys.time() - age_s, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC") else time_txt, http_status = "429",
  outcome = "refused, failing or not understood: requests end here", ended_run = "yes", content_type = "text/html", bytes = "1", md5 = NA, user_agent = UA),
  FETCH_LOG, row.names = FALSE, na = "")
new_dir(); ended_row(3540); reset_stub(good_site); r <- run("--online")
check("59 minutes after a run that ended early no new run starts", r$code == 4 && grepl("^WAIT", r$status) && length(stub$calls) == 0)
new_dir(); ended_row(3660); reset_stub(good_site); r <- run("--online")
check("61 minutes after it a run starts again", r$code == 0 && length(stub$calls) == 40)
new_dir(); ended_row(0, "03/12/2026 09:00"); reset_stub(good_site); r <- run("--online")
check("an early stop whose time on the log cannot be read keeps every run from starting", r$code == 4 && grepl("^WAIT", r$status) && grepl("cannot be read", r$status) && length(stub$calls) == 0)
new_dir(); reset_stub(function(url) if (grepl("/detail/196", url)) list(ok = FALSE, error = "Timeout was reached") else good_site(url))
r <- run("--online"); fl <- rd("_fetch_log.csv", RAW); n1 <- length(stub$calls); r2 <- run("--online")
check("a request that fails in mid-run ends the requests, is marked on the log, and starts the wait",
      grepl("/detail/196", tail(stub$calls, 1)) && grepl("^yes: a request failed", tail(fl$ended_run, 1)) && grepl("Requests ended early: a request failed", r$status) &&
        r2$code == 4 && grepl("^WAIT", r2$status) && length(stub$calls) == n1)
new_dir(); reset_stub(function(url) list(ok = FALSE, error = "CONNECT tunnel failed, response 502"))
r <- run("--online"); fl <- rd("_fetch_log.csv", RAW); r2 <- run("--online")
check("a proxy error other than a refusal (502) is not taken for the environment's refusal: it is logged as unknown and starts the wait",
      r$code == 4 && grepl("whether the site was contacted is not known", fl$outcome[1]) && fl$ended_run[1] %in% "yes" &&
        r2$code == 4 && grepl("^WAIT", r2$status) && length(stub$calls) == 1)
new_dir(); reset_stub(function(url) list(ok = FALSE, error = "Timeout was reached")); r <- run("--online")
check("a BLOCKED status proposes the fallback (HP saves the pages) and says no other route was tried",
      grepl("^BLOCKED", r$status) && grepl("Fallback: save the pages", r$status) && grepl("no other route tried", r$status))
# what may be cached under a page's name
new_dir(); net_reset()
try_page <- function(body, url, file, kind, ct = "text/html") { open_run(); reset_stub(function(u) ok_html(body, ct = ct)); fetch_page(url, file, kind) }
D195 <- paste0(BASE, "/agreement/detail/195.html")
o1 <- try_page(faithful_detail("61.21"), D195, "detail_195.html", "detail")
o2 <- try_page(listing_page(2), D195, "detail_195.html", "detail")
o3 <- try_page(detail_html(title_of("61.10"), dep_rows("61.10"), info = row_of("61.10")), D195, "detail_195.html", "detail")
o4 <- try_page(paste0("<html><head><title>Access denied</title></head><body>", strrep("Access denied. ", 30), "</body></html>"), paste0(BASE, NOTES_PATH), NOTES_FILE, "notes")
o5 <- try_page(sub("<div class=\"pagination.*?</div>", "", listing_page(2), perl = TRUE), listing_url(2), listing_file(2), "listing")
o6 <- try_page(sub("(<div class=\"pagination.*?</div>)", "\\1\\1", listing_page(2), perl = TRUE), listing_url(2), listing_file(2), "listing")
o7 <- try_page(faithful_detail("61.10"), D195, "detail_195.html", "detail", ct = "application/pdf")
o8 <- try_page("<html><body>short</body></html>", D195, "detail_195.html", "detail")
check("another instrument's detail page, a listing page, or a detail page without its own id is not cached as detail 195",
      grepl("names detail 331, not the page asked for", o1) && grepl("^rejected", o2) && grepl("does not carry its own id", o3) && !file.exists(file.path(RAW, "detail_195.html")))
check("a block page is not cached as the explanatory notes; a listing page with no pager, or with two, is not cached as a listing page",
      grepl("its title is not that of the explanatory notes", o4) && grepl("does not say which page", o5) && grepl("does not say which page", o6) &&
        !file.exists(file.path(RAW, NOTES_FILE)) && !file.exists(file.path(RAW, listing_file(2))))
check("an answer that is not HTML, or is too short to be a page, is not cached", grepl("content type is application/pdf", o7) && grepl("shorter than 200 bytes", o8))
o9 <- try_page(faithful_detail("61.10"), D195, "detail_195.html", "detail")
check("the page that says it is detail 195 is cached as detail 195", o9 == "saved" && file.exists(file.path(RAW, "detail_195.html")))
# a saved first listing page that may not be read decides nothing
new_dir(); reset_stub(good_site)
writeLines(c("refuse_from,refuse_until,lifted_at_utc,reported_on,lifted_on,reported_by,reason", "2026-11-29,2026-12-03,2026-12-03T08:25:04Z,2026-11-29,2026-12-03,test,made-up period"), WINDOWS_FILE)
put(listing_file(1), listing_html(LIST_ROWS[1:3], page = 1L, last = 3L)); prov(paste0(listing_file(1), ",2026-11-30,browser save,test,"))
r <- run("--online")
check("a first listing page saved while the portal was reported compromised is not read for its pager: nothing at all is asked for, robots.txt included (exit 6)",
      length(stub$calls) == 0 && r$code == 6 && grepl("may not be read", r$status) && grepl("Nothing was requested", r$status))
# record files are read before the first request
new_dir(); reset_stub(good_site); writeLines(c("refuse_from,refuse_until", "29/11/2026,2026-12-03"), WINDOWS_FILE); r <- run("--online")
check("an unreadable record of the compromised period stops the online mode before any request (exit 7)", r$code == 7 && length(stub$calls) == 0 && grepl("no request was made", r$status))
new_dir(); reset_stub(good_site); writeLines(c("name,date", "x,2026-10-01"), PROV_FILE); r <- run("--online")
check("... and so does an unreadable provenance file", r$code == 7 && length(stub$calls) == 0)
# the period on file in the repository counts wherever the working folders point
root <- new_dir(); REPO_WINDOWS <- file.path(root, "repo_windows.csv")
writeLines(c("refuse_from,refuse_until,lifted_at_utc", "2026-11-29,2026-12-03,2026-12-03T08:25:04Z"), REPO_WINDOWS)
put("detail_331.html", faithful_detail("61.21")); prov("detail_331.html,2026-11-30,browser save,test,"); r <- run()
check("the repository's own record of the period is applied although the working folders are elsewhere", r$code == 6 && grepl("inside the period", r$status))
new_dir(); win(lifted = "2026-12-03T08:25:04Z"); put("detail_331.html", faithful_detail("61.21"))
md5 <- unname(tools::md5sum(file.path(RAW, "detail_331.html"))); fetch_row("2026-12-03T08:00:00Z", md5); prov("detail_331.html,2026-12-04,browser save,test,")
check("a page the script fetched before the hold was lifted stays refused although a provenance row gives it a later day", run()$code == 6)

cat("\n== findings of the second independent check (2026-12-04) ==\n")
A <- "61.21"                      # a pilot instrument with an id on file (331), an examined EIF date and backlog rows
both <- function(chk, id) chk[grepl("^[12] ", chk$test) & chk$instrument_id %in% id, , drop = FALSE]
xw_of <- function(chk, id) chk[chk$test == "crosswalk" & chk$instrument_id %in% id, , drop = FALSE]
# 1. a wrong id on file must not make a same-day sibling pass for the instrument
new_dir(); lr <- listing_rows()
sib <- row_of(A); sib$title <- paste(title_of(A), "and Related Matters"); sib$num <- "99"; sib$did <- did_of(A)   # not on file, same day, under the id on file for A
lr <- c(set_row(lr, A, did = "777"), list(sib))                                                                 # A's own row links elsewhere
put("listing_all.html", listing_html(lr))
put(sprintf("detail_%s.html", did_of(A)), detail_html(sib$title, dep_rows(A), info = sib, did = did_of(A)))      # the sibling's page
r <- run(); chk <- rd("r10_pilot_checks.csv"); ins <- rd("pilot_instruments.csv", PORTAL_DIR); inv <- rd("pilot_listing_inventory.csv", PORTAL_DIR)
iA <- ins[ins$instrument_id == A, ]; xb <- both(chk, A); x3 <- res_of(chk, "3 ", A); x4 <- res_of(chk, "4 ", A)
check("a row reached through the id on file that only CONTAINS the instrument's title, while another row carries the closer title, is not confirmed: tests 3 and 4 are not made on it",
      iA$matched_by == "detail-page id" && iA$title_vs_file == "unclear" && nrow(x3) == 1 && x3$result == "not tested" && nrow(x4) == 1 && x4$result == "not tested" &&
        any(grepl("another row of the listing carries the closer title", xw_of(chk, A)$note)), paste(iA$matched_by, iA$title_vs_file))
check("... and that row's page is not read as the instrument's page: none of its backlog rows is compared",
      iA$detail_usable == "FALSE" && nrow(xb) > 0 && all(xb$result == "not tested") && all(grepl("another row of the listing carries the closer title", xb$note)),
      paste(unique(xb$result), collapse = "/"))
check("... the inventory marks the sibling's row as containing the instrument's title and gives the instrument to its own row",
      identical(inv$title_contains_title_of[inv$portal_id_today %in% "99"], A) && identical(inv$instrument_by_title[inv$detail_id %in% "777"], A))
# 2. a saved page must say the id its file is named after
new_dir(); put("listing_all.html", listing_html(listing_rows()))
put(sprintf("detail_%s.html", did_of(A)), detail_html(title_of(A), dep_rows(A), info = row_of(A), did = "999"))
r <- run(); chk <- rd("r10_pilot_checks.csv"); ins <- rd("pilot_instruments.csv", PORTAL_DIR); iA <- ins[ins$instrument_id == A, ]; xb <- both(chk, A)
check("a saved page whose own source names another detail id than its file name is not read as that page, whatever title it carries",
      iA$detail_identity == "misnamed" && iA$detail_usable == "FALSE" && nrow(xb) > 0 && all(xb$result == "not tested") &&
        any(xw_of(chk, A)$result == "DIFFERS" & grepl("names detail 999", xw_of(chk, A)$note)), iA$detail_identity)
# 3. a listing row vouches only for a page that does not speak against the instrument
new_dir(); put("listing_all.html", listing_html(listing_rows()))
other_day <- row_of(A); other_day$sigdate <- "01 January 1999"
put(sprintf("detail_%s.html", did_of(A)), detail_html(title_of(A), dep_rows(A), info = other_day, did = did_of(A)))
r <- run(); chk <- rd("r10_pilot_checks.csv"); ins <- rd("pilot_instruments.csv", PORTAL_DIR); iA <- ins[ins$instrument_id == A, ]; xb <- both(chk, A)
check("a page whose own source dates the title to another day is not vouched for by the listing row that links to it",
      iA$title_vs_file == "confirmed" && iA$detail_identity == "not confirmed" && iA$detail_usable == "FALSE" && grepl("signed 1999-01-01", iA$detail_title_note) &&
        nrow(xb) > 0 && all(xb$result == "not tested"), iA$detail_identity)
put(sprintf("detail_%s.html", did_of("70")), detail_html(paste("Protocol to Amend the", title_of("70")), dep_rows("70"), did = did_of("70")))
r <- run(); chk <- rd("r10_pilot_checks.csv"); ins <- rd("pilot_instruments.csv", PORTAL_DIR); i70 <- ins[ins$instrument_id == "70", ]; x70 <- both(chk, "70")
check("... nor is a page whose own title is that of another kind of instrument (a protocol to amend it)",
      i70$title_vs_file == "confirmed" && i70$detail_usable == "FALSE" && nrow(x70) > 0 && all(x70$result == "not tested"), i70$detail_identity)
# 4. undated headings
CUSTOMS <- "ASEAN Agreement on Customs"          # corpus 24, signed 2012-03-30; the portal also lists the agreement of that name of 1997
check("a title that stands twice among the headings is read with the date of the copy that carries one",
      identify_title(c(CUSTOMS, CUSTOMS), "24", REF, c(NA, "1997-03-01"))$verdict == "unclear" &&
        identify_title(c(CUSTOMS, CUSTOMS), "24", REF, c(NA, "2012-03-30"))$verdict == "confirmed")
ns <- namesakes_of(c(CUSTOMS, CUSTOMS, "ASEAN Tourism Agreement"), c("1997-03-01", "2012-03-30", "2002-11-04"), REF)
check("an instrument whose title the listing also shows on a row signed another day is a namesake, and an undated heading does not confirm it",
      identical(ns, "24") && identify_title(CUSTOMS, "24", REF, NA)$verdict == "confirmed" &&
        identify_title(CUSTOMS, "24", REF, NA, namesakes = ns)$verdict == "unclear" &&
        identify_title(CUSTOMS, "24", REF, "2012-03-30", namesakes = ns)$verdict == "confirmed", paste(ns, collapse = ","))
new_dir(); lr <- set_row(listing_rows(), "53.5", sigdate = "")
twin <- row_of("53.5"); twin$sigdate <- "01 January 1990"; twin$num <- "98"; twin$did <- "955"
put("listing_all.html", listing_html(c(lr, list(twin)))); r <- run(); chk <- rd("r10_pilot_checks.csv"); ins <- rd("pilot_instruments.csv", PORTAL_DIR)
check("a row whose signature date was not read is not matched by its title when the listing shows the same title on a row signed another day",
      ins$listing_row[ins$instrument_id == "53.5"] == "FALSE" &&
        any(xw_of(chk, "53.5")$result == "not tested" & grepl("signature date was not read", xw_of(chk, "53.5")$note)), ins$listing_row[ins$instrument_id == "53.5"])
# 5. kind words, numbers, short titles
conf <- function(h, id, d = sign_of(id)) identify_title(h, id, REF, d)$verdict
check("kind words are read by their stem, and a number is a number however it is written",
      conf("Protocol to Amend the Treaty of Amity and Cooperation in Southeast Asia", "12.1") == "confirmed" &&
        conf("Protocol IX Dangerous Goods", "53.5") == "confirmed" && conf("Ninth Protocol: Dangerous Goods", "53.5") == "confirmed" &&
        conf("Protocol 8 Dangerous Goods", "53.5") != "confirmed")
check("the first of a series may be written without its number; the second is another instrument",
      conf("Protocol to Amend the ASEAN Trade in Goods Agreement", "32.4") == "confirmed" &&
        conf("First Protocol to Amend the ASEAN Comprehensive Investment Agreement", "33.5") == "confirmed" &&
        conf("Second Protocol to Amend the ASEAN Trade in Goods Agreement", "32.4") != "confirmed")
check("an addendum to an instrument on file, an instrument of extension of it, a supplemental agreement to it: none is that instrument, even under its date",
      conf("Addendum to the Treaty on the Southeast Asia Nuclear Weapon-Free Zone", "11") != "confirmed" &&
        conf("Instrument of Extension of the ASEAN Memorandum of Understanding on the Trans-ASEAN Gas Pipeline Project", "47") != "confirmed" &&
        conf("Supplemental Agreement to the Basic Agreement on the ASEAN Industrial Complementation", "71") != "confirmed")
check("a title on file of two words is never a short form: a longer title that holds both words is not it, even under its date",
      conf("Agreement on the Establishment of the ASEAN Tourism Information Centre", "46") != "confirmed" && conf("ASEAN Tourism Agreement", "46") == "confirmed")
# 6. a row without a visible link: the id in its commented-out cell is compared with the id on file; a terminated row has no EIF date to compare
new_dir(); put("listing_all.html", listing_html(set_row(listing_rows(), A, status = "Terminated", eif = "", linked = FALSE)))
r <- run(); chk <- rd("r10_pilot_checks.csv"); ins <- rd("pilot_instruments.csv", PORTAL_DIR); inv <- rd("pilot_listing_inventory.csv", PORTAL_DIR)
iA <- ins[ins$instrument_id == A, ]; x3 <- res_of(chk, "3 ", A)
check("a row without a visible link whose commented-out Detail cell names the id on file is the instrument's row by that id: no crosswalk difference is reported for it",
      iA$listing_row == "TRUE" && grepl("^detail-page id \\(the row shows no link", iA$matched_by) && is.na(iA$detail_id_page) && iA$title_vs_file == "confirmed" &&
        !any(grepl("detail page other than the one on file", xw_of(chk, A)$note)) &&
        identical(inv$instrument_by_detail_id[inv$detail_id_commented %in% did_of(A)], A), iA$matched_by)
check("a terminated row that shows no date gives no EIF difference against an examined EIF date: the line is shown for information",
      !is.na(FI$d_eif_final[match(A, FI$instrument_id)]) && any(x3$result == "listed" & x3$scraped == "terminated; no date shown") &&
        !any(x3$result == "DIFFERS" & grepl("^EIF date", x3$note)), paste(x3$scraped, collapse = " / "))
# 7. the status line names the two kinds of comparison between the portal's own renderings
new_dir(); put("listing_all.html", listing_html(listing_rows()))
for (id in unique(bk_all$instrument_id)) put(sprintf("detail_%s.html", did_of(id)), faithful_detail(id))
r <- run()
check("the status line counts apart a row against its detail page and a row's link against the id in its commented-out cell",
      grepl("listing row against detail page, [0-9]+ comparison\\(s\\) agree, 0 differ; a row's visible link against the id in its commented-out cell, [0-9]+ agree, 0 differ", r$status))
# 8. relatives of instruments on file
new_dir(); kin <- row_of("71"); kin$title <- paste("Second Protocol to Amend the", title_of("71")); kin$sigdate <- "01 January 1995"; kin$num <- "97"; kin$did <- "956"
put("listing_all.html", listing_html(c(listing_rows(), list(kin)))); r <- run(); inv <- rd("pilot_listing_inventory.csv", PORTAL_DIR)
check("a row that is no instrument's own and whose title carries the whole title of an instrument on file names it as a relative; own rows name none",
      is.na(inv$instrument_by_title[inv$portal_id_today %in% "97"]) && identical(inv$title_contains_title_of[inv$portal_id_today %in% "97"], "71") &&
        all(is.na(inv$title_contains_title_of[!inv$portal_id_today %in% "97"])))

cat("\n== findings of the second independent check: conduct (2026-12-04) ==\n")
robots_site <- function(txt) function(url) if (url_path(url) == "/robots.txt")
  list(ok = TRUE, status = 200, content_type = "text/plain", location = NA_character_, body = charToRaw(txt)) else good_site(url)
log_row <- function(time, outcome = "saved", ended = NA) write.csv(data.frame(url = listing_url(1), file = "", fetch_time_utc = time, http_status = "200",
  outcome = outcome, ended_run = ended, content_type = "text/html", bytes = "1", md5 = NA, user_agent = UA), FETCH_LOG, row.names = FALSE, na = "")
# 1. nothing is fetched outside an online run
new_dir(); net_reset(); reset_stub(good_site)
o <- fetch_page(D195, "detail_195.html", "detail"); r0 <- polite_get(D195)
check("a page asked for outside an online run is not requested: nothing is sent, nothing is logged, nothing is saved",
      grepl("no online run is open", o) && isTRUE(r0$skipped) && length(stub$calls) == 0 && !file.exists(FETCH_LOG) && !file.exists(file.path(RAW, "detail_195.html")), o)
reached <- 0L; r1 <- real_http_get(D195, getter = function(...) { reached <<- reached + 1L; stop("network function called") })
net$opening <- TRUE; r2 <- real_http_get(D195, getter = function(...) { reached <<- reached + 1L; stop("network function called") }); net$opening <- FALSE
check("... the transport function itself hands nothing to the network outside a run, whoever calls it (and does inside one)",
      isTRUE(r1$skipped) && grepl("no online run is open", r1$error) && reached == 1L && !isTRUE(r2$skipped))
ended_row(600); o <- fetch_page(D195, "detail_195.html", "detail")
check("... also while the one-hour wait is running (the way three requests went out on 2026-12-03)", grepl("no online run is open", o) && length(stub$calls) == 0)
new_dir(); reset_stub(good_site); r <- run("--online"); n1 <- length(stub$calls)
o <- fetch_page(paste0(BASE, "/agreement/detail/999.html"), "detail_999.html", "detail")
check("... and once an online run has ended the door is shut again", r$code == 0 && grepl("no online run is open", o) && length(stub$calls) == n1)
# 2. robots.txt: Request-rate in any letter case; a file that cannot be relied on stops the ONLINE run
check("a Request-rate is read whatever the letter case of its unit, and one that cannot be worked out is a problem",
      identical(rb("User-agent: *\nRequest-rate: 1/90S")$crawl_delay, 90) && identical(rb("User-agent: *\nRequest-rate: 1/5M")$crawl_delay, 300) &&
        identical(rb("User-agent: *\nRequest-rate: 1/90s")$crawl_delay, 90) && !is.na(rb("User-agent: *\nRequest-rate: 1/5 per minute")$problem))
new_dir(); reset_stub(robots_site("User-agent: *\nRequest-rate: 1/5M\n")); r <- run("--online")
check("... online: one request in five minutes, written 1/5M, stops the run after robots.txt (exit 5)", r$code == 5 && length(stub$calls) == 1 && grepl("asks for 300 s", r$status), r$status)
new_dir(); reset_stub(robots_site("User-agent: *\nVisit-time: 0100-0500\n")); r <- run("--online")
check("robots.txt that sets visiting hours stops the online run after that one request (exit 5)", r$code == 5 && length(stub$calls) == 1 && grepl("visiting hours", r$status), r$status)
new_dir(); reset_stub(robots_site("User-agent: *\nCrawl-delay: soon\n")); r <- run("--online")
check("... and so does a Crawl-delay that cannot be read", r$code == 5 && length(stub$calls) == 1)
new_dir(); reset_stub(function(url) if (url_path(url) == "/robots.txt") list(ok = TRUE, status = 302, content_type = "text/html", location = "/robots.txt", body = raw(0)) else good_site(url))
r <- run("--online"); fl <- rd("_fetch_log.csv", RAW)
check("robots.txt that redirects to itself: STOPPED (the site answered), one request sent, and no log line claims a request that was not",
      r$code == 5 && grepl("^STOPPED", r$status) && grepl("redirects in a circle", r$status) && length(stub$calls) == 1 && nrow(fl) == 1 && grepl("^yes", fl$ended_run[1]), r$status)
# 3. what starts the one-hour wait, and what does not
new_dir(); reset_stub(function(url) if (url_path(url) == L1) ok_html(listing_html(LIST_ROWS[1:3], page = 1L, last = 31L)) else good_site(url))
r <- run("--online"); fl <- rd("_fetch_log.csv", RAW); n1 <- length(stub$calls); r2 <- run("--online")
check("a pager that shows more pages than a run will fetch ends the requests, marks the log with the reason, and starts the wait",
      grepl("^yes: the pager shows 31 listing pages", tail(fl$ended_run, 1)) && r2$code == 4 && grepl("^WAIT", r2$status) && grepl("the pager shows 31", r2$status) &&
        length(stub$calls) == n1, tail(fl$ended_run, 1))
new_dir(); reset_stub(robots_site("User-agent: *\nDisallow: /\n")); r <- run("--online"); r2 <- run("--online")
check("robots.txt that forbids the run starts the wait: a second run at once asks nothing", r$code == 5 && r2$code == 4 && grepl("^WAIT", r2$status) && length(stub$calls) == 1)
new_dir(); reset_stub(function(url) if (grepl("/detail/196", url)) list(ok = FALSE, error = "CONNECT tunnel failed, response 403") else good_site(url))
r <- run("--online"); fl <- rd("_fetch_log.csv", RAW); n1 <- length(stub$calls); r2 <- run("--online")
check("a refusal by this environment's own proxy in mid-run starts no wait (the site was not contacted): the next run goes on",
      all(is.na(fl$ended_run)) && any(grepl("refused by this environment's proxy", fl$outcome)) && !grepl("^WAIT", r2$status) && length(stub$calls) > n1,
      paste(na.omit(fl$ended_run), collapse = "|"))
# 4. a period still open on file, with no hold file
new_dir(); reset_stub(good_site); writeLines(c("refuse_from,refuse_until,lifted_at_utc", "2026-11-29,,"), WINDOWS_FILE); r <- run("--online")
check("a period of reported compromise that is still open on file bars requests as a hold does (exit 3, nothing asked)",
      r$code == 3 && length(stub$calls) == 0 && grepl("has not ended on file", r$status) && grepl("no refuse_until and no lifted_at_utc", r$status), r$status)
# 5. the fetch log is not filled in and written back when it is damaged
new_dir(); reset_stub(good_site)
writeLines("\"https://agreement.asean.org/robots.txt\",\"\",\"2026-12-03T08:27:31Z\",\"404\",\"no robots.txt on the site: no rules\",\"\",\"text/html\",\"1\",\"\"", FETCH_LOG)
before <- readLines(FETCH_LOG); r <- run("--online"); r2 <- run()
check("a fetch log that has lost its header line stops both modes (exit 7), asks nothing, and is left as it is",
      r$code == 7 && r2$code == 7 && length(stub$calls) == 0 && identical(readLines(FETCH_LOG), before) && grepl("header line is missing", r$status), r$status)
# 6. text from the network is cleaned before it is written
bad <- rawToChar(as.raw(c(0x2f, 0x61, 0xe9, 0xff)))
new_dir(); reset_stub(function(url) if (grepl("/detail/196", url)) list(ok = TRUE, status = 302, content_type = "text/html", location = paste0("https://elsewhere.example", bad), body = raw(0)) else good_site(url))
r <- run("--online"); r2 <- run()
rl <- function(f) paste(readLines(f, warn = FALSE), collapse = "\n")
check("a header that is not valid UTF-8 is written as bytes in angle brackets: the logs stay readable and the script runs again",
      r$code == 0 && validUTF8(rl(FETCH_LOG)) && validUTF8(rl(STATUS_FILE)) && validUTF8(rl(LOG_FILE)) && grepl("<e9><ff>", rl(FETCH_LOG), fixed = TRUE) && r2$code == 0,
      paste(r$code, r2$code, r2$err))
# 7. one online run at a time
new_dir(); reset_stub(good_site); dir.create(lock_dir(), recursive = TRUE); r <- run("--online")
check("an online run does not start while another holds the lock (exit 4, nothing asked, the lock left alone)",
      r$code == 4 && length(stub$calls) == 0 && grepl("another online run", r$status) && dir.exists(lock_dir()), r$status)
Sys.setFileTime(lock_dir(), Sys.time() - LOCK_MAX - 60); r <- run("--online")
check("... a lock older than any run can last was left behind: it is taken over, and given back when the run ends", r$code == 0 && length(stub$calls) > 0 && !dir.exists(lock_dir()))
new_dir(); reset_stub(robots_site("User-agent: *\nDisallow: /\n")); r <- run("--online")
check("... the lock is given back also when the run stops at its opening", r$code == 5 && !dir.exists(lock_dir()))
# 8. the time on the log's last line
new_dir(); reset_stub(good_site); log_row("03/12/2026 09:00"); r <- run("--online")
check("a last log line whose time cannot be read keeps a run from starting: the gap since the last request would be unknown (exit 7)",
      r$code == 7 && length(stub$calls) == 0 && grepl("cannot be read", r$status), r$status)
new_dir(); reset_stub(good_site); log_row(format(Sys.time() + 3600, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")); slept <- 0
real_nap <- nap; nap <- function(seconds) slept <<- slept + seconds; r <- run("--online"); nap <- real_nap
check("... and so does a last line dated ahead of the clock: the script does not sleep until then", r$code == 7 && length(stub$calls) == 0 && slept == 0 && grepl("ahead of this machine's clock", r$status), r$status)
# 9. a Crawl-delay above the limit stops the run instead of being waited out
new_dir(); reset_stub(robots_site("User-agent: *\nCrawl-delay: 500\n")); slept <- 0
nap <- function(seconds) slept <<- slept + seconds; r <- run("--online"); nap <- real_nap
check("a Crawl-delay above the limit stops the run after robots.txt: the script never waits that long", r$code == 5 && length(stub$calls) == 1 && slept < 5, paste(r$code, slept))
# 10. a page the script fetched is judged by that fetch, at both ends of a period
new_dir(); win(lifted = "2026-12-03T08:25:04Z"); put("detail_331.html", faithful_detail("61.21"))
md5 <- unname(tools::md5sum(file.path(RAW, "detail_331.html"))); fetch_row("2026-11-20T08:00:00Z", md5); prov("detail_331.html,2026-12-04,browser save,test,")
r <- run()
check("a page the script fetched before the period is read, whatever later day a provenance row gives the same file", r$code == 0, r$status)
# 11. started from the wrong folder; found from another folder
tmpd <- tempfile("elsewhere_"); dir.create(tmpd); old_wd <- setwd(tmpd); r <- tryCatch(run(), finally = setwd(old_wd))
check("started from a folder that does not hold the inputs, the script says so (exit 2) and writes nothing there",
      r$code == 2 && length(list.files(tmpd, recursive = TRUE)) == 0 && any(grepl("Run the script from the repository root", r$out)), paste(r$out, collapse = " "))
fake <- file.path(tempfile("r10 space "), "fake repo"); dir.create(file.path(fake, "data", "portal"), recursive = TRUE)
invisible(file.copy("r10_portal_pilot.R", file.path(fake, "r10_portal_pilot.R"))); invisible(file.copy("r10_portal_pilot.R", file.path(fake, "renamed copy.R")))
writeLines(c("hold: yes", "since: 2026-11-29"), file.path(fake, "data", "portal", "HOLD.txt"))
# the script is started in a process of its own with --paths (which reads no input and asks nothing of the site) from a folder that holds nothing
from_elsewhere <- function(args, source_only = "") {
  old_wd <- setwd(tmpd); on.exit(setwd(old_wd))
  suppressWarnings(system2(file.path(R.home("bin"), "Rscript"), args, stdout = TRUE, stderr = TRUE, env = paste0("R10_PILOT_SOURCE_ONLY=", source_only)))
}
p1 <- from_elsewhere(c(shQuote(file.path(fake, "r10_portal_pilot.R")), "--paths"))
check("started from another folder by a path that holds a space, the script finds its own repository and the hold in it",
      any(p1 == paste("script folder:", normalizePath(fake))) && any(p1 == "hold seen: TRUE"), paste(p1, collapse = " | "))
p2 <- from_elsewhere(c(shQuote(file.path(fake, "renamed copy.R")), "--paths"))
check("... also when the file has another name", any(p2 == "hold seen: TRUE"), paste(p2, collapse = " | "))
p3 <- from_elsewhere(c("-e", shQuote(sprintf("source('%s'); cat('hold seen:', network_hold(), '\\n')", file.path(fake, "r10_portal_pilot.R")))), source_only = "1")
check("... and when it is sourced from another folder", any(p3 == "hold seen: TRUE "), paste(tail(p3, 2), collapse = " | "))
check("--paths wrote nothing into the folder it was started from", length(list.files(tmpd, recursive = TRUE)) == 0)

cat("\n== findings of the final check of the conduct corrections (2026-12-04) ==\n")
with_log <- function(lines) writeLines(lines, FETCH_LOG)
HDR <- "\"url\",\"file\",\"fetch_time_utc\",\"http_status\",\"outcome\",\"ended_run\",\"content_type\",\"bytes\",\"md5\",\"user_agent\""
# 1. the readers read local files only
reset_stub(good_site); a1 <- html_doc(listing_url(1)); a2 <- parse_listing(listing_url(2)); a3 <- parse_detail(D195)
e1 <- tryCatch(read_chr("https://agreement.asean.org/x.csv"), error = function(e) conditionMessage(e))
e2 <- tryCatch(read_lines("https://agreement.asean.org/robots.txt"), error = function(e) conditionMessage(e))
check("the page readers parse local bytes only: handed an address they read nothing, and nothing is handed to the network",
      is.null(a1) && NROW(a2$rows) == 0 && is.null(a3$deposits) && curl_hits == 0L && length(stub$calls) == 0, paste(curl_hits, NROW(a2$rows)))
check("... and the file readers stop on an address instead of opening it", is.character(e1) && grepl("is an address", e1) && is.character(e2) && grepl("is an address", e2))
new_dir(); old_xw <- XW_PATH; XW_PATH <- "https://agreement.asean.org/x.csv"; r <- run(); XW_PATH <- old_xw
check("an input given as an address stops the script before anything is read (exit 2)", r$code == 2 && any(grepl("local files only", r$out)) && curl_hits == 0L)
# 2. a period whose end still lies ahead
new_dir(); reset_stub(good_site); writeLines(c("refuse_from,refuse_until,lifted_at_utc", sprintf("2026-11-29,%s,", format(today_utc()))), WINDOWS_FILE); r <- run("--online")
check("a period of reported compromise whose end still lies ahead bars requests too (exit 3, nothing asked)",
      r$code == 3 && length(stub$calls) == 0 && grepl("lies ahead", r$status), r$status)
# 3. the proxy exemption is decided by the failed request, not by words the site sends
new_dir(); reset_stub(function(url) if (url_path(url) == url_path(listing_url(2))) ok_html(listing_page(2), ct = "text/plain; code 403 from proxy") else good_site(url))
r <- run("--online"); fl <- rd("_fetch_log.csv", RAW); n1 <- length(stub$calls); r2 <- run("--online")
check("proxy wording inside a Content-Type the site sends does not switch the wait off",
      any(grepl("^yes", fl$ended_run)) && r2$code == 4 && grepl("^WAIT", r2$status) && length(stub$calls) == n1, paste(na.omit(fl$ended_run), collapse = "|"))
# 4. a damaged fetch log is never taken as it stands
new_dir(); reset_stub(good_site); file.create(FETCH_LOG); r <- run("--online"); r2 <- run()
check("an empty fetch log is damage, not 'no log' (exit 7 in both modes, nothing asked, the file left as it is)",
      r$code == 7 && r2$code == 7 && length(stub$calls) == 0 && file.size(FETCH_LOG) == 0 && grepl("it is empty", r$status), r$status)
new_dir(); reset_stub(good_site)
with_log(c("\"url\",\"file\",\"fetch_time_utc\",\"http_status\",\"outcome\",\"content_type\",\"bytes\",\"md5\"", "\"u\",\"\",\"2026-12-03T08:27:31Z\",\"429\",\"refused\",\"text/html\",\"1\",\"\""))
before <- readLines(FETCH_LOG); r <- run("--online")
check("a fetch log without its ended_run column stops the run (the wait could not be read) and is not rewritten",
      r$code == 7 && length(stub$calls) == 0 && identical(readLines(FETCH_LOG), before), r$status)
new_dir(); reset_stub(good_site); ended_row(600); full <- readBin(FETCH_LOG, "raw", file.size(FETCH_LOG)); writeBin(full[seq_len(length(full) - 9)], FETCH_LOG)
cut_bytes <- file.size(FETCH_LOG); r <- run("--online")
check("a fetch log whose last line is cut off stops the run and is not rewritten", r$code == 7 && length(stub$calls) == 0 && file.size(FETCH_LOG) == cut_bytes && grepl("cut off", r$status), r$status)
new_dir(); reset_stub(good_site)
with_log(c(HDR, sprintf("\"u\",\"\",\"%s\",\"429\",\"refused\",\"Yes: refused\",\"text/html\",\"1\",\"\",\"x\"", format(Sys.time() - 600, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"))))
r <- run("--online")
check("the mark of an early ending is read whatever its letter case", r$code == 4 && grepl("^WAIT", r$status) && length(stub$calls) == 0)
new_dir(); open_run(); reset_stub(good_site); o <- fetch_page(D195, "detail_195.html", "detail")
check("the log is put in place whole: no half-written copy is left beside it", o == "saved" && !length(list.files(RAW, pattern = "_fetch_log\\.csv\\.new")))
real_log <- FETCH_LOG; FETCH_LOG <- file.path(RAW, "no_such_folder", "_fetch_log.csv")
e <- tryCatch({ log_fetch("u", "", 200, "saved"); "written" }, error = function(e) conditionMessage(e)); FETCH_LOG <- real_log
check("a log line that cannot be written stops the script: no request goes unrecorded after it", grepl("could not be written in full", e), e)
# 5. a full disk: a page is on the disk only if every byte of it is
new_dir(); reset_stub(good_site); file.create(file.path(RAW, "detail_195.html")); r <- run("--online")
check("an empty file under a page's name is not a cached page: the page is asked for and saved",
      any(grepl("/agreement/detail/195", stub$calls)) && file.size(file.path(RAW, "detail_195.html")) > 0)
new_dir(); reset_stub(good_site)
writeBin <- function(object, con, ...) if (is.character(con) && grepl("detail_196\\.html$", con)) base::writeBin(raw(0), con) else base::writeBin(object, con, ...)
r <- run("--online"); rm(writeBin); fl <- rd("_fetch_log.csv", RAW); n1 <- length(stub$calls); r2 <- run("--online")
check("a page that reaches the disk short of its bytes is removed, the requests end there, and the wait starts",
      !file.exists(file.path(RAW, "detail_196.html")) && grepl("/detail/196", tail(stub$calls[seq_len(n1)], 1)) &&
        any(grepl("could not be written to the folder in full", fl$outcome)) && r2$code == 4 && length(stub$calls) == n1, paste(tail(fl$outcome, 2), collapse = " | "))
# 6. the lock
new_dir(); net_reset(); took <- take_lock(); writeLines("pid: 1; started: elsewhere", file.path(lock_dir(), "owner.txt")); release_lock()
check("a run gives back only a lock it owns: one taken over by another run meanwhile is left alone", took && dir.exists(lock_dir()))
unlink(lock_dir(), recursive = TRUE)
new_dir(); reset_stub(good_site); ended_row(600); r <- run("--online")
check("a run that finds it must wait gives the lock back", r$code == 4 && grepl("^WAIT", r$status) && !dir.exists(lock_dir()))
# the real way out (quit) gives the lock back too: the script in a process of its own, with the network function replaced by one that stops
child_dir <- tempfile("r10child_"); dir.create(file.path(child_dir, "portal", "raw"), recursive = TRUE); dir.create(file.path(child_dir, "review"))
child <- suppressWarnings(system2(file.path(R.home("bin"), "Rscript"), c("-e", shQuote(paste(
  "source('r10_portal_pilot.R')", "utils::assignInNamespace('GET', function(...) stop('no network'), ns = 'httr')",
  "SOURCE_ONLY <- FALSE", "main('--online')", sep = "; "))), stdout = TRUE, stderr = TRUE,
  env = c("R10_PILOT_SOURCE_ONLY=1", paste0("R10_PORTAL_DIR=", file.path(child_dir, "portal")), paste0("R10_REVIEW_DIR=", file.path(child_dir, "review")))))
st_child <- attr(child, "status"); status_child <- file.path(child_dir, "review", "r10_pilot_status.txt")
check("... through the script's real ending (quit) as well: exit 4 after a failed first request, and no lock left behind",
      identical(as.integer(st_child), 4L) && file.exists(status_child) && grepl("^BLOCKED", readLines(status_child, warn = FALSE)[1]) &&
        !dir.exists(file.path(child_dir, "portal", "raw", "_online.lock")), paste(st_child, tail(child, 1)))
# 7. page identity at fetch, part by part
two_ids <- sub("Feed</a>", "Feed</a><a href=\"https://agreement.asean.org/feed/detail/331.html\">Feed</a>", faithful_detail("61.10"), fixed = TRUE)
o1 <- try_page(two_ids, D195, "detail_195.html", "detail")
check("a detail page whose source names two detail ids does not say which page it is: not cached", grepl("more than one detail id", o1) && !file.exists(file.path(RAW, "detail_195.html")), o1)
o2 <- try_page(sub("</body></html>$", "", faithful_detail("61.10")), D195, "detail_195.html", "detail")
check("a detail page cut off before its closing tag is not cached", grepl("cut off", o2) && !file.exists(file.path(RAW, "detail_195.html")), o2)
o3 <- try_page(paste0("<!DOCTYPE html><html><head><title>Explanatory Notes</title></head><body><h4>Explanatory Notes</h4><p>", strrep("Access to this page is restricted. ", 12), "</p></body></html>"),
               paste0(BASE, NOTES_PATH), NOTES_FILE, "notes")
check("a page under the notes' title that does not carry their words is not cached as the notes", grepl("not that of the explanatory notes", o3) && !file.exists(file.path(RAW, NOTES_FILE)), o3)
new_dir(); open_run(); reset_stub(function(url) if (url_path(url) == url_path(listing_url(2)))
  ok_html(listing_html(c(LIST_ROWS[seq_len(HALF)], LIST_ROWS[HALF + 1]), page = 2L, last = 2L)) else good_site(url))   # page 1's rows and one more, under page 2's pager
o_a <- fetch_page(listing_url(1), listing_file(1), "listing"); o_b <- fetch_page(listing_url(2), listing_file(2), "listing")
check("a listing page most of whose rows stand on a page fetched before is another page under this page's pager: not cached, and the requests end",
      o_a == "saved" && grepl("already stand on a listing page fetched before", o_b) && !file.exists(file.path(RAW, listing_file(2))) && !is.na(net$halt), o_b)
# 8. the gate, once more: a page is not asked for while a run is only opening
new_dir(); net_reset(); net$opening <- TRUE; reset_stub(good_site); o <- fetch_page(D195, "detail_195.html", "detail"); net$opening <- FALSE
check("while a run is only opening (robots.txt not yet answered) no page is asked for", grepl("no online run is open", o) && length(stub$calls) == 0, o)
new_dir(); reset_stub(function(url) if (url_path(url) == "/robots.txt") list(ok = TRUE, status = 302, content_type = "text/html", location = "/search/ajax_list_data/1.html", body = raw(0)) else good_site(url))
r <- run("--online")
check("robots.txt that redirects to something that is not a robots file is not followed (one request, exit 5)",
      r$code == 5 && length(stub$calls) == 1 && grepl("not a robots file", r$status), r$status)
# 9. what a hold, an R error and an interrupt leave on the log
new_dir(); k <- 0L; reset_stub(function(url) { k <<- k + 1L; if (k == 4L) writeLines(c("hold: yes", "since: 2026-12-04"), HOLD_FILE); good_site(url) })
r <- run("--online"); fl <- rd("_fetch_log.csv", RAW); unlink(HOLD_FILE); n1 <- length(stub$calls); r2 <- run("--online")
check("a hold put in place in mid-run ends the requests and starts NO wait: once it is lifted the next run goes on",
      n1 == 4L && all(is.na(fl$ended_run)) && !grepl("^WAIT", r2$status) && length(stub$calls) > n1, paste(n1, paste(na.omit(fl$ended_run), collapse = "|")))
new_dir(); reset_stub(function(url) if (grepl("/detail/196", url)) list(ok = TRUE, content_type = "text/html", location = NA_character_, body = charToRaw("x")) else good_site(url))
r <- run("--online"); fl <- rd("_fetch_log.csv", RAW); n1 <- length(stub$calls); r2 <- run("--online")
check("a run left by an R error after a request was sent: that request is put on the log, the log is marked, and the wait starts",
      r$code == -1 && grepl("/detail/196", fl$url[nrow(fl)]) && grepl("the answer was not handled", fl$outcome[nrow(fl)]) &&
        grepl("^yes: the run was left by an error", fl$ended_run[nrow(fl)]) && r2$code == 4 && grepl("^WAIT", r2$status) && length(stub$calls) == n1,
      paste(r$code, tail(fl$outcome, 1)))
check("... and after such an ending the lock is not left behind and the door is shut", !dir.exists(lock_dir()) && !isTRUE(net$open) && !isTRUE(net$opening))
# 10. where the script is, after source(chdir = TRUE) with a relative name
p4 <- { old_wd <- setwd(dirname(fake)); x <- suppressWarnings(system2(file.path(R.home("bin"), "Rscript"), c("-e", shQuote(sprintf(
  "source('%s', chdir = TRUE); cat('\\nrepo:', REPO_DIR, '\\nhold seen:', network_hold(), '\\n')", file.path(basename(fake), "r10_portal_pilot.R")))),
  stdout = TRUE, stderr = TRUE, env = "R10_PILOT_SOURCE_ONLY=1")); setwd(old_wd); x }
check("sourced by a relative name with a change of folder, the script still knows its repository by its full path",
      any(p4 == paste("repo:", normalizePath(fake), "")) && any(p4 == "hold seen: TRUE "), paste(tail(p4, 3), collapse = " | "))
check("no test handed an address to R's own readers", curl_hits == 0L)

check("the whole test run changed nothing under data/ or output/", identical(SNAP0, repo_snapshot()))

res <- do.call(rbind, results)
cat(sprintf("\n%d check(s): %d passed, %d FAILED.\n", nrow(res), sum(res$ok), sum(!res$ok)))
if (any(!res$ok)) { cat("FAILED:\n"); cat(paste0("  - ", res$check[!res$ok]), sep = "\n"); quit(save = "no", status = 1) }
quit(save = "no", status = 0)
