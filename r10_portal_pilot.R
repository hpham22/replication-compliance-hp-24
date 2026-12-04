# =============================================================================
# r10_portal_pilot.R -- R9 addendum 16, Part L: the R10 pilot.
#
# Purpose: test the scraper and the crosswalk on instruments HP has already
# read by hand, before any full scrape. Scope: the AFAS family (portal 20 and
# 20.1-20.27) and the other instruments in the backlog (Appendix B).
#
#   Rscript r10_portal_pilot.R            OFFLINE (the default): parses the
#                                         pages saved under data/portal/raw/
#                                         and never touches the network
#   Rscript r10_portal_pilot.R --online   reachability check first; if the site
#                                         answers, fetch the pilot pages
#                                         politely, then parse and test
#   Rscript r10_portal_pilot.R --scope    only (re)write data/portal/pilot_scope.csv
#   Rscript r10_portal_pilot.R --paths    only say where the script looks (its
#                                         own folder, the hold files) and
#                                         whether a hold is seen; reads no
#                                         input and writes nothing
#   (--offline is accepted and means the default. Any other argument stops the
#   script before anything happens, so a mistyped flag cannot send a request.)
#   Run it from the repository root: started anywhere else it says so and
#   writes nothing. The repository's own hold and period file are found from
#   where this file lies when it is started with Rscript or R -f (under any
#   file name, by a path that holds a space) or sourced by its name. Started
#   through standard input, sys.source() or eval(parse()) it cannot know
#   where it lies and takes the working folder; --paths shows what it took.
#
# THE HOLD. If data/portal/HOLD.txt exists, no request is made, whatever flag
# is given: the check sits where the network is touched, on every request, and
# redirecting the script's directories does not switch it off. A saved page is
# then read only if its capture date on record is earlier than the hold's
# `since` date. Dates are accepted only as YYYY-MM-DD; a page with no date, an
# unreadable date, or one record without a date is not read, and of several
# dates the latest counts. Only HP lifts the hold (by saying so; the file is
# then removed). A period of reported compromise that has not ended on file
# (a row of suspect_windows.csv without an end, or with an end that still
# lies ahead) bars requests in the same way.
#
# Conduct (addendum 16L): robots.txt is honoured (wildcards, end anchors,
# Crawl-delay and Request-rate included; an answer that is not a robots file,
# or one that sets visiting hours, stops the run); at most one request every
# two seconds, counted from the previous answer (across runs: from the end of
# the second the fetch log gives); raw HTML is cached under data/portal/raw/
# with its fetch time; no address is requested twice in a run (a fragment
# does not make another address) and a cached page is never fetched again.
# If the site cannot be reached the script stops, says so, and does NOT try
# another route. Any answer other than "found", "not found" or a redirect
# inside the host ends the requests of that run, and so do one unusable
# listing page, two unusable answers with no page saved between them, or one
# body that the site serves under two addresses. One online run at a time: a
# second one does not start while the first holds the lock
# (data/portal/raw/_online.lock).
# THE WAIT. After a run whose requests ended early no new online run starts
# for an hour: a refusal or a failure, answers that were not the pages asked
# for, the request cap, a pager that shows more pages than a run fetches, a
# robots.txt that forbids the run, cannot be relied on or redirects in a
# circle. The log line on which the run ended is marked with the reason. Two
# endings start NO wait: a hold (it bars every request while it stands), and
# a refusal by this environment's own proxy (403 or 407 on its CONNECT, at
# any request: the site was never contacted).
# A page is cached under a name only if it SAYS it is that page: a listing
# page through its pager (and most of its rows must be rows that no listing
# page fetched before carries), a detail page through the feed link in its
# source (one id, and the id asked for), the notes through their title and
# their text; a detail page and the notes must end with their closing tag (a
# page cut off on the way is not the page); anything else is set aside under
# raw/_rejected/. A robots.txt that redirects is followed only to a robots
# file. The record files
# (suspect_windows.csv, _provenance.csv, _fetch_log.csv) are read before the
# first request; a fetch log that is empty, has lost its header line or its
# ended_run column, is cut off in its last line, or whose last line carries
# a time that cannot be read or lies ahead of the clock, stops the run (it
# is never filled in and written back). Every request is a line
# of data/portal/raw/_fetch_log.csv, with the User-Agent it carried; text
# that came with an answer is cleaned of bytes that are not valid UTF-8
# before it is written, and a Location that is not valid text is not followed.
# NOTHING IS FETCHED BY CALLING THIS SCRIPT'S FUNCTIONS DIRECTLY: only
# `--online` sends requests, behind its opening checks (hold, open period,
# other run, wait, robots.txt, gap), and outside such a run the request
# functions send nothing. Nor do the readers: every file is read from the
# local disk, pages are parsed from bytes, and a path that is an address
# stops the script (R's own readers would otherwise fetch it themselves).
# What this does NOT stop: run_online() called by hand skips the checks
# main() makes first (it reads the record files itself), and setting the
# gate's flags by hand opens it. On 2026-12-03, before the gate existed,
# three pages were fetched by direct calls of fetch_page() while the layout
# was being learned; data/portal/raw/README.md says which.
# The wait, the gap across runs and the lock belong to the saved-pages
# folder (data/portal/raw/): a run that is pointed at another folder through
# R10_PORTAL_DIR (the tests do so, against a stub) is not bound by them.
# Only the hold and the period file reach across folders.
# A run left by an R error or an interrupt after a request was sent puts the
# request still in flight on the log and marks it, so the wait starts. The
# log is written whole and put in place by a rename; a page counts as saved
# only when every byte of it is on the disk (a full disk ends the requests).
#
# Nothing here is written into final values or into the template. Outputs:
#   data/portal/pilot_scope.csv             which pages the pilot needs
#   data/portal/pilot_instruments.csv       one row per pilot instrument (listing)
#   data/portal/pilot_deposits.csv          one row per deposit (detail pages)
#   data/portal/pilot_listing_inventory.csv every row of the listing as read
#                                           (the portal's table of contents;
#                                           only the pilot's rows are tested)
#   output/review/r10_pilot_checks.csv      every comparison made, with its result
#   output/review/r10_pilot_mismatch.csv    the comparisons that differ or could
#                                           not be made (acceptance tests 1-4,
#                                           act types, crosswalk)
#   output/review/r10_pilot_status.txt      one line: the current state
#   output/review/r10_pilot_log.txt         every state the script has reported
# When a run reads no page (hold, or nothing saved), the result files of an
# earlier run are removed: they would describe pages that no longer count.
#
# Exit status: 0 the pilot ran (or --scope, --paths); 1 an R error (a fault
# in this script: the status line says so); 2 bad arguments, or not started
# from the repository root; 3 hold in force, or a period of reported
# compromise still open on file; 4 the site could not be reached, refused, a
# run ended early under an hour ago, or another online run is under way;
# 5 robots.txt forbids the run or cannot be read; 6 no page to read (nothing
# saved; the saved first listing page may not be read; or the site answered
# but served no usable page); 7 a record file cannot be read or relied on
# (_provenance.csv, suspect_windows.csv, _fetch_log.csv): the online mode
# then stops before any request.
#
# What the online mode asks of the site. (1) robots.txt. (2) The listing:
# /search/ajax_list_data/1.html, then pages 2 to the last page its pager
# shows. The site root is NOT asked for: it is a shell whose script loads the
# listing from that address (read off the root page on 2026-12-03). (3) The
# detail page, /agreement/detail/<id>.html, of every pilot instrument whose
# id is on file (the crosswalk takes ids from the seed and from HP's
# inst_status_source cells). (4) Once, the detail pages of the pilot
# instruments without an id on file, found through the listing row that
# carries their title and signature date. (5) The portal's explanatory notes
# (linked from every page's header), kept for the record. With 18 listing
# pages that is about 55 requests; the cap is 80.
#
# THE PAGES, as first seen on 2026-12-03 (the parser was written before from
# the addendum's description and adapted to these). They are UTF-8 and
# declare no character set; the encoding is therefore stated when they are
# read.
#   A LISTING PAGE is a table headed No. | Name of Instrument (two columns
#   wide) | Signature | Ratification/Acceptance/ Notification | Status. A row
#   across the table names the pillar. An instrument's row holds its number
#   ("20."), its title linked to the text PDF, the place (a link) and date of
#   signature, the entry-into-force clause (the column headed "Ratification/
#   Acceptance/ Notification"; many entries say only "Not Required"), and a
#   status cell: the status ("In Force (IF)", "Not In Force (NIF)") linked to
#   the detail page, followed by the EIF date. A sub-instrument's row has one
#   cell more: an empty first cell, then its number ("20.10.") in the first
#   of the title's two columns. A terminated instrument's status is plain
#   text ("Terminated") without a link; a date beside it (2 of 44 such rows)
#   may be the termination date and is kept apart (status_date), not taken
#   for the EIF date. A terminated row therefore has no EIF date to compare:
#   test 3 shows its line for information. The row's deposits stand inside an
#   HTML comment in the status cell, and every row carries a commented-out
#   "Detail" cell whose link names its detail page, also where the status is
#   not linked: that id is kept in a column of its own (detail_id_commented)
#   and COMPARED with an id on file; it is not followed (no page is asked for
#   through it).
#   THE NUMBER A ROW PRINTS IS ITS PLACE IN TODAY'S LISTING, not a key: it
#   moves when the Secretariat adds an instrument. Rows are therefore matched
#   on the detail-page id, else on the title together with the signature
#   date; the number is compared and reported, and never matches a row by
#   itself.
#   A DETAIL PAGE shows "Instruments of Ratification" and a table No. |
#   Member State | Date | Document Type. The type is linked to the
#   instrument's PDF (named by its upload time) where one was uploaded; it
#   can also be plain text, or empty. The page's <title> is the same on every
#   page ("Document Detail"); the instrument's own title, signature date,
#   clause, status and EIF date stand in a commented-out block of the page
#   source, with a feed link that carries the page's own id.
#   What stands inside comments is read as a second witness only: it
#   confirms whose page a page is, and it is compared with the visible cells
#   (the "portal:" lines of the checks file); the acceptance tests read the
#   visible deposit table and the visible cells of the listing row.
#   NOT SEEN on the pilot's 36 pages, so not tested by it: a detail page
#   whose deposit table is empty, and a party that is not one of the eleven
#   states (the listing shows such parties under three rows).
# tests/test_r10_pilot.R exercises the script on made-up pages in this layout
# (and in a plainer one); the pilot's run on the real pages is the parser's
# test, and two independent re-readings of the cached pages agreed with it.
# Dates on the pages are read day first (07/05/2025 is 7 May). Where the
# parser cannot be sure what it read, the check is reported as "not tested",
# never as agreeing. A page carries a test only if something confirms whose
# page it is (the title and signature date in its source, or the listing row
# that names it) and its deposit table was found under its heading and read
# in full; a listing row carries tests 3 and 4 only if its title and
# signature date confirm it.
#   WHOSE TITLE IS IT. A title is this instrument's only if it names the same
#   kind of instrument (a supplementary or amending instrument, an addendum,
#   an instrument of extension is not its parent; "Protocol 2" is not
#   "Protocol 1"; kind words are read by their stem and a number is a number
#   however it is written) and the signature date is the one on file. Without
#   a date the words must be the same, and even then the title confirms
#   nothing where the listing shows it on a second row signed another day (an
#   agreement and a later agreement of the same name). A title on file of
#   fewer than three words is never read as a short form. Of two rows that
#   carry one instrument's title, the closer one is its row; a row or a page
#   reached through an id on file is not the instrument's when another row
#   carries the closer title.
#   WHOSE PAGE IS IT. A saved page must say the id its file is named after
#   (the feed link in its source); one that names another id is not read. A
#   listing row vouches for the page it names only when nothing on the page
#   speaks against the instrument: a page whose own source gives another
#   title, another kind of instrument or another signing day is not used.
# A table with no record agrees with "no record" only where its header row
# was recognised.
# The inventory (pilot_listing_inventory.csv) also names, for a row that is no
# instrument's own, the instruments on file whose whole title its title
# carries (column title_contains_title_of): relatives, for HP's lineage work.
# =============================================================================

suppressMessages({
  library(dplyr)
  library(xml2)
  library(rvest)
})
if (!isTRUE(l10n_info()[["UTF-8"]]))
  invisible(suppressWarnings(try(Sys.setlocale("LC_CTYPE", "C.UTF-8"), silent = TRUE)))

# --- configuration -----------------------------------------------------------------
env_or <- function(k, default) { v <- Sys.getenv(k, ""); if (nzchar(v)) v else default }
BASE <- "https://agreement.asean.org"
HOST <- "agreement.asean.org"
UA_TOKEN <- "asean-ratification-research-pilot"
UA <- paste0(UA_TOKEN, "/0.5 (academic research; at most one request every 2 s)")
MIN_GAP <- 2            # seconds between two requests, counted from the previous answer
MAX_REQUESTS <- 80      # hard cap for one run, redirect hops included
TIMEOUT <- 40           # seconds
MAX_CRAWL_DELAY <- 120  # a longer Crawl-delay stops the run instead
MAX_HOPS <- 3           # same-host redirects followed per page
COOL_OFF <- 3600        # seconds without a new online run after a refusal
# the directories can be redirected (tests/test_r10_pilot.R does so, so that a
# test never writes into data/portal or output/review)
PORTAL_DIR <- env_or("R10_PORTAL_DIR", "data/portal")
REVIEW_DIR <- env_or("R10_REVIEW_DIR", "output/review")
XW_PATH <- env_or("R10_CROSSWALK", "data/crosswalk/portal_crosswalk.csv")
BK_PATH <- env_or("R10_BACKLOG", "data/hp_inputs/dyad_backlog.csv")
FINAL_PATH <- env_or("R10_FINAL", "data/ratification_final.rds")
JOINT_PATH <- env_or("R10_JOINT", "data/hp_inputs/joint_instruments.csv")
RAW <- file.path(PORTAL_DIR, "raw")
REJECTED <- file.path(RAW, "_rejected")
HOLD_FILE <- file.path(PORTAL_DIR, "HOLD.txt")
# the repository's own hold: it binds the network whatever R10_PORTAL_DIR says
# (the repository is where this script lies, not where it is started from)
script_dir <- function() {
  # where this file lies. (1) When it is being sourced (the tests do so; so
  # does `Rscript -e 'source(...)'`): the file being sourced. (2) When it is
  # run: the file named to Rscript (--file=) or to R (-f), under whatever
  # name; Rscript writes a space in a path as "~+~". (3) Else the working
  # directory.
  # (Started through standard input, sys.source(), eval(parse()) or a
  # connection, the script cannot know where its file lies: it then takes the
  # working directory, and a hold in another copy of the repository is not
  # seen. `--paths` shows what it took.)
  for (fr in rev(sys.frames())) {
    of <- tryCatch(get0("ofile", envir = fr, inherits = FALSE), error = function(e) NULL)
    if (is.character(of) && length(of) == 1 && !is.na(of) && nzchar(of)) {
      # source(chdir = TRUE) has already moved into the file's folder, and a relative name no longer resolves
      if (!file.exists(of) && file.exists(basename(of))) return(normalizePath(getwd(), mustWork = FALSE))
      return(dirname(normalizePath(of, mustWork = FALSE)))
    }
  }
  a <- commandArgs(FALSE)
  f <- sub("^--file=", "", a[grepl("^--file=", a)])
  if (!length(f)) { i <- which(a == "-f"); if (length(i) && length(a) > i[1]) f <- a[i[1] + 1] }
  if (length(f)) return(dirname(normalizePath(gsub("~+~", " ", f[1], fixed = TRUE), mustWork = FALSE)))
  getwd()
}
REPO_DIR <- script_dir()
REPO_HOLD <- file.path(REPO_DIR, "data", "portal", "HOLD.txt")
# the periods during which the portal was reported compromised (kept after a hold is lifted)
WINDOWS_FILE <- file.path(PORTAL_DIR, "suspect_windows.csv")
# the repository's own record of such periods: it counts whatever R10_PORTAL_DIR says
REPO_WINDOWS <- file.path(REPO_DIR, "data", "portal", "suspect_windows.csv")
PROV_FILE <- file.path(RAW, "_provenance.csv")
FETCH_LOG <- file.path(RAW, "_fetch_log.csv")
# one online run at a time: a directory that exists while a run is under way
# (creating a directory either succeeds or fails, so two runs cannot both take it)
lock_dir <- function() file.path(RAW, "_online.lock")
LOCK_MAX <- MAX_REQUESTS * (TIMEOUT + MAX_CRAWL_DELAY)   # seconds: no run can last longer, so an older lock was left behind
STATUS_FILE <- file.path(REVIEW_DIR, "r10_pilot_status.txt")
LOG_FILE <- file.path(REVIEW_DIR, "r10_pilot_log.txt")
result_files <- function() c(file.path(PORTAL_DIR, c("pilot_instruments.csv", "pilot_deposits.csv", "pilot_listing_inventory.csv")),
                             file.path(REVIEW_DIR, c("r10_pilot_checks.csv", "r10_pilot_mismatch.csv")))
# R10_PILOT_SOURCE_ONLY=1: define everything, run nothing (used by the tests)
SOURCE_ONLY <- identical(Sys.getenv("R10_PILOT_SOURCE_ONLY"), "1")

NBSP <- rawToChar(as.raw(c(0xC2, 0xA0))); Encoding(NBSP) <- "UTF-8"
num_id <- function(x) suppressWarnings(as.numeric(x))
ascii_text <- function(b) {
  # raw bytes as plain ASCII text (anything else becomes "?"), safe for regexes
  b <- b[b != as.raw(0)]
  b[b > as.raw(0x7e)] <- as.raw(0x3f)
  rawToChar(b)
}
# Every file this script reads is a LOCAL file. R's readers (read.csv,
# readLines, readRDS, xml2::read_html) take an address as readily as a path
# and would fetch it themselves, past the hold, the gate, the log and the
# User-Agent. So nothing that looks like an address is ever handed to them:
# pages are parsed from bytes read off the disk, and a path that carries a
# scheme stops the script.
is_address <- function(p) is.character(p) && length(p) == 1 && !is.na(p) &&
  grepl("^[[:space:]]*([A-Za-z][A-Za-z0-9+.-]*://|(https?|ftps?|file|data|mailto):)", p)
must_be_local <- function(p) {
  if (is_address(p)) stop(sprintf("'%s' is an address, not a file on this machine: this script reads local files only (only `--online` asks anything of a site)", p), call. = FALSE)
  invisible(p)
}
read_lines <- function(p, ...) { must_be_local(p); readLines(p, ...) }
read_chr <- function(p) read.csv(must_be_local(p), colClasses = "character", na.strings = "",
                                 stringsAsFactors = FALSE, encoding = "UTF-8")
clean_txt <- function(x) {
  x <- gsub(NBSP, " ", x, fixed = TRUE)
  trimws(gsub("[[:space:]]+", " ", x))
}
safe_text <- function(x) {
  # text that came from the network (a header, an error message) before it is
  # written to a log or a status line: bytes that are not valid UTF-8 are
  # written as <xx>, control characters as a space. A log that holds invalid
  # bytes cannot be read back.
  if (is.null(x)) return(NA_character_)
  x <- as.character(x)
  ok <- !is.na(x)
  if (any(ok)) {
    y <- iconv(x[ok], "UTF-8", "UTF-8", sub = "byte")
    y[is.na(y)] <- "(unreadable text)"
    x[ok] <- gsub("[[:cntrl:]]+", " ", y)
  }
  x
}
nap <- function(seconds) Sys.sleep(seconds)   # the one place the script waits (the tests replace it to see the wait asked for)
proxy_refusal <- function(msg) {
  # only a 403 or 407 on the proxy's CONNECT is this environment refusing the
  # host: the site was then never contacted. Any other failure, a proxy's
  # 502/503/504 included, may have reached the site
  !is.null(msg) && !is.na(msg) && grepl("CONNECT tunnel failed, response 40[37]|code 40[37] from proxy", msg, ignore.case = TRUE)
}
now_utc <- function() format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
today_utc <- function() as.Date(format(Sys.time(), "%Y-%m-%d", tz = "UTC"))
strict_date <- function(x) {
  # a date is accepted only as YYYY-MM-DD (the script's own time stamps start
  # that way), not before 2000 and not after tomorrow; anything else is NA.
  # R's default date reading is NOT used: it turns 30/11/2026 into the year 30.
  x <- trimws(as.character(x))
  ok <- !is.na(x) & grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}(T[0-9]{2}:[0-9]{2}:[0-9]{2}Z)?$", x)
  out <- rep(as.Date(NA), length(x))
  if (any(ok)) out[ok] <- as.Date(substr(x[ok], 1, 10), format = "%Y-%m-%d")
  out[!is.na(out) & (out < as.Date("2000-01-01") | out > today_utc() + 1)] <- as.Date(NA)
  out
}
strict_day <- function(x) {
  # a calendar day written YYYY-MM-DD, of any year (signing dates go back to 1967); anything else is NA
  x <- trimws(as.character(x))
  ok <- !is.na(x) & grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}$", x)
  out <- rep(as.Date(NA), length(x))
  if (any(ok)) out[ok] <- as.Date(x[ok], format = "%Y-%m-%d")
  out
}
finish <- function(code) {
  net$done <- TRUE             # an ending the script decided: whatever had to be marked on the log has been
  release_lock()
  if (SOURCE_ONLY) stop(structure(class = c("r10_exit", "error", "condition"),
                                  list(message = paste("exit", code), call = NULL, code = code)))
  quit(save = "no", status = code)
}

# --- status and log ------------------------------------------------------------------
# The status file holds the current state in one line (00d reads it). The log
# keeps every state reported, so a later run never erases an earlier record.
log_messages <- function() {
  if (!file.exists(LOG_FILE)) return(character(0))
  sub("^[^ ]+  ", "", read_lines(LOG_FILE, warn = FALSE, encoding = "UTF-8"))
}
log_line <- function(msg, stamp = now_utc()) {
  dir.create(REVIEW_DIR, showWarnings = FALSE, recursive = TRUE)
  msg <- safe_text(msg)
  lm <- log_messages()
  if (length(lm) && identical(lm[length(lm)], msg)) return(invisible())  # same state: no new line
  cat(sprintf("%s  %s\n", stamp, msg), file = LOG_FILE, append = TRUE)
}
seed_log <- function() {
  # first run of this version: carry the existing status line into the log
  if (!file.exists(LOG_FILE) && file.exists(STATUS_FILE)) {
    cur <- read_lines(STATUS_FILE, warn = FALSE, encoding = "UTF-8")
    if (length(cur) && nzchar(cur[1])) log_line(cur[1], stamp = "(before-this-log)")
  }
}
set_status <- function(msg) {
  msg <- safe_text(msg)
  seed_log()
  log_line(msg)
  cat(msg, "\n")
  dir.create(REVIEW_DIR, showWarnings = FALSE, recursive = TRUE)
  writeLines(msg, STATUS_FILE)
}
earlier_record <- function() {
  # the last state on record that says something about the portal itself
  lm <- log_messages()
  lm <- lm[!grepl("^(HOLD|NOT RUN|ERROR|WAIT)", lm)]
  if (!length(lm)) return("")
  x <- lm[length(lm)]
  # the first sentence is the record; the rest is advice a later state supersedes
  x <- sub("^(.*?[.)])\\s+(Pilot not run|Fallback|Save the pages|Not followed|Nothing was).*$", "\\1", x, perl = TRUE)
  paste0(" Earlier record: ", x)
}
drop_results <- function() {
  # results of an earlier run must not outlive the pages they came from
  f <- result_files(); f <- f[file.exists(f)]
  if (!length(f)) return("")
  file.remove(f)
  sprintf(" The result files of an earlier run were removed (%s).", paste(basename(f), collapse = ", "))
}

# --- the hold ---------------------------------------------------------------------------
read_hold <- function(path = HOLD_FILE) {
  if (!file.exists(path)) return(NULL)
  ln <- read_lines(path, warn = FALSE, encoding = "UTF-8")
  kv <- function(k) {
    h <- grep(sprintf("^\\s*%s\\s*:", k), ln, value = TRUE, ignore.case = TRUE)
    if (length(h)) trimws(sub("^[^:]*:", "", h[1])) else NA_character_
  }
  # two dates, two jobs: `reported_on` is the day the problem was reported
  # (a record); `refuse_pages_from` is the first day whose pages are refused
  # (it may be moved back if the trouble proves older). `since` is read as
  # the latter where an older file has only that. The date must be YYYY-MM-DD
  # and not in the future; an unreadable date lets nothing through
  from_txt <- kv("refuse_pages_from")
  if (is.na(from_txt)) from_txt <- kv("since")
  list(since = strict_date(from_txt), since_text = from_txt, reported_on = kv("reported_on"),
       reason = kv("reason"), reported_by = kv("reported_by"))
}
hold_words <- function(hold) sprintf("HOLD, pages refused from %s (%s): %s",
  ifelse(is.na(hold$since), sprintf("an unreadable date ('%s'; it must be YYYY-MM-DD and not in the future)", hold$since_text),
         as.character(hold$since)),
  paste0("reported", ifelse(is.na(hold$reported_on), "", paste0(" ", hold$reported_on)),
         ifelse(is.na(hold$reported_by), "", paste0(" by ", hold$reported_by))),
  ifelse(is.na(hold$reason), "", hold$reason))
network_hold <- function() any(file.exists(unique(c(HOLD_FILE, REPO_HOLD))))

# --- periods when the portal was reported compromised ---------------------------------------
# data/portal/suspect_windows.csv keeps each such period once its hold is
# lifted: refuse_from (the first day refused), refuse_until (the first day
# accepted again) and lifted_at_utc (the moment the hold was lifted, used for
# the script's own fetches, whose time is known to the second). A page
# captured inside a period is never read; and while a period is on file, a
# page without a capture date is not read either, since it may come from it.
input_problem <- function(file, why) stop(structure(class = c("r10_input", "error", "condition"),
                                                    list(message = why, call = NULL, file = file)))
as_instant <- function(x) suppressWarnings(as.POSIXct(x, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"))
read_windows1 <- function(path) {
  if (!file.exists(path)) return(NULL)
  w <- tryCatch(read_chr(path), error = function(e) NULL)
  if (is.null(w) || !all(c("refuse_from", "refuse_until") %in% names(w)))
    input_problem(path, "it must be a CSV file with the columns refuse_from and refuse_until")
  if (!nrow(w)) return(NULL)
  from <- strict_date(w$refuse_from)
  if (any(is.na(from))) input_problem(path, "a refuse_from date is missing or is not YYYY-MM-DD")
  until <- strict_date(w$refuse_until)
  if (any(is.na(until) & !is.na(w$refuse_until))) input_problem(path, "a refuse_until date is not YYYY-MM-DD")
  lifted <- as_instant(if ("lifted_at_utc" %in% names(w)) w$lifted_at_utc else rep(NA_character_, nrow(w)))
  # no moment on record: the script's own fetches count from the end of the first accepted day
  gap <- is.na(lifted) & !is.na(until)
  if (any(gap)) lifted[gap] <- as.POSIXct(paste(as.character(until[gap] + 1), "00:00:00"), tz = "UTC")
  data.frame(from = from, until = until, lifted_at = lifted, stringsAsFactors = FALSE)
}
read_windows <- function() {
  # the periods on file in the working folder and in the repository itself
  w <- do.call(rbind, lapply(unique(c(WINDOWS_FILE, REPO_WINDOWS)), read_windows1))
  if (is.null(w) || !nrow(w)) NULL else unique(w)
}
window_reason <- function(date_txt, instant_txt, problem, windows) {
  # NA = the page may be read; otherwise why it is refused
  if (is.null(windows)) return(NA_character_)
  d <- strict_date(date_txt)
  if (is.na(d)) return(paste0(if (is.na(problem)) "no capture date on record" else problem,
                              "; a page without a capture date is not read while a period of reported compromise is on file"))
  inst <- as_instant(instant_txt)
  # A page the script fetched itself (the file is still the file that was
  # fetched) is judged by that fetch alone, at both ends of a period: its day
  # (the latest calendar day it could have been anywhere, UTC+14) against the
  # period's first day, its moment against the moment the hold was lifted. A
  # provenance row for the same file adds nothing to that.
  d_fetch <- if (is.na(inst)) as.Date(NA) else as.Date(format(inst + 14 * 3600, "%Y-%m-%d", tz = "UTC"))
  for (i in seq_len(nrow(windows))) {
    w <- windows[i, ]
    # a hand-saved page has only a day, and the day the hold was lifted is
    # refused with the rest (nothing says at what hour of that day the page
    # was saved)
    inside <- if (!is.na(inst)) d_fetch >= w$from && (is.na(w$lifted_at) || inst < w$lifted_at)
              else d >= w$from && (is.na(w$until) || d <= w$until)
    if (inside) return(sprintf("%s, inside the period from %s to %s when the portal was reported compromised%s",
                               if (!is.na(inst)) sprintf("fetched by the script at %s (a day counted as %s, the latest it could have been anywhere)", instant_txt, as.character(d_fetch))
                               else paste("captured", date_txt), as.character(w$from),
                               if (is.na(w$until)) "(not yet closed)" else as.character(w$until),
                               if (is.na(inst) && !is.na(w$until) && d == w$until) " (the day the hold was lifted: no time of day is on record for a hand-saved page)" else ""))
  }
  NA_character_
}

# --- provenance of saved pages -------------------------------------------------------------
# A file's time stamp does not survive an upload through git, so a hand-saved
# page gets its capture date from data/portal/raw/_provenance.csv:
#   file, captured_on (YYYY-MM-DD: the day the portal served the page; for an
#   archived copy, the day of the archive's snapshot), source, saved_by, note
PROV_COLS <- c("file", "captured_on", "source", "saved_by", "note")
split_csv_line <- function(l, n = 5) {
  # split on commas outside double quotes; after n - 1 splits the rest is the
  # last field (a note may hold commas)
  ch <- strsplit(l, "", fixed = TRUE)[[1]]
  out <- character(0); cur <- ""; inq <- FALSE
  for (c1 in ch) {
    if (c1 == "\"") { inq <- !inq; next }
    if (c1 == "," && !inq && length(out) < n - 1) { out <- c(out, cur); cur <- ""; next }
    cur <- paste0(cur, c1)
  }
  out <- c(out, cur)
  trimws(c(out, rep("", max(0, n - length(out))))[seq_len(n)])
}
empty_df <- function(cols) as.data.frame(setNames(replicate(length(cols), character(0), simplify = FALSE), cols),
                                         stringsAsFactors = FALSE)
read_prov <- function() {
  if (!file.exists(PROV_FILE)) return(empty_df(PROV_COLS))
  ln <- read_lines(PROV_FILE, warn = FALSE, encoding = "UTF-8")
  ln <- sub("^\xef\xbb\xbf", "", ln, useBytes = TRUE)           # a byte-order mark from a spreadsheet program
  ln <- ln[nzchar(trimws(ln))]
  if (!length(ln)) return(empty_df(PROV_COLS))
  hdr <- tolower(split_csv_line(ln[1]))
  if (!identical(hdr, PROV_COLS))
    input_problem(PROV_FILE, sprintf("its first line must be exactly '%s' (found '%s')", paste(PROV_COLS, collapse = ","), ln[1]))
  if (length(ln) == 1) return(empty_df(PROV_COLS))
  p <- as.data.frame(do.call(rbind, lapply(ln[-1], split_csv_line)), stringsAsFactors = FALSE)
  names(p) <- PROV_COLS
  p[p == ""] <- NA_character_
  p
}
FETCH_COLS <- c("url", "file", "fetch_time_utc", "http_status", "outcome", "ended_run", "content_type", "bytes", "md5", "user_agent")
read_fetch_log <- function() {
  # The log is the record of every request and the source of the capture
  # dates, of the gap across runs and of the one-hour wait. A file that
  # cannot be read, or that has lost its header line, is NOT filled in with
  # blanks (the next line written would then replace the whole history): the
  # run stops and says so. Columns added by later versions (user_agent) may
  # be missing from an older log.
  if (!file.exists(FETCH_LOG)) return(empty_df(FETCH_COLS))
  restore <- "the file is not rewritten; restore it from the repository"
  # the script never leaves an empty log, nor one whose last line is cut: either is damage
  n_bytes <- file.size(FETCH_LOG)
  if (is.na(n_bytes) || n_bytes == 0) input_problem(FETCH_LOG, paste0("it is empty (", restore, ")"))
  con <- file(must_be_local(FETCH_LOG), "rb"); on.exit(close(con), add = TRUE)
  seek(con, n_bytes - 1); last_byte <- readBin(con, "raw", 1)
  if (!identical(last_byte, as.raw(0x0a)))
    input_problem(FETCH_LOG, paste0("its last line is cut off (the file does not end with a line break; ", restore, ")"))
  fl <- tryCatch(read_chr(FETCH_LOG), error = function(e) NULL, warning = function(w) NULL)
  if (!is.null(fl)) names(fl) <- sub("^(\ufeff|X\\.U\\.FEFF\\.)", "", names(fl))   # a byte-order mark from a spreadsheet program
  need <- c("url", "file", "fetch_time_utc", "http_status", "outcome", "ended_run")
  if (is.null(fl) || !all(need %in% names(fl)))
    input_problem(FETCH_LOG, sprintf("its first line must name the columns %s (the header line is missing or damaged, or a line is cut; %s)",
                                     paste(need, collapse = ", "), restore))
  for (cc in FETCH_COLS) if (!cc %in% names(fl)) fl[[cc]] <- rep(NA_character_, nrow(fl))
  fl[FETCH_COLS]
}
write_fetch_log <- function(fl) {
  # The whole log is written to a file beside it and put in its place by a
  # rename: a process stopped in mid-write leaves the old log, never a cut
  # one. If the new file cannot be written in full (a full disk), the script
  # stops: no further request is made that could not be recorded.
  dir.create(RAW, showWarnings = FALSE, recursive = TRUE)
  tmp <- paste0(FETCH_LOG, ".new.", Sys.getpid())
  ok <- tryCatch({
    write.csv(fl, tmp, row.names = FALSE, na = "")
    back <- read.csv(tmp, colClasses = "character", na.strings = "", stringsAsFactors = FALSE)
    nrow(back) == nrow(fl) && isTRUE(file.rename(tmp, FETCH_LOG))
  }, error = function(e) FALSE, warning = function(w) FALSE)
  if (!isTRUE(ok)) {
    unlink(tmp)
    stop(sprintf("the fetch log (%s) could not be written in full (is the disk full?); the run stops here", FETCH_LOG), call. = FALSE)
  }
  invisible()
}
capture_info <- function(files) {
  # one row per file: the capture date on record and, where there is none
  # that can be relied on, why. Every record of a file counts (rows of the
  # provenance file and the script's own successful fetches); the LATEST date
  # is the capture date, and one record without a readable date makes the
  # page undated. A fetch record counts only while the file is still the file
  # that was fetched (same md5). A fetch time is turned into the latest
  # calendar day it could have been anywhere (UTC+14), so that a fetch on the
  # eve of a hold, UTC, does not pass for "before the hold" in South-East Asia.
  out_cols <- c("file", "capture_time", "capture_date", "capture_instant", "capture_problem")
  if (!length(files)) { read_prov(); return(empty_df(out_cols)) }
  fl <- read_fetch_log(); pv <- read_prov()
  rows <- lapply(files, function(path) {
    f <- basename(path)
    pr <- pv[!is.na(pv$file) & pv$file == f, , drop = FALSE]
    fr <- fl[!is.na(fl$file) & fl$file == f & fl$outcome %in% "saved", , drop = FALSE]
    md5 <- if (file.exists(path)) unname(tools::md5sum(path)) else NA_character_
    stale <- nrow(fr) > 0 && !any(fr$md5 %in% md5)
    fr <- fr[fr$md5 %in% md5, , drop = FALSE]
    t <- suppressWarnings(as.POSIXct(fr$fetch_time_utc, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"))
    d <- c(strict_date(pr$captured_on), as.Date(format(t + 14 * 3600, "%Y-%m-%d", tz = "UTC")))
    txt <- c(pr$captured_on, fr$fetch_time_utc)
    is_fetch <- c(rep(FALSE, nrow(pr)), rep(TRUE, nrow(fr)))
    why <- if (!length(d)) (if (stale) "the fetch on record was of a different file, and no row of _provenance.csv covers this one"
                            else "no capture date on record")
           else if (any(is.na(d))) "a record of this page has no readable date (it must be YYYY-MM-DD)"
           else NA_character_
    k <- if (is.na(why)) which.max(d) else NA_integer_
    data.frame(file = f, capture_time = if (is.na(why)) txt[k] else NA_character_,
               capture_date = if (is.na(why)) as.character(max(d)) else NA_character_,
               # the moment of capture, where the script fetched the page itself:
               # the latest fetch of this very file, whatever a provenance row adds
               capture_instant = if (is.na(why) && any(is_fetch)) txt[is_fetch][which.max(t)] else NA_character_,
               capture_problem = why, stringsAsFactors = FALSE)
  })
  do.call(rbind, rows)
}

# --- robots.txt -----------------------------------------------------------------------------
parse_robots <- function(raw_or_text, ua_token = UA_TOKEN) {
  # returns the Disallow patterns and the Crawl-delay that apply to this agent.
  # Rules addressed to "*", rules addressed to this agent and rules that
  # precede any User-agent line are ALL applied (stricter than the standard
  # asks); Allow lines are ignored (stricter too). `problem` is set when the
  # file cannot be relied on (not text, or a Crawl-delay that cannot be read).
  problem <- NA_character_
  if (is.raw(raw_or_text)) {
    b <- raw_or_text
    utf16 <- length(b) >= 2 && (identical(b[1:2], as.raw(c(0xFF, 0xFE))) || identical(b[1:2], as.raw(c(0xFE, 0xFF))))
    if (utf16 || any(b == as.raw(0))) problem <- "it is not plain text (UTF-16 or binary)"
    if (length(b) >= 3 && identical(b[1:3], as.raw(c(0xEF, 0xBB, 0xBF)))) b <- b[-(1:3)]
    text <- ascii_text(b)
  } else text <- paste(raw_or_text, collapse = "\n")
  lines <- unlist(strsplit(text, "\r\n|\r|\n"))
  lines <- trimws(sub("#.*$", "", lines))
  lines <- lines[nzchar(lines)]
  KEYS <- c(useragent = "user-agent", disallow = "disallow", disalow = "disallow", dissallow = "disallow",
            dissalow = "disallow", allow = "allow", crawldelay = "crawl-delay", sitemap = "sitemap", host = "host",
            requestrate = "request-rate", visittime = "visit-time")
  # rules before any User-agent line go to a group of their own, read as "*"
  groups <- list(list(agents = "*", disallow = character(0), crawl_delay = NA_real_))
  last_was_ua <- FALSE; n_directives <- 0L
  for (ln in lines) {
    if (grepl(":", ln, fixed = TRUE)) {
      k0 <- sub(":.*$", "", ln); val <- trimws(sub("^[^:]*:", "", ln))
    } else {                                    # "Disallow /private": a missing colon
      k0 <- sub("[[:space:]].*$", "", ln); val <- trimws(sub("^[^[:space:]]+", "", ln))
    }
    key <- unname(KEYS[gsub("[^a-z]", "", tolower(k0))])
    if (is.na(key)) next
    n_directives <- n_directives + 1L
    if (key == "user-agent") {
      if (!last_was_ua) groups[[length(groups) + 1]] <-
          list(agents = character(0), disallow = character(0), crawl_delay = NA_real_)
      groups[[length(groups)]]$agents <- c(groups[[length(groups)]]$agents, tolower(val))
      last_was_ua <- TRUE
    } else if (key %in% c("disallow", "allow", "crawl-delay", "request-rate", "visit-time")) {
      last_was_ua <- FALSE
      g <- length(groups)
      if (key == "disallow") groups[[g]]$disallow <- c(groups[[g]]$disallow, val)
      # not part of the standard, but a site that writes them means them:
      # "Request-rate: 1/30" (one request in 30 seconds) is honoured as a
      # delay; visiting hours are not interpreted, so they stop the run
      if (key == "request-rate") {
        lv <- tolower(val)
        m <- regmatches(lv, regexec("^([0-9]+)\\s*/\\s*([0-9]+)\\s*([smhd]?)\\s*$", lv))[[1]]
        delay <- if (length(m) == 4 && as.numeric(m[2]) > 0)
          as.numeric(m[3]) * unname(c(s = 1, m = 60, h = 3600, d = 86400)[if (nzchar(m[4])) m[4] else "s"]) / as.numeric(m[2]) else NA_real_
        if (!is.finite(delay)) problem <- sprintf("its Request-rate line cannot be read ('%s')", val)
        else groups[[g]]$crawl_delay <- max(c(groups[[g]]$crawl_delay, delay), na.rm = TRUE)
      }
      if (key == "visit-time") problem <- sprintf("it sets visiting hours ('%s'), which this script does not interpret", val)
      if (key == "crawl-delay") {
        num <- regmatches(val, regexpr("^[0-9]+(\\.[0-9]+)?", val))
        if (!length(num)) problem <- sprintf("its Crawl-delay line cannot be read ('%s')", val)
        else groups[[g]]$crawl_delay <- max(c(groups[[g]]$crawl_delay, as.numeric(num)), na.rm = TRUE)
      }
    }
  }
  tok <- tolower(ua_token)
  hits <- function(a) {                         # a group's agent name against this agent's
    a <- sub("\\*+$", "", a)
    !nzchar(a) || grepl(a, tok, fixed = TRUE) || grepl(tok, a, fixed = TRUE)
  }
  mine <- Filter(function(g) any(vapply(g$agents, hits, logical(1))), groups)
  dis <- unlist(lapply(mine, function(g) g$disallow))
  dis <- unique(dis[!is.na(dis) & nzchar(dis)])
  cd <- suppressWarnings(max(unlist(lapply(mine, function(g) g$crawl_delay)), na.rm = TRUE))
  list(disallow = if (is.null(dis)) character(0) else dis,
       crawl_delay = if (is.finite(cd)) cd else NA_real_, n_groups = length(groups) - 1L,
       n_directives = n_directives, n_lines = length(lines), problem = problem)
}
robots_rx <- function(p) {
  # a robots pattern as an anchored regular expression: * = any run, final $ = end
  if (!grepl("^[/*]", p)) p <- paste0("/", p)
  end <- grepl("\\$$", p); p <- sub("\\$$", "", p)
  star_end <- grepl("\\*$", p)
  parts <- strsplit(p, "*", fixed = TRUE)[[1]]
  esc <- function(s) gsub("([][{}()+?.\\\\^$|])", "\\\\\\1", s)
  rx <- paste(vapply(parts, esc, character(1)), collapse = ".*")
  paste0("^", rx, if (star_end) ".*" else "", if (end) "$" else "")
}
robots_allows <- function(path, rules) {
  if (!length(rules$disallow)) return(TRUE)
  !any(vapply(rules$disallow, function(p) grepl(robots_rx(p), path, perl = TRUE), logical(1)))
}

# --- addresses ------------------------------------------------------------------------------
parse_target <- function(url) {
  # the parts of an absolute address; NULL if it is not a plain one
  if (is.null(url) || is.na(url)) return(NULL)
  m <- regmatches(url, regexec("^([A-Za-z][A-Za-z0-9+.-]*)://([^/?#]*)(.*)$", url))[[1]]
  if (length(m) != 4) return(NULL)
  auth <- m[3]
  if (!grepl("^[A-Za-z0-9.-]+(:[0-9]+)?$", auth)) return(NULL)      # a user name, a password, odd characters
  list(scheme = tolower(m[2]), host = tolower(sub(":[0-9]+$", "", auth)),
       port = if (grepl(":[0-9]+$", auth)) sub("^.*:", "", auth) else "", rest = m[4])
}
same_host <- function(url) {
  p <- parse_target(url)
  !is.null(p) && p$scheme == "https" && identical(p$host, HOST) && p$port %in% c("", "443")
}
canonical <- function(url) {                    # only for an address same_host() accepts
  p <- parse_target(url)
  rest <- sub("#.*$", "", p$rest)               # a fragment is not part of what a server is asked for
  paste0("https://", HOST, if (!nzchar(rest)) "/" else if (startsWith(rest, "/")) rest else paste0("/", rest))
}
url_path <- function(url) { p <- sub("^[A-Za-z]+://[^/?#]*", "", url); if (nzchar(p)) p else "/" }
resolve_url <- function(loc, from) {
  tryCatch({
    if (is.null(loc) || is.na(loc) || !nzchar(trimws(loc))) NA_character_ else xml2::url_absolute(trimws(loc), from)
  }, error = function(e) NA_character_)
}
detail_id_in <- function(url) {
  m <- regmatches(url, regexec("/agreement/detail/([0-9]+)(\\.html?)?/?([?#].*)?$", url))[[1]]
  if (length(m) >= 2) m[2] else NA_character_
}
# The listing. The site root is a shell: its script loads the table of
# instruments from /search/ajax_list_data/<page>.html (read off the root page
# on 2026-12-03), and the pager under the table gives the last page.
listing_url <- function(n) sprintf("%s/search/ajax_list_data/%d.html", BASE, as.integer(n))
listing_file <- function(n) sprintf("listing_page%02d.html", as.integer(n))
listing_page_in <- function(url) {
  m <- regmatches(url, regexec("/search/ajax_list_data/([0-9]+)(\\.html?)?/?([?#].*)?$", url))[[1]]
  if (length(m) >= 2) m[2] else NA_character_
}
MAX_LISTING_PAGES <- 30   # more pages than this on the pager: the run stops and says so
NOTES_PATH <- "/explanatory/show.html"; NOTES_FILE <- "explanatory_notes.html"   # linked from every page's header

# --- polite fetching ---------------------------------------------------------------------------
net <- new.env()
net_reset <- function() {
  net$last <- Sys.time() - 3600; net$n <- 0L; net$gap <- MIN_GAP; net$halt <- NA_character_
  net$rules <- list(disallow = character(0), crawl_delay = NA_real_)
  net$seen <- character(0); net$streak <- 0L; net$rejected <- 0L
  # why the requests ended: "refused" (no answer, a refusal, an answer this
  # script does not interpret) or "content" (the site answered, but with pages
  # that are not the pages asked for)
  net$halt_kind <- NA_character_
  # Requests are sent only inside an online run: `opening` while the run asks
  # for robots.txt, `open` once its opening checks have passed (no hold, no
  # open period of reported compromise, no other run, the wait, robots.txt).
  # Outside a run polite_get() sends nothing, so a direct call of
  # fetch_page() asks nothing of the site.
  net$opening <- FALSE; net$open <- FALSE
  net$by_proxy <- FALSE        # the requests ended on a refusal by this environment's own proxy
  net$pending <- NULL          # a request that was sent and whose answer is not yet on the log
  net$done <- FALSE            # the run ended in a way the script decided (not by an R error or an interrupt)
}
net_reset()
net$lock <- FALSE
take_lock <- function() {
  # TRUE if this run now holds the lock. A lock older than any run can last was left behind and is taken over
  dir.create(RAW, showWarnings = FALSE, recursive = TRUE)
  ld <- lock_dir()
  if (!dir.create(ld, showWarnings = FALSE)) {
    age <- as.numeric(difftime(Sys.time(), file.mtime(ld), units = "secs"))
    if (is.na(age) || age < LOCK_MAX) return(FALSE)
    # an old lock is taken over by RENAMING it aside: of two runs that try, one succeeds
    aside <- paste0(ld, ".left.", Sys.getpid())
    if (!isTRUE(suppressWarnings(file.rename(ld, aside)))) return(FALSE)
    unlink(aside, recursive = TRUE)
    if (!dir.create(ld, showWarnings = FALSE)) return(FALSE)
  }
  net$lock_owner <- paste0("pid: ", Sys.getpid(), "; started: ", format(Sys.time(), "%Y-%m-%dT%H:%M:%OS3Z", tz = "UTC"))
  try(writeLines(net$lock_owner, file.path(ld, "owner.txt")), silent = TRUE)
  net$lock <- TRUE
  TRUE
}
release_lock <- function() {
  # only the run that took the lock gives it back: a lock that was meanwhile taken over by another run is left alone
  if (isTRUE(net$lock)) {
    of <- file.path(lock_dir(), "owner.txt")
    mine <- tryCatch(file.exists(of) && identical(readLines(of, warn = FALSE)[1], net$lock_owner), error = function(e) FALSE)
    if (isTRUE(mine)) unlink(lock_dir(), recursive = TRUE)
    net$lock <- FALSE
  }
  invisible()
}
http_get <- function(url, getter = NULL) {
  # one request, redirects NOT followed here (each hop is a request of its
  # own). The hold is checked HERE, on every request: nothing above this
  # function can send a request past it. So is the rule that requests are
  # sent only inside an online run (see net_reset): called at any other time,
  # by whatever function or by hand, this function sends nothing.
  if (network_hold()) return(list(ok = FALSE, hold = TRUE, error = "a hold is in force: no request is made"))
  if (!isTRUE(net$open) && !isTRUE(net$opening))
    return(list(ok = FALSE, skipped = TRUE,
                error = "not requested: no online run is open (only `Rscript r10_portal_pilot.R --online` sends requests, behind its checks)"))
  if (is.null(getter)) getter <- httr::GET
  r <- tryCatch(getter(url, httr::user_agent(UA), httr::timeout(TIMEOUT),
                       httr::config(followlocation = 0L)),
                error = function(e) e)
  if (inherits(r, "error")) return(list(ok = FALSE, error = gsub("\\s+", " ", safe_text(conditionMessage(r)))))
  h <- httr::headers(r)
  list(ok = TRUE, status = httr::status_code(r),
       content_type = if (is.null(h[["content-type"]])) NA_character_ else h[["content-type"]],
       location = if (is.null(h[["location"]])) NA_character_ else h[["location"]],
       body = httr::content(r, "raw"))
}
log_fetch <- function(url, file, status, outcome, content_type = NA, bytes = NA, md5 = NA, ended_run = FALSE, sent = TRUE) {
  # one line per request (and per address that robots.txt kept from being
  # requested: sent = FALSE). user_agent is what the request carried
  fl <- read_fetch_log()
  fl <- rbind(fl, data.frame(url = safe_text(url), file = safe_text(file), fetch_time_utc = now_utc(),
                             http_status = as.character(status), outcome = safe_text(outcome),
                             ended_run = if (ended_run) "yes" else NA_character_,
                             content_type = safe_text(content_type), bytes = as.character(bytes),
                             md5 = as.character(md5), user_agent = if (sent) UA else NA_character_,
                             stringsAsFactors = FALSE))
  write_fetch_log(fl)
  if (sent) net$pending <- NULL            # the request just answered now stands on the log
}
polite_get <- function(url) {
  # nothing under a hold, nothing after a halt, no address twice in a run,
  # never sooner than net$gap seconds after the previous answer
  skip <- function(why) list(ok = FALSE, error = paste("not requested:", why), skipped = TRUE)
  if (file.exists(HOLD_FILE)) { net$halt <- "a hold is in force"; return(skip(net$halt)) }
  if (!isTRUE(net$open) && !isTRUE(net$opening))
    return(skip("no online run is open (only `Rscript r10_portal_pilot.R --online` sends requests, behind its checks: hold, wait, robots.txt, gap)"))
  if (!is.na(net$halt)) return(skip(net$halt))
  if (url %in% net$seen) return(skip("this address was already requested in this run"))
  if (net$n >= MAX_REQUESTS) { net$halt <- "the request cap of this run was reached"; net$halt_kind <- "content"; return(skip(net$halt)) }
  wait <- net$gap - as.numeric(difftime(Sys.time(), net$last, units = "secs"))
  if (wait > 0) nap(wait)
  net$n <- net$n + 1L; net$seen <- c(net$seen, url)
  r <- http_get(url)
  net$last <- Sys.time()
  if (isTRUE(r$hold)) { net$n <- net$n - 1L; net$halt <- "a hold is in force"; return(skip(net$halt)) }
  # the request went out: until its line is on the log it is kept here, so
  # that a run left by an error or an interrupt can still record it
  net$pending <- list(url = url, status = if (isTRUE(r$ok) && length(r$status) == 1) r$status else NA)
  # Text that came with the answer is cleaned HERE, once, before anything is
  # built from it (a halt, a log line, a status): bytes that are not valid
  # UTF-8 would make the logs unreadable. A Location that is not valid text
  # is never followed.
  if (!is.null(r$location)) {
    r$location_unreadable <- !is.na(r$location) && !validUTF8(r$location)
    r$location <- safe_text(r$location)
  }
  if (!is.null(r$content_type)) r$content_type <- safe_text(r$content_type)
  if (!is.null(r$error)) r$error <- safe_text(r$error)
  r
}
redirect_target <- function(r, from) if (isTRUE(r$location_unreadable)) NA_character_ else resolve_url(r$location, from)
REDIRECTS <- c(301, 302, 303, 307, 308)
html_doc <- function(x) {
  # a parsed document, or NULL when there is nothing to parse (an empty or
  # blank file gives a document without a root, on which every query fails).
  # The portal's pages are UTF-8 and declare no character set, so the
  # encoding is stated here: left to itself the HTML reader takes such a page
  # for Latin-1 and turns one apostrophe (U+2019) into three wrong
  # characters. Bytes that are not valid UTF-8 (a hand-saved page in another
  # encoding) are left to the reader's own detection.
  # ONLY BYTES ARE PARSED: a raw vector, or the bytes of an existing local
  # file. Anything else gives NULL, an address above all: handed an address,
  # the HTML reader would fetch it itself, past every rule of this script.
  bytes <- if (is.raw(x)) x
           else if (is.character(x) && length(x) == 1 && !is.na(x) && !is_address(x) && file.exists(x) && !dir.exists(x))
             tryCatch(readBin(x, "raw", file.size(x)), error = function(e) NULL)
           else NULL
  if (is.null(bytes) || !length(bytes)) return(NULL)
  enc <- if (!validUTF8(rawToChar(bytes[bytes != as.raw(0)]))) "" else "UTF-8"
  doc <- tryCatch(read_html(bytes, encoding = enc), error = function(e) NULL)
  if (is.null(doc)) return(NULL)
  ok <- tryCatch(length(xml_find_all(doc, "//*")) > 0, error = function(e) FALSE)
  if (isTRUE(ok)) doc else NULL
}
UPPER <- "ABCDEFGHIJKLMNOPQRSTUVWXYZ"; LOWER <- "abcdefghijklmnopqrstuvwxyz"
# the heading of the deposit table, wherever it sits: any short piece of text
# that says "Instruments of Ratification" (plural: a row's own label,
# "Instrument of Ratification", is not the heading)
HEADING_XPATH <- sprintf("//*[not(self::script) and not(self::style) and not(self::html) and not(self::body) and not(self::head) and not(self::title) and not(self::table) and not(self::tbody) and not(self::thead) and not(.//table) and string-length(normalize-space(.)) < 90 and contains(translate(normalize-space(.), '%s', '%s'), 'instruments of ratification')]", UPPER, LOWER)
pager_of <- function(doc) {
  # the portal's pager under a listing page: the page shown ("active") and the
  # last page it links to. NA where the page carries no pager.
  li <- html_elements(doc, xpath = "//*[contains(concat(' ', normalize-space(@class), ' '), ' pagination ')]//li")
  if (!length(li)) return(list(active = NA_integer_, last = NA_integer_))
  cls <- html_attr(li, "class"); cls[is.na(cls)] <- ""
  act <- suppressWarnings(as.integer(txt(li[grepl("\\bactive\\b", cls)])))
  act <- act[!is.na(act)]
  hr <- html_attr(html_elements(li, xpath = ".//a[@href]"), "href")
  m <- regmatches(hr, regexec("/(?:home/index|search/ajax_list_data)/([0-9]+)(?:\\.html?)?/?(?:[?#].*)?$", hr, perl = TRUE))
  nums <- suppressWarnings(as.integer(vapply(m, function(x) if (length(x) == 2) x[2] else NA_character_, character(1))))
  nums <- c(nums[!is.na(nums)], act)
  list(active = if (length(act) == 1) act else NA_integer_, last = if (length(nums)) max(nums) else NA_integer_)
}
own_feed_ids <- function(doc) {
  # the id(s) a detail page gives itself: its source carries a feed link,
  # /feed/detail/<id>.html, in visible or in commented-out markup
  hrefs <- html_attr(html_elements(doc, xpath = "//*[@href]"), "href")
  hidden <- unlist(lapply(commented_markup(doc), function(d) html_attr(html_elements(d, xpath = "//*[@href]"), "href")))
  feed <- c(hrefs, hidden); feed <- feed[!is.na(feed) & grepl("/feed/detail/[0-9]+", feed)]
  unique(sub("^.*/feed/detail/([0-9]+).*$", "\\1", feed))
}
looks_like <- function(kind, body, content_type, expect_id = NA_character_) {
  # Is the answer the page that was asked for? A block, an error or another
  # page served with HTTP 200 must not be cached under the expected name.
  # NA = it is; otherwise the reason it is not. Each kind of page must SAY
  # which page it is, in the way the portal's pages do:
  #   a listing page  through its pager: exactly one page marked, and it is
  #                   the page asked for (expect_id = the page number);
  #   a detail page   through the feed link in its source, which carries the
  #                   page's own id (expect_id = the id in the address);
  #   the notes       through its title.
  if (!is.na(content_type) && !grepl("html", content_type, ignore.case = TRUE))
    return(sprintf("content type is %s, not HTML", content_type))
  if (length(body) < 200) return("the body is shorter than 200 bytes")
  doc <- html_doc(body)
  if (is.null(doc)) return("the body does not parse as HTML")
  hrefs <- html_attr(html_elements(doc, xpath = "//*[@href]"), "href")
  titles <- txt(html_elements(doc, xpath = "//title"))
  if (kind == "listing") {
    if (!any(grepl("/agreement/detail/[0-9]+", hrefs))) return("no link to a detail page: not a listing page")
    shown <- pager_of(doc)$active
    if (is.na(shown)) return("no pager, or a pager that marks more than one page: the page does not say which page of the listing it is")
    if (!is.na(expect_id) && !identical(as.integer(expect_id), shown))
      return(sprintf("its pager marks page %d, not the page asked for (%s)", shown, expect_id))
  }
  # a detail page and the notes are whole documents: one that does not end
  # with its closing tag was cut off on the way (a listing page is a piece of
  # markup without that tag; its pager stands at its end and is asked for above)
  if (kind %in% c("detail", "notes")) {
    end <- tolower(ascii_text(body[seq(max(1L, length(body) - 299L), length(body))]))
    if (!grepl("</html>", end, fixed = TRUE)) return("the page does not end with its closing tag: it was cut off")
  }
  if (kind == "detail") {
    if (length(html_elements(doc, xpath = HEADING_XPATH)) == 0 && !any(grepl("^document detail", titles, ignore.case = TRUE)))
      return("neither the 'Instruments of Ratification' heading nor the title of a detail page: not a detail page")
    own <- own_feed_ids(doc)
    if (!length(own)) return("the page does not carry its own id (a detail page's source holds a feed link with it)")
    if (length(own) > 1)
      return(sprintf("its source names more than one detail id (%s): the page does not say which page it is", paste(own, collapse = ", ")))
    if (!is.na(expect_id) && !identical(own, as.character(expect_id)))
      return(sprintf("its own feed link names detail %s, not the page asked for (%s)", paste(own, collapse = ", "), expect_id))
  }
  if (kind == "notes") {
    if (!any(grepl("explanatory", titles, ignore.case = TRUE))) return("its title is not that of the explanatory notes")
    # the notes explain the listing's columns; a block or an error page under
    # their title does not, and a detail or listing page is another page
    body_txt <- tolower(clean_txt(xml_text(xml_find_first(doc, "//body"))))
    if (is.na(body_txt) || !grepl("legal instrument", body_txt, fixed = TRUE) || !grepl("ratification", body_txt, fixed = TRUE) ||
        !grepl("signature", body_txt, fixed = TRUE))
      return("its text is not that of the explanatory notes (they speak of legal instruments, signature and ratification)")
    if (length(own_feed_ids(doc)) || length(html_elements(doc, xpath = HEADING_XPATH)) || any(grepl("/agreement/detail/[0-9]+", hrefs)))
      return("it carries the marks of a detail or a listing page, not of the explanatory notes")
  }
  NA_character_
}
cached_file <- function(file) {
  # the saved copy of this page, whatever the letter case or .htm/.html
  if (!dir.exists(RAW)) return(character(0))
  stem <- tolower(sub("\\.html?$", "", file, ignore.case = TRUE))
  have <- list.files(RAW)
  have <- have[grepl("\\.html?$", have, ignore.case = TRUE) & tolower(sub("\\.html?$", "", have, ignore.case = TRUE)) == stem]
  # a file of no bytes is what a full disk leaves behind, not a page
  have[!is.na(file.size(file.path(RAW, have))) & file.size(file.path(RAW, have)) > 0]
}
known_gone <- function(url) {
  # an address the log records as "not found" is not asked for again
  fl <- read_fetch_log()
  any(fl$url %in% url & fl$http_status %in% c("404", "410"))
}
end_run_mark <- function(why = NA_character_) {
  # The last line of the log is marked when the requests of a run end early:
  # a new online run waits an hour after such a line. The mark says why
  # ("yes: <reason>"), since the line it stands on may itself be a page that
  # was saved (the request cap, a pager that shows too many pages).
  # What starts NO wait: a hold (it bars every request while it stands), and
  # a refusal by this environment's own proxy (the site was never contacted).
  fl <- read_fetch_log()
  if (nrow(fl)) {
    fl$ended_run[nrow(fl)] <- if (is.na(why)) "yes" else paste0("yes: ", substr(safe_text(why), 1, 200))
    write_fetch_log(fl)
  }
}
fetch_page <- function(url, file, kind, hops = 0L, asked = url) {
  before <- net$halt
  out <- fetch_page1(url, file, kind, hops, asked)
  # whether the environment's proxy refused the host is known from the failed
  # request itself (net$by_proxy), never from words in a text the site sent
  if (is.na(before) && !is.na(net$halt) && !identical(net$halt, "a hold is in force") && !isTRUE(net$by_proxy))
    end_run_mark(net$halt)
  out
}
fetch_page1 <- function(url, file, kind, hops = 0L, asked = url) {
  # returns the outcome in words; a cached page is never fetched twice
  if (length(cached_file(file))) return("cached")
  if (!isTRUE(net$open)) return("not requested: no online run is open (only `Rscript r10_portal_pilot.R --online` sends requests)")
  if (!is.na(net$halt)) return(paste("not requested:", net$halt))
  if (!same_host(url)) return("not requested: another host")
  url <- canonical(url)
  if (known_gone(url)) return("not requested: the log records this address as not found")
  if (!robots_allows(url_path(url), net$rules)) {
    log_fetch(url, "", NA, "skipped: robots.txt disallows this address", sent = FALSE)
    return("skipped: robots.txt disallows this address")
  }
  r <- polite_get(url)
  if (isTRUE(r$skipped)) return(r$error)
  if (!r$ok) {
    by_proxy <- proxy_refusal(r$error)
    log_fetch(url, "", NA, paste0("failed: ", r$error, if (by_proxy) " (refused by this environment's proxy; the site was not contacted)" else ""),
              ended_run = !by_proxy)
    net$halt <- paste("a request failed:", r$error); net$halt_kind <- "refused"; net$by_proxy <- by_proxy
    return(paste("failed:", r$error))
  }
  st <- r$status
  unusable <- function(why, end_now = FALSE) {
    # the site answered, but not with the page asked for. One listing page
    # that cannot be used ends the requests (the rest of the run leans on the
    # listing); so does the same body under two names, and two unusable pages
    # in a row
    net$streak <- net$streak + 1L
    if (kind == "listing") net$halt <- sprintf("a listing page was not usable (%s: %s)", url_path(asked), why)
    else if (end_now) net$halt <- why
    else if (net$streak >= 2L) net$halt <- "two answers were not usable, with no page saved between them"
    if (!is.na(net$halt) && is.na(net$halt_kind)) net$halt_kind <- "content"
    why
  }
  if (st %in% REDIRECTS) {
    target <- redirect_target(r, url)
    if (is.na(target) || !same_host(target)) {
      log_fetch(url, "", st, paste("redirect away from the host, not followed:", r$location), ended_run = TRUE)
      net$halt <- paste0(url, " redirects away from the host (", r$location, "): not followed"); net$halt_kind <- "refused"
      return("redirect to another host: not followed")
    }
    target <- canonical(target)
    log_fetch(url, "", st, paste("redirect to", target))
    if (target %in% net$seen) {
      net$halt <- paste0(url, " redirects to an address already requested in this run (", target, ")"); net$halt_kind <- "content"
      return("redirect to an address already requested: not followed")
    }
    # a detail page may only move to the same page under another spelling
    if (kind == "detail" && !identical(detail_id_in(target), detail_id_in(asked)))
      return(unusable(paste0("redirected to ", target, ", which is not the page asked for: not saved")))
    if (hops >= MAX_HOPS) return(unusable("too many redirects: not followed"))
    return(fetch_page(target, file, kind, hops + 1L, asked))
  }
  if (st %in% c(404, 410)) {
    log_fetch(url, "", st, "not found: not saved", r$content_type, length(r$body))
    return(paste("HTTP", st))
  }
  if (st != 200) {
    # anything else is a refusal, a throttle, a failure or an answer this
    # script does not interpret: the requests of this run end here
    log_fetch(url, "", st, "refused, failing or not understood: requests end here", r$content_type, length(r$body), ended_run = TRUE)
    net$halt <- sprintf("HTTP %d on %s", st, url); net$halt_kind <- "refused"
    return(paste("HTTP", st))
  }
  why <- tryCatch(looks_like(kind, r$body, r$content_type,
                             if (kind == "listing") listing_page_in(asked) else detail_id_in(asked)),
                  error = function(e) paste("the body could not be inspected:", gsub("\\s+", " ", conditionMessage(e))))
  tf <- tempfile(); writeBin(r$body, tf); md5_body <- unname(tools::md5sum(tf)); unlink(tf)
  same_body <- FALSE
  if (is.na(why) && dir.exists(RAW)) {
    others <- list.files(RAW, pattern = "\\.html?$", full.names = TRUE, ignore.case = TRUE)
    twin <- others[unname(tools::md5sum(others)) %in% md5_body]
    if (length(twin)) {
      fl <- read_fetch_log()
      fetched <- basename(twin) %in% fl$file[fl$outcome %in% "saved" & fl$md5 %in% md5_body]
      if (any(fetched)) {
        # the site served one body under two addresses: the requests end here
        why <- "the same body was already saved under another name"; same_body <- TRUE
      } else {
        # a copy saved by hand under a name of its own: the page is here
        # already, the run goes on, and the status of the request says what to do
        dir.create(REJECTED, showWarnings = FALSE, recursive = TRUE)
        writeBin(r$body, file.path(REJECTED, file))
        log_fetch(url, file.path("_rejected", file), st,
                  sprintf("set aside: the same body already lies in the folder as %s, a copy the script did not fetch; rename that file to %s and enter the day it was saved in _provenance.csv to have it read as this page",
                          basename(twin[1]), file), r$content_type, length(r$body), md5_body)
        return(sprintf("set aside: the same body already lies in the folder as %s (rename it to %s and enter its capture day in _provenance.csv)", basename(twin[1]), file))
      }
    }
  }
  if (is.na(why) && kind == "listing") {
    # a listing page must bring rows of its own: one whose rows all stand on
    # a listing page already saved is another page under this page's pager
    ids_in <- function(b) unique(regmatches(b, gregexpr("/agreement/detail/[0-9]+", b))[[1]])
    mine <- ids_in(ascii_text(r$body))
    # compared with the listing pages this script fetched itself (a page saved by hand is another matter)
    fl <- read_fetch_log()
    own <- unique(fl$file[fl$outcome %in% "saved" & grepl("^listing_page[0-9]+\\.html?$", fl$file, ignore.case = TRUE)])
    saved <- file.path(RAW, setdiff(own, file)); saved <- saved[file.exists(saved)]
    if (length(mine) && length(saved)) {
      seen_ids <- unique(unlist(lapply(saved, function(f) ids_in(ascii_text(readBin(f, "raw", file.size(f)))))))
      # on the portal no row stands on two pages; half of a page's rows already seen is another page's rows
      if (mean(mine %in% seen_ids) > 0.5)
        why <- sprintf("%d of the %d rows of this page already stand on a listing page fetched before: it is not the page its pager says",
                       sum(mine %in% seen_ids), length(mine))
    }
  }
  if (!is.na(why)) {
    dir.create(REJECTED, showWarnings = FALSE, recursive = TRUE)
    writeBin(r$body, file.path(REJECTED, file))
    net$rejected <- net$rejected + 1L
    log_fetch(url, file.path("_rejected", file), st, paste("rejected:", why), r$content_type, length(r$body), md5_body)
    unusable(why, end_now = same_body)
    return(paste("rejected:", why))
  }
  dir.create(RAW, showWarnings = FALSE, recursive = TRUE)
  path <- file.path(RAW, file)
  written <- tryCatch({ writeBin(r$body, path)
                        identical(as.numeric(file.size(path)), as.numeric(length(r$body))) && identical(unname(tools::md5sum(path)), md5_body) },
                      error = function(e) FALSE, warning = function(w) FALSE)
  if (!isTRUE(written)) {
    # a full disk leaves an empty or a cut file: it is removed, and the requests end here
    unlink(path)
    net$halt <- sprintf("the answer for %s could not be written to %s in full (is the disk full?)", url_path(url), RAW); net$halt_kind <- "refused"
    try(log_fetch(url, "", st, "answered, but the page could not be written to the folder in full: requests end here", r$content_type, length(r$body), md5_body,
                  ended_run = TRUE), silent = TRUE)
    return("failed: the page could not be written to the folder in full")
  }
  net$streak <- 0L
  log_fetch(url, file, st, "saved", r$content_type, length(r$body), md5_body)
  "saved"
}

# --- reading the pages --------------------------------------------------------------------------
MEMBER_STEMS <- c("brunei" = "BRN", "cambod" = "KHM", "kampuch" = "KHM", "indones" = "IDN", "lao" = "LAO",
                  "malays" = "MYS", "myanmar" = "MMR", "burma" = "MMR", "phil" = "PHL", "singap" = "SGP",
                  "thai" = "THA", "viet" = "VNM", "timor" = "TLS")
iso3 <- function(x) {
  lx <- tolower(x)
  out <- rep(NA_character_, length(x))
  for (k in names(MEMBER_STEMS)) out[is.na(out) & grepl(paste0("\\b", k), lx, perl = TRUE)] <- MEMBER_STEMS[[k]]
  out
}
NAME_WORDS <- c("republic", "of", "the", "people", "peoples", "people's", "democratic", "kingdom", "darussalam",
                "pdr", "p.d.r.", "socialist", "union", "federation", "state", "negara", "nam", "leste", "government")
member_cell <- function(x) {
  # the member a cell names, if the cell is a member's name and little else
  # ("Lao PDR", "Republic of the Philippines"); NA for a cell that merely
  # mentions a country (an address, a sentence)
  out <- iso3(x)
  for (i in which(!is.na(out))) {
    w <- unlist(strsplit(tolower(gsub("[^A-Za-z' .-]", " ", x[i])), "[ -]+"))
    w <- w[nzchar(w)]
    w <- w[!w %in% NAME_WORDS & !grepl(paste0("^(", paste(names(MEMBER_STEMS), collapse = "|"), ")"), w)]
    if (sum(nchar(gsub("[^a-z]", "", w))) > 3) out[i] <- NA_character_
  }
  out
}
MONTHS <- c(jan = 1, feb = 2, mar = 3, apr = 4, may = 5, jun = 6, jul = 7, aug = 8,
            sep = 9, oct = 10, nov = 11, dec = 12)
mk_date <- function(y, m, d) {
  s <- sprintf("%04d-%02d-%02d", as.integer(y), as.integer(m), as.integer(d))
  as.Date(s, format = "%Y-%m-%d")   # NA for an impossible date such as 31 February
}
find_dates <- function(s) {
  # every date written in one string, in order of appearance. Month names are
  # read from a fixed English table (not the session's locale). Numeric dates
  # are read DAY FIRST (07/05/2025 is 7 May). A two-digit year is NOT read:
  # better no date than the year 19.
  s <- clean_txt(s)
  if (is.na(s) || !nzchar(s)) return(as.Date(character(0)))
  pats <- list(
    list("\\b([0-9]{1,2})(?:st|nd|rd|th)?(?: of)?[ -]([A-Za-z]{3,9})\\.?,?[ -]([0-9]{4})\\b", "dMy"),
    list("\\b([A-Za-z]{3,9})\\.? ([0-9]{1,2})(?:st|nd|rd|th)?,? ([0-9]{4})\\b", "Mdy"),
    list("\\b([0-9]{4})[-/]([0-9]{2})[-/]([0-9]{2})\\b", "ymd"),
    list("\\b([0-9]{1,2})[/.-]([0-9]{1,2})[/.-]([0-9]{4})\\b", "dmy"))
  found <- list()
  for (p in pats) {
    m <- gregexpr(p[[1]], s, perl = TRUE)[[1]]
    if (m[1] == -1) next
    for (i in seq_along(m)) {
      piece <- substr(s, m[i], m[i] + attr(m, "match.length")[i] - 1)
      g <- regmatches(piece, regexec(p[[1]], piece, perl = TRUE))[[1]]
      dt <- switch(p[[2]],
        dMy = { mo <- MONTHS[tolower(substr(g[3], 1, 3))]; if (is.na(mo)) as.Date(NA) else mk_date(g[4], mo, g[2]) },
        Mdy = { mo <- MONTHS[tolower(substr(g[2], 1, 3))]; if (is.na(mo)) as.Date(NA) else mk_date(g[4], mo, g[3]) },
        ymd = mk_date(g[2], g[3], g[4]),
        dmy = mk_date(g[4], g[3], g[2]))
      if (!is.na(dt)) found[[length(found) + 1]] <- list(pos = m[i], date = dt)
    }
  }
  if (!length(found)) return(as.Date(character(0)))
  pos <- vapply(found, function(f) f$pos, numeric(1))
  dts <- as.Date(vapply(found, function(f) as.character(f$date), character(1)))
  unique(dts[order(pos)])
}
first_date <- function(s) { d <- find_dates(s); if (length(d)) d[1] else as.Date(NA) }
dates_in <- function(cells) {
  d <- lapply(cells, find_dates)
  if (length(d)) do.call(c, d) else as.Date(character(0))
}
is_date_cell <- function(s) {
  # a cell that holds a date and little else (not a date quoted inside a clause)
  s <- clean_txt(s)
  if (is.na(s) || !length(find_dates(s))) return(FALSE)
  nchar(s) <= 40
}
ACT_KEYS <- c(ratification = "ratif", accession = "access|acced", acceptance = "accept",
              approval = "approv", notification = "notif")
acts_named <- function(s) {
  if (is.null(s) || is.na(s)) return(character(0))
  names(ACT_KEYS)[vapply(ACT_KEYS, function(k) grepl(k, tolower(s)), logical(1))]
}
act_of1 <- function(x) {
  # the head of a label says what the document is: "Instrument of X" is X, and
  # a "Notification of ratification" is a notification
  if (is.na(x)) return(NA_character_)
  lx <- tolower(clean_txt(x))
  if (grepl("^(the )?(notification|notice|notif)", lx)) return("notification")
  m <- regmatches(lx, regexec("^(?:the )?(?:instrument|letter|note|deed|act|document)s? of ([a-z]+)", lx, perl = TRUE))[[1]]
  if (length(m) == 2) { a <- acts_named(m[2]); if (length(a)) return(a[1]) }
  a <- acts_named(lx)
  if (length(a)) a[1] else NA_character_
}
act_of <- function(x) vapply(x, act_of1, character(1), USE.NAMES = FALSE)
two_acts <- function(x) vapply(x, function(s) length(acts_named(s)) >= 2, logical(1), USE.NAMES = FALSE)
status_of <- function(x) {
  lx <- tolower(clean_txt(x))
  ifelse(grepl("not (yet )?(in|entered into|enter into) force|not yet|pending", lx), "not_yet_in_force",
  ifelse(grepl("terminat|supersed|replaced|no longer in force", lx), "terminated",
  ifelse(grepl("expire", lx), "expired",
  ifelse(grepl("in force|entered into force|in effect|^effective", lx), "in_force", NA_character_))))
}
CLAUSE_WORDS <- "force|deposit|ratif|accept|approv|notif|signature|signing"
abs_url <- function(h) ifelse(is.na(h) | grepl("^https?://", h), h,
                              paste0(BASE, ifelse(startsWith(h, "/"), "", "/"), h))
txt <- function(node) clean_txt(html_text(node))
cell_text <- function(nodes) {
  # the text of each cell, with the alt and title text of any image in it (a
  # member may be shown as a flag)
  if (!length(nodes)) return(character(0))
  vapply(seq_along(nodes), function(i) {
    n <- nodes[[i]]
    im <- html_elements(n, xpath = ".//img")
    extra <- c(html_attr(im, "alt"), html_attr(im, "title"))
    clean_txt(paste(c(html_text(n), extra[!is.na(extra)]), collapse = " "))
  }, character(1))
}

# titles: which instrument on file does a heading name?
STOP_WORDS <- c("the", "of", "on", "to", "for", "and", "a", "an", "in", "under", "asean", "by", "with", "between", "among")
# the acronyms the titles on file use where the portal spells the name out
ACRONYMS <- c(afas = "asean framework agreement on services", cept = "common effective preferential tariff",
              afta = "asean free trade area")
# A number is a number however it is written: "Ninth Protocol", "Protocol 9"
# and "Protocol IX" carry the same word
NUMBER_WORDS <- c(first = "1", second = "2", third = "3", fourth = "4", fifth = "5", sixth = "6", seventh = "7",
                  eighth = "8", ninth = "9", tenth = "10", eleventh = "11", twelfth = "12", thirteenth = "13",
                  fourteenth = "14", fifteenth = "15",
                  i = "1", ii = "2", iii = "3", iv = "4", v = "5", vi = "6", vii = "7", viii = "8", ix = "9", x = "10",
                  xi = "11", xii = "12", xiii = "13", xiv = "14", xv = "15")
# Words that say WHICH instrument of a series a title names: a protocol to an
# agreement, a supplementary or amending instrument, an addendum, an
# extension. Each is read by its stem, so that "Protocol to Amend" and
# "Protocol Amending" carry the same word
KIND_STEMS <- c(protocol = "protocol", memorandum = "memorandum", instrument = "instrument",
                supplementary = "supplement", supplemental = "supplement", supplement = "supplement",
                supplementing = "supplement",
                amend = "amend", amending = "amend", amendment = "amend", amended = "amend",
                revised = "revise", revision = "revise", revising = "revise", revise = "revise",
                extension = "extend", extend = "extend", extending = "extend", extended = "extend",
                additional = "additional", addendum = "addendum", addenda = "addendum",
                annex = "annex", annexe = "annex")
title_tokens <- function(s) {
  if (is.null(s) || length(s) != 1 || is.na(s)) return(character(0))
  s <- tolower(gsub("\\([^)]*\\)", " ", s))          # drop "(title inferred ...)" and acronyms in brackets
  for (k in names(ACRONYMS)) s <- gsub(paste0("\\b", k, "\\b"), ACRONYMS[[k]], s)
  tk <- unlist(strsplit(gsub("[^a-z0-9]+", " ", s), " "))
  tk <- setdiff(tk[nzchar(tk)], STOP_WORDS)
  tk <- sub("(?<=[a-z]{3})s$", "", tk, perl = TRUE)    # services -> service, ships -> ship
  nw <- tk %in% names(NUMBER_WORDS); tk[nw] <- unname(NUMBER_WORDS[tk[nw]])
  kw <- tk %in% names(KIND_STEMS); tk[kw] <- unname(KIND_STEMS[tk[kw]])
  unique(tk)
}
INSTRUMENT_WORDS <- "agreement|protocol|treaty|memorandum|arrangement|declaration|charter|convention|framework"
# ref: data frame (instrument_id, title, d_sign) of every instrument with a
# title on file; build_scope() adds the titles' word lists once (`tokens`)
ref_tokens <- function(ref) if (!is.null(ref[["tokens"]])) ref[["tokens"]] else lapply(ref$title, title_tokens)
letters_only <- function(x) gsub("[^a-z0-9]", "", tolower(x))
title_fit <- function(heading, ref, rt = ref_tokens(ref)) {
  # how a heading fits each title on file: s1, the share of the instrument's
  # title words that the heading carries; s2, the share of the heading's words
  # that the instrument's title carries. A title that is the heading letter
  # for letter, spacing and punctuation apart, fits fully both ways ("Short
  # Listing" on file, "Shortlisting" on the portal; "PrioritySectors")
  ct <- title_tokens(heading)
  if (length(ct) < 2) return(NULL)
  s1 <- vapply(rt, function(t) if (length(t)) mean(t %in% ct) else 0, numeric(1))
  s2 <- vapply(rt, function(t) if (length(t)) mean(ct %in% t) else 0, numeric(1))
  hk <- kind_of(ct)
  same_kind <- vapply(rt, function(t) kinds_agree(kind_of(t), hk), logical(1))
  same <- nchar(letters_only(heading)) >= 12 & letters_only(ref$title) == letters_only(heading)
  s1[same] <- 1; s2[same] <- 1; same_kind[same] <- TRUE
  list(heading = heading, n_words = length(ct), s1 = s1, s2 = s2, same_kind = same_kind, n_ref = lengths(rt))
}
# A heading and a title on file name the same instrument only if they carry
# the same kind words (see KIND_STEMS) and the same numbers: "Supplementary
# Agreement to the Basic Agreement ..." is not the Basic Agreement, "Protocol
# 2 ..." is not "Protocol 1 ...", an "Instrument of Extension of the
# Memorandum ..." is not the Memorandum. One exception: a "First Protocol to
# Amend X" is the "Protocol to Amend X" (the first of a series is often
# written without its number), so a 1 that only one side carries does not
# separate them.
KIND_WORDS <- unique(unname(KIND_STEMS))
kind_of <- function(tokens) sort(unique(tokens[tokens %in% KIND_WORDS | grepl("^[0-9]+$", tokens)]))
kinds_agree <- function(a, b) identical(a, b) || identical(setdiff(a, "1"), setdiff(b, "1"))
date_relation <- function(d, ref) {
  # the signature date read beside a heading against each instrument's
  # signing date on file: "same", "differs", or "unknown" where either is missing
  rd <- if (is.null(ref[["d_sign"]])) rep(NA_character_, nrow(ref)) else as.character(ref$d_sign)
  if (is.null(d) || length(d) != 1 || is.na(d)) return(rep("unknown", nrow(ref)))
  ifelse(is.na(rd), "unknown", ifelse(rd == as.character(d), "same", "differs"))
}
owners_of <- function(f, rel, ref) {
  # The instrument(s) on file that a heading and its signature date name.
  # An instrument fits when (1) the heading carries at least 80% of its
  # title's words, (2) heading and title name the same kind of instrument
  # (see KIND_WORDS: "Supplementary Agreement to the Basic Agreement ..." is
  # not the Basic Agreement, "Protocol 2 ..." is not "Protocol 1 ..."), and
  # (3) its signing date is not another day. Where the date is the same the
  # title on file may be a short form of the heading. Where no date can be
  # compared the two must be the same words, neither more nor fewer: without
  # a date a short title would claim every longer title that contains it
  # ("ASEAN Framework Agreement on Services" sits inside the title of each of
  # its protocols), and a general protocol's title would pass for the
  # sectoral protocol whose title contains it. A title on file of fewer than
  # three words ("ASEAN Tourism Agreement": tourism, agreement) is never a
  # short form: it must be the heading word for word, whatever the date,
  # because two words stand inside many titles. Among several, those with the
  # same date come first, then the closest title. More than one id = they
  # cannot be told apart.
  whole <- f$s1 == 1 & f$s2 == 1
  fits <- f$s1 >= 0.8 & f$same_kind & rel != "differs" & (rel == "same" | whole) & (f$n_ref >= 3 | whole)
  if (!any(fits)) return(character(0))
  k <- which(fits)
  if (any(rel[k] == "same")) k <- k[rel[k] == "same"]
  k <- k[f$s1[k] == max(f$s1[k])]; k <- k[f$s2[k] == max(f$s2[k])]
  ref$instrument_id[k]
}
title_owner <- function(heading, ref, rt = ref_tokens(ref), d = NA, closeness = FALSE) {
  # the one instrument on file that this heading (with this signature date)
  # names, or NA. closeness = TRUE: list(owner, s1, s2): s1, the share of the
  # owner's title words that the heading carries; s2, the share of the
  # heading's words that the owner's title carries
  none <- if (closeness) list(owner = NA_character_, s1 = NA_real_, s2 = NA_real_) else NA_character_
  if (is.null(heading) || length(heading) != 1 || is.na(heading) || !nzchar(heading)) return(none)
  f <- title_fit(heading, ref, rt)
  if (is.null(f)) return(none)
  o <- owners_of(f, date_relation(d, ref), ref)
  if (length(o) != 1) return(none)
  if (closeness) list(owner = o, s1 = f$s1[match(o, ref$instrument_id)], s2 = f$s2[match(o, ref$instrument_id)]) else o
}
namesakes_of <- function(titles, dates, ref, rt = ref_tokens(ref)) {
  # Instruments on file whose own title also stands on the listing on a row
  # signed ANOTHER day: an agreement and a later agreement of the same name
  # (on 2026-12-03: the ASEAN Agreement on Customs of 1997 and of 2012, the
  # ASEAN Petroleum Security Agreement of 1986 and of 2009, the Framework
  # Agreement on Mutual Recognition Arrangements of 1998 and of 2025). For
  # these the words of a title do not say which of the two is meant: a
  # heading without a date confirms neither
  out <- character(0)
  for (k in seq_along(titles)) {
    if (is.na(titles[k]) || is.na(dates[k])) next
    f <- title_fit(titles[k], ref, rt)
    if (is.null(f)) next
    out <- c(out, ref$instrument_id[f$s1 == 1 & f$s2 == 1 & f$same_kind & date_relation(dates[k], ref) == "differs"])
  }
  unique(out)
}
identify_title <- function(candidates, id, ref, dates = NULL, namesakes = character(0), own_title = NULL) {
  # Is a page (or a row) this instrument's? candidates: the headings read;
  # dates: the signature date read with each (NA where none); namesakes: the
  # instruments whose title the listing also shows under another date (see
  # namesakes_of): an undated heading does not confirm one of those;
  # own_title: TRUE for a candidate the page itself gives as the instrument's
  # title (the title in a detail page's commented-out block), whatever its
  # words.
  # "confirmed": some heading names this instrument and no other (see
  # owners_of). "contradicted": no heading confirms and one names another
  # instrument, or reads like an instrument title and shares few words with
  # this one's. "unclear": anything else (no usable heading, siblings that
  # cannot be told apart, headings that disagree, a title that fits but is
  # dated another day). `heading` is the heading the verdict rests on.
  # `against`: TRUE when something the headings say speaks AGAINST this
  # instrument (another instrument's title, this title under another date or
  # of another kind, headings that disagree): a listing row may vouch for a
  # page whose headings are merely silent, never for one that speaks against.
  if (is.null(dates)) dates <- rep(NA_character_, length(candidates))
  if (is.null(own_title)) own_title <- rep(FALSE, length(candidates))
  keep <- !is.na(candidates) & nzchar(candidates)
  candidates <- candidates[keep]; dates <- dates[keep]; own_title <- own_title[keep]
  # a heading that stands twice is read once, with the date of the copy that carries one
  dates <- vapply(seq_along(candidates), function(j) {
    d <- dates[candidates == candidates[j] & !is.na(dates)]
    if (length(d)) d[1] else NA_character_ }, character(1))
  own_title <- vapply(seq_along(candidates), function(j) any(own_title[candidates == candidates[j]]), logical(1))
  first <- !duplicated(candidates)
  candidates <- candidates[first]; dates <- dates[first]; own_title <- own_title[first]
  me <- match(id, ref$instrument_id)
  rt <- ref_tokens(ref)
  if (is.na(me) || !length(rt[[me]]))
    return(list(verdict = "unclear", note = "no title on file for this instrument", heading = NA_character_, against = FALSE))
  if (!length(candidates)) return(list(verdict = "unclear", note = "no heading read", heading = NA_character_, against = FALSE))
  res <- list()
  for (j in seq_along(candidates)) {
    cn <- candidates[j]
    f <- title_fit(cn, ref, rt)
    if (is.null(f)) next
    rel <- date_relation(dates[j], ref)
    res[[length(res) + 1]] <- list(heading = cn, date = dates[j], own = owners_of(f, rel, ref), me_s1 = f$s1[me],
                                   me_s2 = f$s2[me], me_rel = rel[me], me_kind = f$same_kind[me],
                                   inst_like = own_title[j] || (grepl(INSTRUMENT_WORDS, cn, ignore.case = TRUE) && f$n_words >= 3))
  }
  if (!length(res))
    return(list(verdict = "unclear", note = "no heading long enough to compare", heading = NA_character_, against = FALSE))
  dated <- function(x) if (x$me_rel == "same") sprintf("'%s', signed %s as on file", x$heading, x$date) else sprintf("'%s'", x$heading)
  # an undated heading that carries the title of an instrument with a namesake on the listing names neither of the two
  undated_namesake <- function(x) identical(x$own, id) && x$me_rel != "same" && id %in% namesakes
  conf <- Filter(function(x) identical(x$own, id) && !undated_namesake(x), res)
  contra <- Filter(function(x) length(x$own) >= 1 && !id %in% x$own, res)
  if (length(conf) && length(contra))        # the headings name different instruments: neither is believed
    return(list(verdict = "unclear", heading = contra[[1]]$heading, against = TRUE,
                note = sprintf("the headings disagree: '%s' is this instrument's title, '%s' is the title of %s",
                               conf[[1]]$heading, contra[[1]]$heading, paste(contra[[1]]$own, collapse = " / "))))
  if (length(conf)) return(list(verdict = "confirmed", note = dated(conf[[1]]), heading = conf[[1]]$heading, against = FALSE))
  if (length(contra))
    return(list(verdict = "contradicted", heading = contra[[1]]$heading, against = TRUE,
                note = sprintf("'%s'%s is the title of %s", contra[[1]]$heading,
                               if (is.na(contra[[1]]$date)) "" else paste0(" (signed ", contra[[1]]$date, ")"),
                               paste(contra[[1]]$own, collapse = " / "))))
  for (x in res) if (undated_namesake(x))
    return(list(verdict = "unclear", heading = x$heading, against = FALSE,
                note = sprintf("'%s' is this instrument's title, but no signature date was read with it and the listing shows the same title on a row signed another day: the words alone do not say which of the two this is",
                               x$heading)))
  for (x in res) if (length(x$own) > 1)
    return(list(verdict = "unclear", note = sprintf("'%s' fits %s equally", x$heading, paste(x$own, collapse = " / ")),
                heading = x$heading, against = FALSE))
  for (x in res) if (x$me_s1 >= 0.8 && x$me_kind && x$me_rel == "differs")
    return(list(verdict = "unclear", heading = x$heading, against = TRUE,
                note = sprintf("'%s' reads like this instrument's title, but it is signed %s and the signing date on file is %s",
                               x$heading, x$date, ref$d_sign[me])))
  for (x in res) if (x$inst_like && x$me_s1 < 0.34)
    return(list(verdict = "contradicted", note = sprintf("'%s' shares few words with the title on file", x$heading),
                heading = x$heading, against = TRUE))
  # the heading that says most about an instrument, for the note
  best <- res[[which.max(vapply(res, function(x) x$inst_like + x$me_s1, numeric(1)))]]
  # a heading that reads like an instrument's title and is not this one's
  # (other words, or another kind of instrument) speaks against; a heading
  # that names no instrument ("Document Detail") says nothing either way
  against <- any(vapply(res, function(x) x$inst_like && !(x$me_s1 >= 0.8 && x$me_kind), logical(1)))
  list(verdict = "unclear", note = sprintf("'%s' fits no title on file well", best$heading), heading = best$heading,
       against = against)
}

# --- markup the portal keeps inside HTML comments ------------------------------------------------
# The portal's pages carry some of their data in commented-out markup, which
# a browser does not show but the page source holds (seen on the first real
# pages, 2026-12-03): a detail page carries the instrument's own details
# there (title, signature, clause, status, EIF date), and each listing row
# carries its list of deposits. They are read as a SECOND witness, never as
# the tested source: the deposit table of the detail page and the visible
# cells of the listing row are what the acceptance tests compare.
commented_markup <- function(node) {
  cm <- xml_find_all(node, ".//comment()")
  out <- list()
  for (i in seq_along(cm)) {
    s <- xml_text(cm[[i]])
    if (is.na(s) || !grepl("<[A-Za-z]", s)) next
    d <- tryCatch(read_html(paste0("<html><body>", enc2utf8(s), "</body></html>"), encoding = "UTF-8"), error = function(e) NULL)
    if (!is.null(d)) out[[length(out) + 1]] <- d
  }
  out
}
LDEP_COLS <- c("row_key", "member", "member_text", "d_rat", "document_type", "act_type", "act_two_named",
               "pdf_url", "source_file")
listed_deposits <- function(node, row_key, file) {
  # the deposit list a listing row carries in a comment: one item per
  # deposit, "<member>: <date> (<document type, linked to the instrument>)"
  rows <- list()
  for (d in commented_markup(node)) for (li in html_elements(d, xpath = "//li")) {
    whole <- txt(li)
    if (!nzchar(whole)) next
    as_ <- html_elements(li, xpath = ".//a")
    pdf <- html_element(li, xpath = ".//a[contains(@href, '/media/download/') or contains(translate(@href, 'PDF', 'pdf'), '.pdf')]")
    has_pdf <- !inherits(pdf, "xml_missing")
    label <- if (has_pdf) txt(pdf) else {
      # no file was uploaded: the type stands as plain text in the brackets
      dv <- txt(html_elements(li, xpath = "./div"))
      dv <- clean_txt(gsub("^[(\\s]+|[)\\s]+$", "", dv, perl = TRUE)); dv <- dv[nzchar(dv)]
      if (length(dv)) dv[1] else NA_character_
    }
    mem_txt <- clean_txt(sub(":.*$", "", whole))
    if (length(as_) && nzchar(txt(as_[[1]])) && !is.na(member_cell(txt(as_[[1]])))) mem_txt <- txt(as_[[1]])
    rest <- sub(mem_txt, "", whole, fixed = TRUE)
    if (!is.na(label) && nzchar(label)) rest <- sub(label, "", rest, fixed = TRUE)
    d1 <- find_dates(rest)
    rows[[length(rows) + 1]] <- data.frame(
      row_key = row_key, member = member_cell(mem_txt), member_text = mem_txt,
      d_rat = if (length(d1) == 1) as.character(d1[1]) else NA_character_,   # two dates in one item: not guessed
      document_type = label, act_type = act_of(label), act_two_named = as.character(two_acts(label)),
      pdf_url = if (has_pdf) abs_url(html_attr(pdf, "href")) else NA_character_,
      source_file = basename(file), stringsAsFactors = FALSE)
  }
  if (length(rows)) do.call(rbind, rows) else NULL
}

LISTING_COLS <- c("portal_id_page", "detail_id_page", "detail_id_commented", "title", "text_pdf_url", "signature_cell",
                  "d_signature", "eif_clause_text", "clause_like", "status_text", "eif_cell_text",
                  "eif_cell_found", "eif_read_from", "d_eif", "status_date", "row_parse", "n_cells", "n_fields",
                  "pillar", "n_listed_deposits", "row_key", "source_file", "capture_time")
DEPOSIT_COLS <- c("page_detail_id", "member", "d_rat", "date_basis", "dates_in_row", "document_type",
                  "act_type", "act_two_named", "pdf_url", "upload_ts", "table_found_by", "source_file", "capture_time")
PAGE_COLS <- c("page_detail_id", "source_file", "capture_time", "table_found_by", "header_cols", "n_member_rows",
               "n_unread_rows", "unread_rows", "page_titles", "block_title", "block_pillar", "block_d_signature",
               "block_clause", "block_status_text", "block_eif_text", "block_d_eif", "own_feed_id")
header_pick <- function(cells_txt, rx, not = NULL) {
  lx <- tolower(cells_txt)
  h <- which(grepl(rx, lx) & (if (is.null(not)) TRUE else !grepl(not, lx)))
  if (length(h)) h[1] else NA_integer_
}
NUM_RX <- "^[0-9]{1,3}(\\.[0-9]{1,3})?\\.?$"
grid_of <- function(cells) {
  # the columns of the table's grid that each cell covers (colspan counted):
  # on the portal a title cell spans two columns, and a sub-instrument's row
  # puts its number in the first of the two
  span <- suppressWarnings(as.integer(html_attr(cells, "colspan")))
  span[is.na(span) | span < 1L] <- 1L
  end <- cumsum(span)
  list(start = end - span + 1L, end = end, width = if (length(end)) end[length(end)] else 0L)
}
listing_row_df <- function(num, did, title, pdf_url, sig_cell, clause, status_txt, eif_txt, eif_found, eif_from,
                           how, n_cells, pillar, n_dep, key, file, did_commented = NA_character_) {
  d_eif <- if (is.na(eif_txt)) as.Date(NA) else first_date(eif_txt)
  # The date that stands beside the status. Beside "In Force" it is the EIF
  # date. Beside "Terminated" the portal mostly shows none, and where it
  # shows one (2 of 44 rows on 2026-12-03) it may be the termination date:
  # it is kept as status_date and NOT taken for the EIF date
  status_date <- d_eif
  if (eif_from %in% "status cell" && status_of(status_txt) %in% c("terminated", "expired")) {
    d_eif <- as.Date(NA)
    if (!is.na(status_date)) eif_from <- "status cell (terminated: the date beside the status is kept apart, as status_date)"
  }
  d_sig <- if (!is.na(sig_cell)) first_date(sig_cell) else as.Date(NA)
  if (!is.na(clause) && !nzchar(clause)) clause <- NA_character_
  fields <- c(num, title, sig_cell, clause, eif_txt)
  data.frame(
    portal_id_page = if (is.na(num)) NA_character_ else sub("\\.$", "", clean_txt(num)),
    detail_id_page = if (!is.na(did) && grepl("^[0-9]+$", did)) did else NA_character_,
    detail_id_commented = did_commented,
    title = title, text_pdf_url = pdf_url, signature_cell = sig_cell, d_signature = as.character(d_sig),
    eif_clause_text = clause,
    clause_like = as.character(!is.na(clause) && grepl(CLAUSE_WORDS, clause, ignore.case = TRUE)),
    status_text = status_txt, eif_cell_text = eif_txt, eif_cell_found = as.character(eif_found),
    eif_read_from = eif_from, d_eif = as.character(d_eif), status_date = as.character(status_date), row_parse = how,
    n_cells = as.character(n_cells), n_fields = as.character(sum(!is.na(fields) & nzchar(fields))),
    pillar = pillar, n_listed_deposits = as.character(n_dep), row_key = key,
    source_file = basename(file), capture_time = NA_character_, stringsAsFactors = FALSE)
}
commented_detail_id <- function(tr) {
  # Every listing row carries a commented-out cell with a "Detail" link to its
  # detail page, also the rows whose status is not linked (terminated
  # instruments). The id is read from it as a second source, kept in a
  # column of its own; NA unless the comments of the row name exactly one id
  ids <- character(0)
  for (d in commented_markup(tr)) {
    h <- html_attr(html_elements(d, xpath = "//a[contains(@href, '/agreement/detail/')]"), "href")
    h <- h[grepl("/agreement/detail/[0-9]+", h)]
    ids <- c(ids, sub("^.*/agreement/detail/([0-9]+).*$", "\\1", h))
  }
  ids <- unique(ids)
  if (length(ids) == 1) ids else NA_character_
}
detail_id_of_link <- function(a) {
  did <- sub("^.*/agreement/detail/([0-9]+)(\\.html?)?.*$", "\\1", html_attr(a, "href"))
  if (grepl("^[0-9]+$", did)) did else NA_character_
}
listing_row_by_rules <- function(a, file, key) {
  # a row found through its link to a detail page, where no header row says
  # what the columns hold: the cells are told apart by what they contain
  row <- xml_find_first(a, "ancestor::tr[1]")
  if (inherits(row, "xml_missing"))
    row <- xml_find_first(a, "ancestor::*[.//a[contains(@href, '/media/download/')]][1]")
  if (inherits(row, "xml_missing")) return(NULL)
  cells <- html_elements(row, xpath = "./td|./th")
  if (!length(cells)) cells <- html_elements(row, xpath = "./*")
  if (!length(cells)) return(NULL)
  ct <- txt(cells)
  pdf <- html_element(row, xpath = ".//a[contains(@href, '/media/download/')]")
  has_pdf <- !inherits(pdf, "xml_missing")
  has_link <- function(cell, frag)
    length(html_elements(cell, xpath = sprintf(".//a[contains(@href, '%s')]", frag))) > 0
  pdf_ix <- which(vapply(seq_along(cells), function(i) has_link(cells[[i]], "/media/download/"), logical(1)))
  det_ix <- which(vapply(seq_along(cells), function(i) has_link(cells[[i]], "/agreement/detail/"), logical(1)))
  # the title: the PDF link's own text when it reads like a title, else the
  # text of the cell that holds the link (a link that is an icon or only
  # says "Download")
  title <- NA_character_
  if (has_pdf) {
    lt <- txt(pdf)
    title <- if (length(title_tokens(lt)) >= 2) lt
             else if (length(pdf_ix)) clean_txt(if (nzchar(lt)) sub(lt, "", ct[pdf_ix[1]], fixed = TRUE) else ct[pdf_ix[1]])
             else lt
    if (is.na(title) || !nzchar(title)) title <- NA_character_
  }
  rest <- setdiff(seq_along(ct), c(pdf_ix, det_ix))   # never the title cell or the status cell
  numc <- ct[rest][grepl(NUM_RX, ct[rest])]
  num <- if (length(numc)) numc[1] else NA_character_
  other <- ct[rest]
  other <- other[!is.na(other) & nzchar(other) & !(other %in% numc)]
  has_date <- vapply(other, function(o) length(find_dates(o)) > 0, logical(1))
  clausey <- grepl(CLAUSE_WORDS, other, ignore.case = TRUE) & nchar(other) > 40
  datec <- other[has_date & !clausey & nchar(other) <= 120]
  # without a header the first date cell is the signature and a second one,
  # if there is one, the EIF date. A lone date cell is the signature: every
  # instrument was signed, not every one is in force
  sig_cell <- if (length(datec)) datec[1] else NA_character_
  eif_txt <- NA_character_; eif_found <- FALSE
  if (length(datec) >= 2) { eif_txt <- datec[length(datec)]; eif_found <- TRUE }
  long <- other[!(other %in% datec)]
  long <- long[grepl(CLAUSE_WORDS, long, ignore.case = TRUE)]   # a clause can be short ("Upon signature.")
  clause <- if (length(long)) long[which.max(nchar(long))] else NA_character_
  listing_row_df(num, detail_id_of_link(a), title, if (has_pdf) abs_url(html_attr(pdf, "href")) else NA_character_,
                 sig_cell, clause, txt(a), eif_txt, eif_found, if (eif_found) "a second date cell" else NA_character_,
                 "row rules (no usable header)", length(ct), NA_character_, 0L, key, file)
}
listing_header <- function(tb) {
  # the header row of a listing table and what each column holds. NULL when
  # the table has no header row naming at least two of number, title, status
  hdr <- xml_find_first(tb, "./thead/tr[th or td][1] | ./tr[th][1] | ./tbody/tr[th][1]")
  if (inherits(hdr, "xml_missing")) return(NULL)
  hcells <- html_elements(hdr, xpath = "./th|./td")
  hc <- txt(hcells)
  if (length(hc) < 2) return(NULL)
  hm <- list(num = header_pick(hc, "^(no\\.?|number|#)$|^no\\b"),
             title = header_pick(hc, "title|instrument|agreement|name", "status|date|force|ratif|sign"),
             signature = header_pick(hc, "sign"),
             status = header_pick(hc, "status"))
  if (sum(!is.na(c(hm$num, hm$title, hm$status))) < 2) return(NULL)
  hm$hdr_path <- xml_path(hdr); hm$grid <- grid_of(hcells); hm$text <- hc
  hm
}
parse_listing <- function(file) {
  # returns list(rows = one row per instrument row read, deposits = the
  # deposit lists the rows carry in comments, unread = rows of a listing
  # table that could not be read, pager = the page shown and the last page)
  doc <- html_doc(file)
  empty <- list(rows = NULL, deposits = NULL, unread = character(0), pager = list(active = NA_integer_, last = NA_integer_))
  if (is.null(doc)) return(empty)
  out <- list(); deps <- list(); unread <- character(0); n_key <- 0L
  key <- function() { n_key <<- n_key + 1L; sprintf("%s#%03d", basename(file), n_key) }
  mapped <- character(0)
  for (tb in html_elements(doc, "table")) {
    hm <- listing_header(tb)
    if (is.null(hm)) next
    mapped <- c(mapped, xml_path(tb))
    g <- hm$grid
    trs <- xml_find_all(tb, "./tr | ./tbody/tr | ./tfoot/tr")
    if (length(trs)) trs <- trs[xml_path(trs) != hm$hdr_path]
    parsed <- lapply(seq_along(trs), function(k) {
      cells <- html_elements(trs[[k]], xpath = "./td|./th")
      list(tr = trs[[k]], cells = cells, ct = txt(cells), g = grid_of(cells))
    })
    under <- function(pr, j) if (is.null(j) || is.na(j)) integer(0) else which(pr$g$start >= g$start[j] & pr$g$start <= g$end[j])
    # the columns about entry into force: which holds the clause, which the
    # date? The header decides where it says "date" or "provision"; otherwise
    # the column's own cells do (dates are short, clauses are not). On the
    # portal the clause column is headed "Ratification/Acceptance/
    # Notification" and there is no date column: the EIF date stands in the
    # status cell, after the status
    lx <- tolower(hm$text)
    used <- c(hm$num, hm$title, hm$signature, hm$status); used <- used[!is.na(used)]
    fj <- setdiff(which(grepl("force|eif|effect|ratif|accept|notif|provision|clause|requirement|condition", lx)), used)
    kinds <- character(0)
    for (j in fj) {
      col <- unlist(lapply(parsed, function(pr) if (pr$g$width == g$width) pr$ct[under(pr, j)] else NULL))
      col <- col[!is.na(col) & nzchar(col)]
      # a date column: at least half of its cells are short and hold a date
      shortish <- if (length(col)) mean(nchar(col) <= 40 & vapply(col, function(x) length(find_dates(x)) > 0, logical(1))) else NA_real_
      kinds[as.character(j)] <- if (grepl("date", lx[j])) "date"
        else if (grepl("provision|clause|article|requirement|condition", lx[j])) "clause"
        # a column headed by the acts (ratification, acceptance, notification)
        # is the provision's column whatever its cells hold: on the portal
        # many of them say only "Not Required"
        else if (grepl("ratif|accept|notif", lx[j]) && !grepl("force|eif|effect", lx[j])) "clause"
        else if (is.na(shortish)) "unknown"
        else if (shortish >= 0.5) "date" else "clause"
    }
    dj <- as.integer(names(kinds)[kinds == "date"]); cj <- as.integer(names(kinds)[kinds == "clause"])
    pillar <- NA_character_
    for (pr in parsed) {
      cells <- pr$cells; ct <- pr$ct
      if (!length(cells) || !any(nzchar(ct))) next
      a <- html_element(pr$tr, xpath = ".//a[contains(@href, '/agreement/detail/')]")
      has_a <- !inherits(a, "xml_missing")
      if (length(cells) == 1 && !has_a) {                    # a heading across the table: the pillar
        if (nchar(ct[1]) <= 120) pillar <- ct[1]
        next
      }
      if (pr$g$width != g$width) {
        # the row does not fit the header's grid: the header cannot say what its cells are
        r <- if (has_a) tryCatch(listing_row_by_rules(a, file, key()), error = function(e) NULL) else NULL
        if (is.null(r)) unread <- c(unread, sprintf("%s [%d grid columns, the header has %d]",
                                                     substr(paste(ct, collapse = " | "), 1, 90), pr$g$width, g$width))
        else { r$pillar <- pillar; out[[length(out) + 1]] <- r }
        next
      }
      # the number: the first cell under "No." or under the title's columns that is a number and nothing else
      name_ix <- sort(unique(c(under(pr, hm$num), under(pr, hm$title))))
      numc <- name_ix[grepl(NUM_RX, ct[name_ix])]
      num <- if (length(numc)) ct[numc[1]] else NA_character_
      t_ix <- setdiff(under(pr, hm$title), numc)
      if (!length(t_ix)) t_ix <- setdiff(name_ix, numc)
      # the title: the text-PDF link's own text when it reads like a title,
      # else the text of the cell that holds it, else the longest title cell
      title <- NA_character_; pdf_url <- NA_character_
      for (i in t_ix) {
        pdf <- html_element(cells[[i]], xpath = ".//a[contains(@href, '/media/download/')]")
        if (inherits(pdf, "xml_missing")) next
        lt <- txt(pdf); pdf_url <- abs_url(html_attr(pdf, "href"))
        title <- if (length(title_tokens(lt)) >= 2) lt else clean_txt(if (nzchar(lt)) sub(lt, "", ct[i], fixed = TRUE) else ct[i])
        break
      }
      if (is.na(title) || !nzchar(title)) {
        cand <- ct[t_ix]; cand <- cand[!is.na(cand) & nzchar(cand)]
        title <- if (length(cand)) cand[which.max(nchar(cand))] else NA_character_
      }
      sig <- ct[under(pr, hm$signature)]; sig <- sig[nzchar(sig)]
      sig_cell <- if (length(sig)) paste(sig, collapse = " ") else NA_character_
      cl <- if (length(cj)) ct[under(pr, cj[1])] else character(0)
      clause <- if (length(cl)) cl[1] else NA_character_
      # the status: the text of the link to the detail page; without a link
      # (a terminated instrument has none on the portal) the emphasised text
      # of the status cell, else the whole cell
      s_ix <- under(pr, hm$status)
      whole <- if (length(s_ix)) ct[s_ix[1]] else NA_character_
      status_txt <- NA_character_; status_is_cell <- FALSE
      if (has_a && nzchar(txt(a))) status_txt <- txt(a)
      else if (length(s_ix)) {
        em <- txt(html_elements(cells[[s_ix[1]]], xpath = "./div|./b|./strong|./span|./p"))
        em <- em[nzchar(em)]
        if (length(em)) status_txt <- em[1] else { status_txt <- whole; status_is_cell <- TRUE }
      }
      eif_txt <- NA_character_; eif_found <- FALSE; eif_from <- NA_character_
      if (length(dj) == 1) {
        v <- ct[under(pr, dj)]
        eif_txt <- if (length(v)) v[1] else NA_character_; eif_found <- TRUE; eif_from <- "date column"
      } else if (!length(dj) && length(s_ix)) {
        # no date column: what the status cell holds beside the status
        # (where the status is the whole cell, a date in it is still looked for)
        eif_txt <- if (is.na(status_txt) || status_is_cell) whole else clean_txt(sub(status_txt, "", whole, fixed = TRUE))
        eif_found <- TRUE; eif_from <- "status cell"
      }
      if ((is.na(title) || !nzchar(title)) && !has_a) {
        unread <- c(unread, sprintf("%s [neither a title nor a link to a detail page]", substr(paste(ct, collapse = " | "), 1, 90)))
        next
      }
      k <- key()
      ld <- tryCatch(listed_deposits(pr$tr, k, file), error = function(e) NULL)
      if (!is.null(ld)) deps[[length(deps) + 1]] <- ld
      out[[length(out) + 1]] <- listing_row_df(num, if (has_a) detail_id_of_link(a) else NA_character_, title, pdf_url,
                                               sig_cell, clause, status_txt, eif_txt, eif_found, eif_from, "header row",
                                               length(ct), pillar, if (is.null(ld)) 0L else nrow(ld), k, file,
                                               did_commented = tryCatch(commented_detail_id(pr$tr), error = function(e) NA_character_))
    }
  }
  # links to detail pages outside a table with a usable header: the row rules
  for (a in html_elements(doc, xpath = "//a[contains(@href, '/agreement/detail/')]")) {
    tb <- xml_find_first(a, "ancestor::table[1]")
    if (!inherits(tb, "xml_missing") && xml_path(tb) %in% mapped) next
    r <- tryCatch(listing_row_by_rules(a, file, key()), error = function(e) NULL)
    if (!is.null(r)) out[[length(out) + 1]] <- r
  }
  rows <- if (length(out)) do.call(rbind, out)[LISTING_COLS] else NULL
  list(rows = rows, deposits = if (length(deps)) do.call(rbind, deps)[LDEP_COLS] else NULL,
       unread = unread, pager = pager_of(doc))
}
detail_id_of <- function(files) sub("^detail_([0-9]+)\\.html?$", "\\1", basename(files), ignore.case = TRUE)
direct_rows <- function(tb) xml_find_all(tb, "./tr | ./tbody/tr | ./thead/tr | ./tfoot/tr")
deposit_like <- function(ct) {
  # a row of a deposit table: a cell that is a member's name, and a short cell holding a date
  length(ct) >= 2 && any(!is.na(member_cell(ct))) &&
    any(vapply(ct, function(x) length(find_dates(x)) > 0 && nchar(x) <= 80, logical(1)))
}
deposit_header <- function(hc) {
  # is this row the header of a deposit table, and which columns does it name?
  if (!(length(hc) >= 2 && all(is.na(iso3(hc))) && !length(dates_in(hc)) &&
        any(grepl("date|member|country|document|instrument|type", hc, ignore.case = TRUE)))) return(NULL)
  # the date column: one that names deposit or receipt, before one that
  # names a note, a signature or the instrument's own date
  dcol <- header_pick(hc, "deposit|receipt|receiv|lodg")
  if (is.na(dcol)) dcol <- header_pick(hc, "date", "note|sign|dated")
  if (is.na(dcol)) dcol <- header_pick(hc, "date")
  list(member = header_pick(hc, "member|country|state|party|government"), date = dcol,
       type = header_pick(hc, "document|type|instrument", "date|member|country|state|party"))
}
find_deposit_table <- function(doc) {
  # the deposit table is the table the "Instruments of Ratification" heading
  # belongs to: the table the heading sits in (as a row, a header cell or a
  # caption) when that table's own rows hold a member and a date; else the
  # first table after the heading, provided no other heading and no long text
  # lie between
  nodes <- xml_find_all(doc, "//node()")
  paths <- xml_path(nodes)
  pos <- function(n) match(xml_path(n), paths)
  hn <- xml_find_all(doc, HEADING_XPATH)
  if (!length(hn)) return(list(table = NULL, by = "the 'Instruments of Ratification' heading was not found"))
  has_dep_row <- function(tb) {
    for (tr in direct_rows(tb)) if (deposit_like(cell_text(html_elements(tr, xpath = "./td")))) return(TRUE)
    FALSE
  }
  why <- "no table follows the 'Instruments of Ratification' heading"
  for (h in hn) {
    inside <- xml_find_first(h, "ancestor::table[1]")
    if (!inherits(inside, "xml_missing") && has_dep_row(inside)) return(list(table = inside, by = "heading"))
    tb <- xml_find_first(h, "following::table[1]")
    if (inherits(tb, "xml_missing")) next
    sub_nodes <- xml_find_all(h, ".//node()")
    h_end <- max(c(pos(h), if (length(sub_nodes)) vapply(seq_along(sub_nodes), function(i) pos(sub_nodes[[i]]), integer(1))), na.rm = TRUE)
    p_tb <- pos(tb)
    if (!is.finite(h_end) || is.na(p_tb) || p_tb <= h_end) next
    k <- seq_along(nodes)
    between <- nodes[k > h_end & k < p_tb]
    nm <- xml_name(between)
    if (any(nm %in% c("h1", "h2", "h3", "h4", "h5", "h6", "hr"))) {
      why <- "another heading stands between the 'Instruments of Ratification' heading and the next table"; next
    }
    if (sum(nchar(clean_txt(xml_text(between[nm == "text"])))) > 200) {
      why <- "text stands between the 'Instruments of Ratification' heading and the next table"; next
    }
    return(list(table = tb, by = "heading"))
  }
  list(table = NULL, by = why)
}
detail_block <- function(doc) {
  # the instrument's details as a detail page carries them in a commented-out
  # block: its title, and a small table of label / value rows
  res <- list(title = NA_character_, pillar = NA_character_, d_signature = NA_character_, clause = NA_character_,
              status = NA_character_, eif = NA_character_)
  for (d in commented_markup(doc)) {
    tt <- txt(html_elements(d, xpath = "//p[contains(@class, 'asean-title-top')]"))
    tt <- tt[nzchar(tt) & !grepl("^document details?$", tt, ignore.case = TRUE)]
    info <- html_elements(d, xpath = "//table[contains(@class, 'asean-agreement-info')]//tr")
    if (length(tt) && is.na(res$title)) res$title <- tt[1]
    for (tr in info) {
      ct <- txt(html_elements(tr, xpath = "./td|./th"))
      if (length(ct) < 2) next
      lab <- tolower(ct[1]); val <- ct[length(ct)]
      if (!nzchar(val)) next
      what <- if (grepl("^pillar", lab)) "pillar"
              else if (grepl("date", lab) && grepl("sign", lab)) "d_signature"
              else if (grepl("date", lab) && grepl("force|eif", lab)) "eif"
              else if (grepl("^status", lab)) "status"
              else if (grepl("ratif|accept|notif|provision", lab) && !grepl("date|status", lab)) "clause"
              else NA_character_
      if (!is.na(what) && is.na(res[[what]])) res[[what]] <- val
    }
  }
  res
}
parse_detail <- function(file) {
  # returns list(page = one row about the page, deposits = one row per record)
  did <- detail_id_of(file)
  page <- as.data.frame(setNames(as.list(rep(NA_character_, length(PAGE_COLS))), PAGE_COLS), stringsAsFactors = FALSE)
  page$page_detail_id <- did; page$source_file <- basename(file)
  page$table_found_by <- "no table read"; page$n_member_rows <- "0"; page$n_unread_rows <- "0"
  doc <- html_doc(file)
  if (is.null(doc)) { page$table_found_by <- "the file is empty or does not parse as HTML"; return(list(page = page, deposits = NULL)) }
  heads <- txt(html_elements(doc, xpath = "//title|//h1|//h2|//h3"))
  heads <- unique(heads[nzchar(heads)])
  page$page_titles <- if (length(heads)) paste(heads, collapse = " | ") else NA_character_
  own <- tryCatch(own_feed_ids(doc), error = function(e) character(0))
  page$own_feed_id <- if (length(own)) paste(own, collapse = ";") else NA_character_
  blk <- tryCatch(detail_block(doc), error = function(e) NULL)
  if (!is.null(blk)) {
    page$block_title <- blk$title; page$block_pillar <- blk$pillar; page$block_clause <- blk$clause
    page$block_status_text <- blk$status; page$block_eif_text <- blk$eif
    page$block_d_signature <- if (is.na(blk$d_signature)) NA_character_ else as.character(first_date(blk$d_signature))
    page$block_d_eif <- if (is.na(blk$eif)) NA_character_ else as.character(first_date(blk$eif))
  }
  ft <- find_deposit_table(doc)
  pick <- ft$table; by <- ft$by
  if (is.null(pick)) {
    # fallback, never allowed to carry a test: the first table with a member
    # and a date in one row, looked for cell by cell
    for (tb in html_elements(doc, "table")) {
      ok <- FALSE
      for (tr in direct_rows(tb)) if (deposit_like(cell_text(html_elements(tr, xpath = "./td")))) { ok <- TRUE; break }
      if (ok) { pick <- tb; by <- paste0("fallback: first table with a member and a date (", ft$by, ")"); break }
    }
  }
  if (is.null(pick)) { page$table_found_by <- by; return(list(page = page, deposits = NULL)) }
  page$table_found_by <- by
  trs <- direct_rows(pick)
  hm <- NULL; n_hdr <- 0L; hdr_ix <- 0L
  for (k in seq_along(trs)) {
    hc <- txt(html_elements(trs[[k]], xpath = "./th|./td"))
    h <- deposit_header(hc)
    if (!is.null(h)) { hm <- h; n_hdr <- length(hc); hdr_ix <- k; break }
    if (length(hc) >= 2 && any(!is.na(iso3(hc)))) break            # data began: there is no header row
  }
  # which columns the header row names (an empty table can be told from an
  # unread one only where its header row was recognised)
  if (!is.null(hm)) page$header_cols <- paste(names(hm)[!is.na(unlist(hm))], collapse = ",")
  unread <- character(0)
  out <- lapply(seq_along(trs), function(k) {
    if (k == hdr_ix) return(NULL)
    tr <- trs[[k]]
    cells <- html_elements(tr, xpath = "./td")
    if (length(cells) < 2) return(NULL)
    ct <- cell_text(cells)
    if (!any(nzchar(ct))) return(NULL)
    h <- if (!is.null(hm) && length(ct) == n_hdr) hm else NULL
    # the member: the member column if the header names one, else a cell
    # that is a member's name and little else
    mem <- if (!is.null(h) && !is.na(h$member)) iso3(ct[h$member]) else member_cell(ct)
    mem <- mem[!is.na(mem)]
    all_d <- dates_in(ct)
    d_main <- as.Date(NA); basis <- NA_character_
    if (!is.null(h) && !is.na(h$date)) {
      d_main <- first_date(ct[h$date]); basis <- "date column"
      if (is.na(d_main) && length(all_d)) { d_main <- all_d[length(all_d)]; basis <- "another cell (the date column was empty)" }
    } else if (length(all_d) == 1) { d_main <- all_d[1]; basis <- "the only date on the row"
    } else if (length(all_d) > 1) { d_main <- all_d[length(all_d)]; basis <- sprintf("the last of %d dates on the row (no date column)", length(all_d)) }
    if (!length(mem) || is.na(d_main)) {
      unread <<- c(unread, sprintf("%s [%s]", substr(paste(ct, collapse = " | "), 1, 90),
                                   if (!length(mem)) "no member recognised" else "no date read"))
      return(NULL)
    }
    a <- html_element(tr, xpath = ".//a[contains(translate(@href, 'PDF', 'pdf'), '.pdf') or contains(@href, '/media/download/')]")
    has_a <- !inherits(a, "xml_missing")
    href <- if (has_a) abs_url(html_attr(a, "href")) else NA_character_
    # the document type: the type column if the header names one; else a cell
    # (or the link text) that names an act; never a bare "Download"
    cand <- c(if (!is.null(h) && !is.na(h$type)) ct[h$type],
              ct[is.na(member_cell(ct)) & !vapply(ct, is_date_cell, logical(1)) & nzchar(ct) & !grepl(NUM_RX, ct)],
              if (has_a) txt(a))
    cand <- cand[!is.na(cand) & nzchar(cand)]
    typed <- cand[!is.na(act_of(cand))]
    doc_type <- if (length(typed)) typed[1] else if (length(cand)) cand[1] else NA_character_
    bn <- if (is.na(href)) NA_character_ else basename(sub("[?#].*$", "", href))
    ts <- if (!is.na(bn) && grepl("\\.pdf$", bn, ignore.case = TRUE) && grepl("[0-9]{14}", bn))
      regmatches(bn, regexpr("[0-9]{14}", bn)) else NA_character_
    ts_fmt <- if (is.na(ts)) NA_character_ else {
      p <- as.POSIXct(ts, format = "%Y%m%d%H%M%S", tz = "UTC")
      if (is.na(p)) NA_character_ else format(p, "%Y-%m-%d %H:%M:%S")   # the portal's clock; its zone is not known
    }
    data.frame(page_detail_id = did, member = mem[1], d_rat = as.character(d_main), date_basis = basis,
               dates_in_row = paste(as.character(unique(all_d)), collapse = ";"),
               document_type = doc_type, act_type = act_of(doc_type),
               act_two_named = as.character(two_acts(doc_type)), pdf_url = href,
               upload_ts = ts_fmt, table_found_by = by,
               source_file = basename(file), capture_time = NA_character_,
               stringsAsFactors = FALSE)
  })
  out <- do.call(rbind, out[!vapply(out, is.null, logical(1))])
  page$n_member_rows <- as.character(if (is.null(out)) 0L else nrow(out))
  page$n_unread_rows <- as.character(length(unread))
  page$unread_rows <- if (length(unread)) paste(unread, collapse = " || ") else NA_character_
  list(page = page, deposits = if (is.null(out)) NULL else out[DEPOSIT_COLS])
}

# --- scope ----------------------------------------------------------------------------------------
build_scope <- function() {
  xw <- read_chr(XW_PATH)
  bk <- read_chr(BK_PATH)
  if (!"detail_id_source" %in% names(xw))
    xw$detail_id_source <- ifelse(is.na(xw$portal_detail_id), NA_character_, "seed")
  afas <- xw$instrument_id[floor(num_id(xw$instrument_id)) %in% 61]
  scope <- xw %>%
    filter(instrument_id %in% union(afas, bk$instrument_id)) %>%
    transmute(
      # the two label columns are text that no spreadsheet program can turn
      # into a number (61.10 must not become 61.1)
      corpus_label = paste("corpus", instrument_id),
      portal_label = ifelse(is.na(portal_id), NA_character_, paste("portal", portal_id)),
      instrument_id, portal_id, portal_detail_id, detail_id_source, short_title,
      in_dyad_file, in_backlog = instrument_id %in% bk$instrument_id,
      detail_url = ifelse(is.na(portal_detail_id), NA_character_,
                          sprintf("%s/agreement/detail/%s.html", BASE, portal_detail_id)),
      save_as = ifelse(is.na(portal_detail_id), "detail_<n>.html (n = the number in the status link)",
                       sprintf("detail_%s.html", portal_detail_id))) %>%
    arrange(num_id(instrument_id))
  # every title on file, for telling one instrument's page from another's:
  # HP's title where the instrument is in the dyad file, else the seed's
  ref <- data.frame(instrument_id = xw$instrument_id, title = xw$short_title,
                    detail_id = xw$portal_detail_id, d_sign = NA_character_, stringsAsFactors = FALSE)
  # the signing date on file: the corpus date, else the seed's (a title and a
  # signature date together tell one protocol of a series from the next)
  for (cc in c("d_adopt_corpus", "d_adopt_seed")) if (cc %in% names(xw)) ref$d_sign <- coalesce(ref$d_sign, as.character(strict_day(xw[[cc]])))
  if (file.exists(FINAL_PATH)) {
    fin <- readRDS(must_be_local(FINAL_PATH))
    tcol <- intersect(c("title_any", "instrument_name"), names(fin))
    if (length(tcol)) {
      ft <- fin[!duplicated(fin$instrument_id), ]
      t2 <- as.character(ft[[tcol[1]]])[match(ref$instrument_id, as.character(ft$instrument_id))]
      ref$title <- ifelse(is.na(t2), ref$title, t2)
    }
    if ("d_sign" %in% names(fin)) {
      ft <- fin[!duplicated(fin$instrument_id), ]
      ref$d_sign <- coalesce(ref$d_sign, as.character(as.Date(ft$d_sign))[match(ref$instrument_id, as.character(ft$instrument_id))])
    }
  }
  ref_t <- ref[!is.na(ref$title), c("instrument_id", "title", "d_sign")]
  ref_t$tokens <- lapply(ref_t$title, title_tokens)       # each title's words, worked out once
  list(scope = scope, bk = bk, afas = afas, ref = ref_t,
       ids_on_file = ref[!is.na(ref$detail_id), c("instrument_id", "detail_id")],
       portal_ids = xw[!is.na(xw$portal_id), c("instrument_id", "portal_id")])
}

# --- online run --------------------------------------------------------------------------------------
fallback_words <- function() sprintf("Fallback: save the pages listed in %s under %s/, list them in %s, and run `Rscript r10_portal_pilot.R`.",
                                     file.path(PORTAL_DIR, "pilot_scope.csv"), RAW, PROV_FILE)
readable_now <- function(files) {
  # of these saved pages, the ones that may be read: none under a hold unless
  # captured before it, and never one captured while the portal was reported
  # compromised
  if (!length(files)) return(files)
  hold <- read_hold(); windows <- read_windows(); ci <- capture_info(files)
  ok <- vapply(seq_len(nrow(ci)), function(i) {
    if (!is.null(hold)) {
      cd <- strict_date(ci$capture_date[i])
      if (!(!is.na(cd) && !is.na(hold$since) && cd < hold$since)) return(FALSE)
    }
    is.na(window_reason(ci$capture_date[i], ci$capture_instant[i], ci$capture_problem[i], windows))
  }, logical(1))
  files[ok]
}
run_online <- function(sc) {
  scope <- sc$scope
  if (!requireNamespace("httr", quietly = TRUE)) stop("httr is needed for the online mode")
  dir.create(RAW, showWarnings = FALSE, recursive = TRUE)
  today <- format(Sys.Date())
  net$done <- FALSE
  on.exit({
    # A run left by an R error or an interrupt, after a request was sent: the
    # request still in flight is put on the log, and the log is marked, so
    # that the one-hour wait starts as after any other early ending
    if (!isTRUE(net$done) && net$n > 0) {
      if (!is.null(net$pending))
        try(log_fetch(net$pending$url, "", net$pending$status, "the answer was not handled: the run was left by an error or an interrupt", ended_run = TRUE), silent = TRUE)
      try(end_run_mark("the run was left by an error or an interrupt"), silent = TRUE)
    }
    net$open <- FALSE; net$opening <- FALSE; release_lock()
  }, add = TRUE)
  # THE OPENING CHECKS. Each of them comes before the first request.
  # (0) the record files are read here as well as in main(): a call of this
  # function by hand stops on a damaged one before it asks anything
  read_prov(); read_fetch_log()
  # (1) A period of reported compromise that has not ended bars requests as a
  # hold does: a page fetched now would be refused as soon as it was saved.
  # "Not ended" is any row under which a fetch made at this moment would be
  # refused: no end on file, or an end that still lies ahead (a refuse_until
  # of today or later without the moment the hold was lifted)
  w_open <- read_windows()
  if (!is.null(w_open) && any(is.na(w_open$lifted_at) | w_open$lifted_at > Sys.time())) {
    ends <- w_open$lifted_at[!is.na(w_open$lifted_at) & w_open$lifted_at > Sys.time()]
    set_status(paste0("HOLD ", today, ": a period during which the portal was reported compromised has not ended on file (",
                      WINDOWS_FILE, " or ", REPO_WINDOWS, ": ",
                      if (length(ends)) paste0("its end, ", format(max(ends), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"), ", lies ahead; give the moment the hold was lifted in lifted_at_utc")
                      else "a row has no refuse_until and no lifted_at_utc",
                      "). No request is made until HP closes it there, or puts the hold back; --online was refused. Nothing was requested."))
    finish(3)
  }
  # (2) one online run at a time. The lock is taken BEFORE the log is read
  # for the wait and the gap, so that two runs cannot both read an old log
  if (!take_lock()) {
    set_status(paste0("WAIT ", today, ": another online run seems to be under way (", lock_dir(), " exists and is younger than a run can last). ",
                      "If no run is under way, remove that folder. Nothing was requested."))
    finish(4)
  }
  # (3) a saved first listing page that may not be read decides nothing, and
  # fetching beside it would leave the listing half read: said before anything is asked
  cf1 <- cached_file(listing_file(1))
  if (length(cf1) && !length(readable_now(file.path(RAW, cf1[1])))) {
    set_status(paste0("STOPPED ", today, ": the saved first listing page (", cf1[1], ") may not be read (captured while the portal was reported compromised, or without a capture date on record), so the listing cannot be fetched beside it. Set the file aside to have it fetched afresh. Nothing was requested."))
    finish(6)
  }
  # (4) a run that ended early is not repeated within the hour, and a new run
  # never starts sooner than the gap after the last request on record
  fl <- read_fetch_log()
  if (nrow(fl)) {
    as_time <- function(x) suppressWarnings(as.POSIXct(x, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"))
    ended <- fl[grepl("^yes", fl$ended_run, ignore.case = TRUE), , drop = FALSE]
    if (nrow(ended)) {
      t_end <- as_time(ended$fetch_time_utc[nrow(ended)])
      if (is.na(t_end)) {
        # the time of the last early stop cannot be read: the wait cannot be worked out, so no run starts
        set_status(paste0("WAIT ", today, ": the fetch log marks a run that ended early, but the time on that line cannot be read ('",
                          ended$fetch_time_utc[nrow(ended)], "'; it must be YYYY-MM-DDThh:mm:ssZ). No online run starts until ", FETCH_LOG,
                          " is put right. Nothing was requested."))
        finish(4)
      }
      if (as.numeric(difftime(Sys.time(), t_end, units = "secs")) < COOL_OFF) {
        why_end <- sub("^yes:? ?", "", ended$ended_run[nrow(ended)], ignore.case = TRUE)
        set_status(paste0("WAIT ", today, ": the last online run ended early at ", ended$fetch_time_utc[nrow(ended)], " (",
                          if (nzchar(why_end)) why_end else ended$outcome[nrow(ended)], "). No new online run before ",
                          format(t_end + COOL_OFF, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"), ". Nothing was requested."))
        finish(4)
      }
    }
    # The gap across runs counts from the log's last line. A time that cannot
    # be read, or one that lies ahead of the clock, would make the gap unknown
    # (or the script sleep without a word): no run starts until the log is right
    t_last <- as_time(fl$fetch_time_utc[nrow(fl)])
    ahead <- if (is.na(t_last)) NA_real_ else as.numeric(difftime(t_last, Sys.time(), units = "secs"))
    if (is.na(t_last) || ahead > 5) {
      set_status(paste0("STOPPED ", today, ": the last line of ", FETCH_LOG, " carries a time that ",
                        if (is.na(t_last)) sprintf("cannot be read ('%s'; it must be YYYY-MM-DDThh:mm:ssZ)", fl$fetch_time_utc[nrow(fl)])
                        else sprintf("lies %d seconds ahead of this machine's clock ('%s')", as.integer(round(ahead)), fl$fetch_time_utc[nrow(fl)]),
                        ", so the gap since the last request cannot be kept. No online run starts until the log (or the clock) is put right. Nothing was requested."))
      finish(7)
    }
    # the log keeps whole seconds: the last answer may be up to a second later than its line says
    net$last <- max(net$last, t_last + 1)
  }
  net$opening <- TRUE
  robots_url <- paste0(BASE, "/robots.txt")
  # (5) reachability and robots.txt: one request, which the run needs anyway
  r <- polite_get(robots_url); hops <- 0L; cur <- robots_url
  while (isTRUE(r$ok) && r$status %in% REDIRECTS && hops < MAX_HOPS) {
    target <- redirect_target(r, cur)
    if (is.na(target) || !same_host(target)) {
      log_fetch(cur, "", r$status, paste("redirect away from the host, not followed:", r$location), ended_run = TRUE)
      set_status(paste0("STOPPED ", today, ": robots.txt on ", HOST, " redirects away from the host (", r$location,
                        "). Not followed; pilot not run; no other route tried."))
      finish(5)
    }
    if (!grepl("robots[^/]*\\.txt$", url_path(canonical(target)), ignore.case = TRUE)) {
      # the opening checks have not passed yet: nothing but a robots file (a
      # text file with "robots" in its name) is asked for
      log_fetch(cur, "", r$status, paste("redirect to an address that is not a robots file, not followed:", canonical(target)), ended_run = TRUE)
      set_status(paste0("STOPPED ", today, ": robots.txt on ", HOST, " redirects to an address that is not a robots file (", canonical(target),
                        "). Not followed, so its rules are unknown. Pilot not run; no other route tried."))
      finish(5)
    }
    log_fetch(cur, "", r$status, paste("redirect to", canonical(target)))
    cur <- canonical(target); hops <- hops + 1L
    r <- polite_get(cur)
  }
  if (isTRUE(r$skipped) && identical(net$halt, "a hold is in force")) {
    hf <- if (file.exists(HOLD_FILE)) HOLD_FILE else REPO_HOLD
    set_status(paste0(hold_words(read_hold(hf)), " No request is made while ", hf,
                      " exists (redirecting the script's directories does not lift it); --online was refused. Pilot not run.",
                      earlier_record()))
    finish(3)
  }
  if (isTRUE(r$skipped)) {
    # robots.txt redirects to an address already asked for in this run (a
    # circle): the site answered, its rules are unknown. No request was sent
    # for this step, so no line claims one
    end_run_mark("robots.txt redirects in a circle")
    set_status(paste0("STOPPED ", today, ": robots.txt on ", HOST, " redirects in a circle (", cur,
                      " was already asked for in this run), so its rules are unknown. Pilot not run; no other route tried."))
    finish(5)
  }
  if (!isTRUE(r$ok)) {
    # a refusal by this environment's own proxy never reached the site: it is
    # logged, but it does not start the one-hour wait that a refusal by the
    # site does (see proxy_refusal). Any other failure counts as a failed
    # request and starts the wait
    by_proxy <- proxy_refusal(r$error)
    log_fetch(cur, "", NA, paste0("failed: ", r$error, if (by_proxy) " (refused by this environment's proxy; the site was not contacted)"
                                  else if (grepl("proxy|CONNECT", r$error, ignore.case = TRUE)) " (an error at the proxy; whether the site was contacted is not known)" else ""),
              ended_run = !by_proxy)
    set_status(paste0("BLOCKED ", today, ": ", HOST, " cannot be reached from this environment (", r$error,
                      if (by_proxy) "; the environment's own proxy refuses the host, so the site was not contacted" else "",
                      "). Pilot not run; no other route tried. ", fallback_words()))
    finish(4)
  }
  st <- r$status
  if (st %in% c(404, 410)) {
    # the answer itself is kept, so that "the site has no robots.txt" can be checked later
    dir.create(REJECTED, showWarnings = FALSE, recursive = TRUE)
    writeBin(r$body, file.path(REJECTED, "robots_not_found.html"))
    log_fetch(cur, "_rejected/robots_not_found.html", st, "no robots.txt on the site: no rules", r$content_type, length(r$body),
              unname(tools::md5sum(file.path(REJECTED, "robots_not_found.html"))))
    net$rules <- list(disallow = character(0), crawl_delay = NA_real_)
  } else if (st != 200) {
    log_fetch(cur, "", st, "robots.txt not obtained", r$content_type, length(r$body), ended_run = TRUE)
    set_status(paste0("BLOCKED ", today, ": ", HOST, " did not serve robots.txt to this client (HTTP ", st,
                      "). Pilot not run; no other route tried. ", fallback_words()))
    finish(4)
  } else {
    rules <- parse_robots(r$body)
    first <- unlist(strsplit(ascii_text(r$body[seq_len(min(length(r$body), 2000))]), "\r\n|\r|\n"))
    first <- trimws(first); first <- first[nzchar(first)]
    not_robots <-
      if (!is.na(r$content_type) && grepl("html", r$content_type, ignore.case = TRUE)) "it was served as HTML"
      else if (any(grepl("^<", head(first, 20)))) "it is a page of markup"
      else if (!is.na(rules$problem)) rules$problem
      else if (rules$n_lines > 0 && rules$n_directives == 0) "it holds text but not one robots directive"
      else NA_character_
    if (!is.na(not_robots)) {
      log_fetch(cur, "", st, paste("rejected as robots.txt:", not_robots), r$content_type, length(r$body), ended_run = TRUE)
      set_status(paste0("STOPPED ", today, ": what ", HOST, " served as robots.txt cannot be read as one (", not_robots,
                        "), so its rules are unknown. Pilot not run."))
      finish(5)
    }
    writeBin(r$body, file.path(RAW, "robots.txt"))
    log_fetch(cur, "robots.txt", st, "saved", r$content_type, length(r$body),
              unname(tools::md5sum(file.path(RAW, "robots.txt"))))
    net$rules <- rules
  }
  cat(sprintf("robots.txt: %d disallow rule(s) apply; crawl delay %s.\n", length(net$rules$disallow),
              if (is.na(net$rules$crawl_delay)) "not set" else paste(net$rules$crawl_delay, "s")))
  if (!is.na(net$rules$crawl_delay)) {
    if (net$rules$crawl_delay > MAX_CRAWL_DELAY) {
      end_run_mark("robots.txt asks for a longer delay than this script will wait")
      set_status(paste0("STOPPED ", today, ": robots.txt on ", HOST, " asks for ", net$rules$crawl_delay,
                        " s between requests, more than this script will wait (", MAX_CRAWL_DELAY, " s). Pilot not run."))
      finish(5)
    }
    net$gap <- max(MIN_GAP, net$rules$crawl_delay)
  }
  if (!robots_allows(url_path(listing_url(1)), net$rules) || !robots_allows("/agreement/detail/1.html", net$rules)) {
    end_run_mark("robots.txt disallows the pages the pilot needs")
    set_status(paste0("STOPPED ", today, ": robots.txt on ", HOST, " disallows the pages the pilot needs for this agent. Pilot not run."))
    finish(5)
  }
  # the opening checks have passed: from here on pages may be asked for
  net$opening <- FALSE; net$open <- TRUE
  # 1. the listing: page 1, whose pager gives the last page, then the others
  res <- c("listing 1" = fetch_page(listing_url(1), listing_file(1), "listing"))
  n_pages <- 1L
  cf <- cached_file(listing_file(1))
  if (length(cf) && !length(readable_now(file.path(RAW, cf[1])))) {
    # (cannot happen for a page saved before this run: checked at the opening;
    # kept for a first page that this very run could not date)
    net$halt <- sprintf("the saved first listing page (%s) may not be read (captured while the portal was reported compromised, or without a capture date on record), so the listing was not fetched; set the file aside to have it fetched afresh",
                        cf[1])
    net$halt_kind <- "content"; end_run_mark(net$halt)
  } else if (length(cf)) {
    d1 <- html_doc(file.path(RAW, cf[1]))
    last <- if (is.null(d1)) NA_integer_ else pager_of(d1)$last
    if (!is.na(last)) n_pages <- last
  }
  if (n_pages > MAX_LISTING_PAGES) {
    net$halt <- sprintf("the pager shows %d listing pages, more than this run will fetch (%d)", n_pages, MAX_LISTING_PAGES)
    net$halt_kind <- "content"; n_pages <- 1L; end_run_mark(net$halt)
  }
  for (n in seq_len(n_pages)[-1]) res[paste("listing", n)] <- fetch_page(listing_url(n), listing_file(n), "listing")
  # 2. the detail page of every pilot instrument whose id is on file
  for (i in which(!is.na(scope$portal_detail_id)))
    res[scope$instrument_id[i]] <- fetch_page(scope$detail_url[i],
                                               sprintf("detail_%s.html", scope$portal_detail_id[i]), "detail")
  # 3. once: the pilot instruments without an id on file, through the listing
  # row that carries their title (a row's printed number is its place in
  # today's listing, not a key, so the number alone is not followed)
  lf <- readable_now(list.files(RAW, pattern = "^listing.*\\.html?$", full.names = TRUE, ignore.case = TRUE))
  ls <- do.call(rbind, lapply(lf, function(f) tryCatch(parse_listing(f)$rows, error = function(e) NULL)))
  need <- scope$instrument_id[is.na(scope$portal_detail_id)]
  if (!is.null(ls) && length(need)) {
    rt <- ref_tokens(sc$ref)
    for (id in need) {
      me <- match(id, sc$ref$instrument_id)
      if (is.na(me) || !length(rt[[me]])) next
      mine <- vapply(seq_len(nrow(ls)), function(k) {
        tk <- title_tokens(ls$title[k])
        length(tk) >= 2 && mean(rt[[me]] %in% tk) >= 0.8 && identical(title_owner(ls$title[k], sc$ref, rt, ls$d_signature[k]), id)
      }, logical(1))
      hit <- unique(ls$detail_id_page[mine & !is.na(ls$detail_id_page)])
      if (length(hit) == 1 && !hit %in% sc$ids_on_file$detail_id)
        res[id] <- fetch_page(sprintf("%s/agreement/detail/%s.html", BASE, hit), sprintf("detail_%s.html", hit), "detail")
    }
  }
  # 4. the portal's own explanatory notes (what its columns and dates mean), once
  res["explanatory notes"] <- fetch_page(paste0(BASE, NOTES_PATH), NOTES_FILE, "notes")
  tb <- table(sub(":.*$", "", res))
  cat(sprintf("Requests made: %d. Outcomes: %s.%s\n", net$n,
              paste(sprintf("%s %d", names(tb), as.integer(tb)), collapse = "; "),
              if (is.na(net$halt)) "" else paste0(" Requests ended early: ", net$halt, ".")))
  net$done <- TRUE
  invisible(res)
}

# --- the pilot --------------------------------------------------------------------------------------
main <- function(args = commandArgs(trailingOnly = TRUE)) {
  known <- c("--online", "--offline", "--scope", "--paths")
  bad <- setdiff(args, known)
  if (length(bad)) {
    cat(sprintf("Unknown argument(s): %s. Use --online, --offline (the default), --scope or --paths. Nothing was done.\n",
                paste(sprintf("'%s'", bad), collapse = " ")))
    finish(2)
  }
  if (sum(known %in% args) > 1) {
    cat("--online, --offline, --scope and --paths cannot be combined. Nothing was done.\n")
    finish(2)
  }
  if ("--paths" %in% args) {
    # where the script looks, and whether a hold is seen from here. Reads no
    # input, writes nothing, asks nothing of the site
    cat(sprintf("script folder: %s\nworking folder: %s\nhold file (working folders): %s\nhold file (the script's repository): %s\nhold seen: %s\nperiod files: %s | %s\n",
                REPO_DIR, getwd(), HOLD_FILE, REPO_HOLD, network_hold(), WINDOWS_FILE, REPO_WINDOWS))
    finish(0)
  }
  # every file is a local file: a folder or an input given as an address would be fetched by R's own readers
  cfg <- c(PORTAL_DIR, REVIEW_DIR, RAW, XW_PATH, BK_PATH, FINAL_PATH, JOINT_PATH, FETCH_LOG, PROV_FILE, WINDOWS_FILE, HOLD_FILE, STATUS_FILE, LOG_FILE)
  if (any(vapply(cfg, is_address, logical(1)))) {
    cat(sprintf("A folder or an input is given as an address (%s). This script reads local files only. Nothing was done.\n",
                paste(cfg[vapply(cfg, is_address, logical(1))], collapse = ", ")))
    finish(2)
  }
  # the inputs are looked for from the working folder: started anywhere else,
  # the script says so and writes nothing there
  missing_in <- c(XW_PATH, BK_PATH)[!file.exists(c(XW_PATH, BK_PATH))]
  if (length(missing_in)) {
    cat(sprintf("Not found from the working folder (%s): %s. Run the script from the repository root. Nothing was done.\n",
                getwd(), paste(missing_in, collapse = ", ")))
    finish(2)
  }
  ONLINE <- "--online" %in% args
  dir.create(RAW, showWarnings = FALSE, recursive = TRUE)
  dir.create(REVIEW_DIR, showWarnings = FALSE, recursive = TRUE)
  seed_log()
  net_reset()
  today <- format(Sys.Date())

  sc <- build_scope(); scope <- sc$scope; bk <- sc$bk; ref <- sc$ref
  write.csv(scope, file.path(PORTAL_DIR, "pilot_scope.csv"), row.names = FALSE, na = "")
  cat(sprintf("Pilot scope: %d instrument(s) (%d AFAS family, %d in the backlog); detail-page id on file for %d (%s), not on file for %d (%s).\n",
              nrow(scope), sum(scope$instrument_id %in% sc$afas), sum(scope$in_backlog),
              sum(!is.na(scope$portal_detail_id)),
              paste(sprintf("%s %d", names(table(scope$detail_id_source)), as.integer(table(scope$detail_id_source))), collapse = ", "),
              sum(is.na(scope$portal_detail_id)),
              paste(scope$instrument_id[is.na(scope$portal_detail_id)], collapse = ", ")))
  if ("--scope" %in% args) finish(0)

  # the hold comes before anything else
  hold <- read_hold()
  if (!is.null(hold) && ONLINE) {
    set_status(paste0(hold_words(hold), " No request is made while ", HOLD_FILE, " exists; --online was refused. Pilot not run.",
                      earlier_record()))
    finish(3)
  }
  # the record files (the periods of reported compromise, the capture dates of
  # hand-saved pages) are read BEFORE any request: a run that cannot read
  # them stops here, having asked nothing of the site
  bad_input <- function(e) {
    set_status(paste0("STOPPED ", today, ": ", if (is.null(e$file)) PROV_FILE else e$file, " cannot be read: ", conditionMessage(e),
                      ". No page was read", if (!ONLINE) "" else if (net$n > 0) sprintf("; %d request(s) had been made before this was found", net$n)
                      else " and no request was made", ".", drop_results()))
    finish(7)
  }
  windows <- tryCatch(read_windows(), r10_input = bad_input)
  tryCatch(read_prov(), r10_input = bad_input)
  tryCatch(read_fetch_log(), r10_input = bad_input)
  if (ONLINE) tryCatch(run_online(sc), r10_input = bad_input)

  all_files <- list.files(RAW, pattern = "^(listing.*|detail_[0-9]+)\\.html?$", full.names = TRUE,
                          ignore.case = TRUE)
  ci <- tryCatch(capture_info(all_files), r10_input = bad_input)
  # which saved pages may be read: under a hold, only pages captured before
  # it; and never a page captured inside a period of reported compromise
  why_not <- rep(NA_character_, nrow(ci))
  if (!is.null(hold)) {
    cd <- strict_date(ci$capture_date)
    no <- !(!is.na(cd) & !is.na(hold$since) & cd < hold$since)
    why_not[no] <- ifelse(is.na(cd[no]), ifelse(is.na(ci$capture_problem[no]), "no capture date", ci$capture_problem[no]),
                          paste0("captured ", ci$capture_date[no], ", not before the hold"))
  }
  for (i in which(is.na(why_not)))
    why_not[i] <- window_reason(ci$capture_date[i], ci$capture_instant[i], ci$capture_problem[i], windows)
  excluded <- sprintf("%s (%s)", ci$file[!is.na(why_not)], why_not[!is.na(why_not)])
  all_files <- all_files[is.na(why_not)]; ci <- ci[is.na(why_not), , drop = FALSE]
  if (!length(all_files) && !is.null(hold)) {
    set_status(paste0(hold_words(hold), " No request is made, and a saved page is read only if its capture date on record (the script's own fetch log, or ",
                      PROV_FILE, " for a hand-saved page, as YYYY-MM-DD) is before that day; ",
                      if (length(excluded)) sprintf("%d saved page(s) are present and none qualifies: %s", length(excluded),
                                                    paste(head(excluded, 6), collapse = "; "))
                      else paste0("no saved page is present under ", RAW, "/"),
                      ". Pilot not run.", drop_results(), earlier_record()))
    finish(3)
  }
  if (length(all_files) == 0) {
    if (ONLINE && !is.na(net$halt)) {
      if (identical(net$halt_kind, "content")) {
        # the site answered; what it served could not be used. Not a block.
        set_status(paste0("STOPPED ", today, ": ", HOST, " answered, but the online run ended before any usable page was saved (",
                          net$halt, "). What was served is kept under ", REJECTED, "/ and every request is in ", FETCH_LOG,
                          ". Pilot not run; no other route tried.", drop_results()))
        finish(6)
      }
      set_status(paste0("BLOCKED ", today, ": the online run ended before any page was saved (", net$halt,
                        "). Pilot not run; no other route tried.", drop_results(), " ", fallback_words()))
      finish(4)
    }
    set_status(paste0("NOT RUN ", today, ": ",
                      if (length(excluded)) sprintf("%d saved page(s) are present under %s/ and none may be read: %s", length(excluded), RAW,
                                                    paste(head(excluded, 6), collapse = "; "))
                      else paste0("no saved page is present under ", RAW, "/ (", if (ONLINE) "nothing could be fetched" else "offline", ")"),
                      ". Save the pages listed in ", file.path(PORTAL_DIR, "pilot_scope.csv"),
                      " there (listing pages as listing_*.html, detail pages as detail_<n>.html), list them in ", PROV_FILE,
                      " with the day each was captured, and run `Rscript r10_portal_pilot.R`.", drop_results(), earlier_record()))
    finish(6)
  }
  listing_files <- all_files[grepl("^listing", basename(all_files), ignore.case = TRUE)]
  detail_files <- all_files[grepl("^detail_", basename(all_files), ignore.case = TRUE)]
  twice <- basename(detail_files[duplicated(detail_id_of(detail_files))])
  detail_files <- detail_files[!duplicated(detail_id_of(detail_files))]   # detail_5.htm beside detail_5.html
  undated <- ci$file[is.na(ci$capture_date)]
  ctime <- setNames(ci$capture_time, ci$file)

  checks <- list()
  add_check <- function(test, instrument_id, member, expected, scraped, result, note)
    checks[[length(checks) + 1]] <<- data.frame(test = test, instrument_id = as.character(instrument_id),
      member = as.character(member), expected = as.character(expected), scraped = as.character(scraped),
      result = result, note = note, stringsAsFactors = FALSE)
  T1 <- "1 backlog (table) reproduced exactly"; T2 <- "2 backlog (notes) compared"
  T3 <- "3 status and EIF date vs HP"; T4 <- "4 eif_clause_text captured"
  TX <- "crosswalk"; TA <- "act type vs Document Type"; TC <- "consent_act vs record type (informational)"
  TJ <- "joint instrument"; TU <- "upload stamp"; TP <- "page could not be read"
  TB <- "backlog hold vs portal (informational)"
  TI <- "portal: listing row vs detail page (informational)"
  TL <- "portal: listing row's deposit list vs detail table (informational)"

  # one file that cannot be parsed must not stop the run
  safe <- function(f, fun) tryCatch(fun(f), error = function(e) {
    add_check(TP, NA, NA, "a readable page", basename(f), "not tested",
              sprintf("the file could not be parsed (%s)", gsub("\\s+", " ", conditionMessage(e))))
    NULL
  })
  lp <- lapply(listing_files, safe, fun = parse_listing)
  listing <- do.call(rbind, lapply(lp, function(x) x$rows))
  if (is.null(listing)) listing <- empty_df(LISTING_COLS)
  ldep <- do.call(rbind, lapply(lp, function(x) x$deposits))
  if (is.null(ldep)) ldep <- empty_df(LDEP_COLS)
  # a row of a listing table that could not be read is said, not passed over
  n_l_unread <- 0L
  for (i in seq_along(lp)) for (u in lp[[i]]$unread) {
    n_l_unread <- n_l_unread + 1L
    add_check(TP, NA, NA, "every row of the listing table read", paste0(basename(listing_files[i]), ": ", u), "not tested",
              "a row of a listing table could not be read")
  }
  pd <- lapply(detail_files, safe, fun = parse_detail)
  pages <- do.call(rbind, lapply(pd, function(x) x$page))
  if (is.null(pages)) pages <- empty_df(PAGE_COLS)
  deposits <- do.call(rbind, lapply(pd, function(x) x$deposits))
  if (is.null(deposits)) deposits <- empty_df(DEPOSIT_COLS)
  listing$capture_time <- unname(ctime[listing$source_file])
  pages$capture_time <- unname(ctime[pages$source_file])
  deposits$capture_time <- unname(ctime[deposits$source_file])

  # ---- listing rows -> pilot instruments (this is the crosswalk under test) ----
  # A row is matched on the detail-page id where one is on file and a row
  # carries it; otherwise on its TITLE (the row whose title is this
  # instrument's and no other's). The number the page prints is compared and
  # reported, but it never matches a row by itself: it is the row's place in
  # today's listing and moves when the Secretariat adds an instrument. A row is
  # refused when its id belongs to another instrument or its title is another
  # instrument's
  listing <- listing[order(-num_id(listing$n_fields)), , drop = FALSE]            # the fuller copy of a row first
  listing <- listing[!duplicated(listing[c("portal_id_page", "detail_id_page", "title")]), , drop = FALSE]
  rownames(listing) <- NULL
  owner_of <- function(did) sc$ids_on_file$instrument_id[sc$ids_on_file$detail_id %in% did]
  rt <- ref_tokens(ref)
  # The detail page a row names: its visible link; where the row shows none
  # (a terminated instrument), the id in its commented-out "Detail" cell. That
  # id is COMPARED with an id on file and recorded; it is not followed (the
  # online mode asks only for pages a row links to visibly, or whose id is on
  # file).
  listing$row_did <- coalesce(listing$detail_id_page, listing$detail_id_commented)
  # the instrument on file that each row's title and signature date name, if they name one
  tf <- lapply(seq_len(nrow(listing)), function(k) title_owner(listing$title[k], ref, rt, listing$d_signature[k], closeness = TRUE))
  listing$title_owner <- vapply(tf, function(x) x$owner, character(1))
  # A row whose signature date was not read, and whose title the listing also
  # shows under another date: the words alone do not say which instrument it
  # is, so it names none
  namesakes <- namesakes_of(listing$title, listing$d_signature, ref, rt)
  for (k in which(is.na(listing$d_signature) & listing$title_owner %in% namesakes)) {
    add_check(TX, listing$title_owner[k], NA, "a signature date on the row", coalesce(listing$portal_id_page[k], "no number"), "not tested",
              sprintf("a listing row carries this instrument's title ('%s') but its signature date was not read, and the listing shows the same title on a row signed another day; the row is not matched by its title",
                      substr(coalesce(listing$title[k], ""), 1, 70)))
    listing$title_owner[k] <- NA_character_
  }
  # One instrument, one row. A supplementary agreement signed the same day
  # carries its parent's title inside its own, so two rows can name one
  # instrument: the row whose title is the closer one keeps it (first the one
  # that carries more of the instrument's title, then the one with fewer
  # words of its own), and the other is marked as containing that title
  listing$title_contains <- rep(NA_character_, nrow(listing))
  s1_row <- vapply(tf, function(x) x$s1, numeric(1)); s2_row <- vapply(tf, function(x) x$s2, numeric(1))
  for (o in unique(listing$title_owner[!is.na(listing$title_owner) & duplicated(listing$title_owner)])) {
    k <- which(listing$title_owner %in% o)
    best <- k[s1_row[k] == max(s1_row[k])]; best <- best[s2_row[best] == max(s2_row[best])]
    if (length(best) == 1) { listing$title_contains[setdiff(k, best)] <- o; listing$title_owner[setdiff(k, best)] <- NA_character_ }
  }
  inst <- scope %>% select(instrument_id, portal_id, detail_id_on_file = portal_detail_id,
                           detail_id_source, short_title)
  ix <- rep(NA_integer_, nrow(inst)); how <- rep(NA_character_, nrow(inst)); row_title <- rep(NA_character_, nrow(inst))
  for (i in seq_len(nrow(inst))) {
    id <- inst$instrument_id[i]
    by_id <- if (is.na(inst$detail_id_on_file[i])) integer(0) else
      which(listing$row_did %in% inst$detail_id_on_file[i])
    by_num <- if (is.na(inst$portal_id[i])) integer(0) else which(listing$portal_id_page %in% inst$portal_id[i])
    foreign <- function(k) { o <- owner_of(listing$row_did[k]); length(o) > 0 && !id %in% o }
    pick <- NA_integer_; via_how <- NA_character_
    if (length(by_id) >= 1) {
      # among the rows with this id: the one that prints the instrument's
      # number, then the fullest
      pref <- by_id[order(!(listing$portal_id_page[by_id] %in% inst$portal_id[i]), -num_id(listing$n_fields[by_id]))]
      pick <- pref[1]
      via_how <- if (is.na(listing$detail_id_page[pick])) "detail-page id (the row shows no link; the id stands in its commented-out Detail cell)"
                 else "detail-page id"
      if (length(by_id) > 1)
        add_check(TX, id, NA, "one listing row", sprintf("%d rows link to detail %s", length(by_id), inst$detail_id_on_file[i]),
                  "listed", sprintf("more than one listing row carries this detail-page id; the one printing %s (or the fullest) is used", inst$portal_id[i]))
    } else {
      by_title <- which(listing$title_owner %in% id)
      if (length(by_title)) by_title <- by_title[!vapply(by_title, foreign, logical(1))]
      if (length(by_title) > 1 && any(by_title %in% by_num)) by_title <- intersect(by_title, by_num)
      if (length(by_title) == 1) {
        pick <- by_title; via_how <- if (pick %in% by_num) "title (the row also prints the portal number on file)" else "title"
        if (!is.na(inst$detail_id_on_file[i]))
          add_check(TX, id, NA, inst$detail_id_on_file[i],
                    if (!is.na(listing$detail_id_page[pick])) listing$detail_id_page[pick]
                    else if (!is.na(listing$detail_id_commented[pick])) sprintf("no link on the row; its commented-out Detail cell names detail %s", listing$detail_id_commented[pick])
                    else "no link on the row",
                    "DIFFERS", "the row carrying this instrument's title names a detail page other than the one on file; both ids are kept")
      } else if (length(by_title) > 1)
        add_check(TX, id, NA, "one listing row", sprintf("%d rows carry this instrument's title", length(by_title)),
                  "not tested", "ambiguous: several listing rows carry this instrument's title and no detail-page id on file chooses between them")
      # rows that print the number on file and were not taken: said, not used
      for (k in setdiff(by_num, pick[!is.na(pick)])) {
        if (foreign(k)) {
          add_check(TX, id, NA, "this instrument's row", paste("detail", listing$row_did[k]),
                    "DIFFERS", sprintf("a row prints portal number %s but its detail-page id is on file for %s; it is not used for this instrument",
                                       inst$portal_id[i], paste(unique(owner_of(listing$row_did[k])), collapse = ", ")))
        } else {
          tv <- identify_title(listing$title[k], id, ref, listing$d_signature[k], namesakes = namesakes)
          add_check(TX, id, NA, ref$title[match(id, ref$instrument_id)], listing$title[k],
                    if (tv$verdict == "contradicted") "DIFFERS" else "not tested",
                    sprintf("a row prints portal number %s but %s; it is not used (the printed number is a row's place in today's listing, not a key)",
                            inst$portal_id[i],
                            if (tv$verdict == "contradicted") paste0("carries another instrument's title (", tv$note, ")")
                            else paste0("its title cannot be confirmed as this instrument's (", tv$note, ")")))
        }
      }
    }
    if (!is.na(pick)) {
      tv <- identify_title(listing$title[pick], id, ref, listing$d_signature[pick], namesakes = namesakes)
      # a row reached through an id on file is this instrument's row only if
      # no other row carries the closer title: a wrong id on file must not
      # make a same-day sibling pass for the instrument
      if (tv$verdict == "confirmed" && listing$title_contains[pick] %in% id) {
        closer <- which(listing$title_owner %in% id)
        tv <- list(verdict = "unclear", heading = listing$title[pick], against = TRUE,
                   note = sprintf("'%s' carries this instrument's title inside its own, but another row of the listing carries the closer title%s",
                                  substr(coalesce(listing$title[pick], ""), 1, 70),
                                  if (length(closer)) sprintf(" (portal %s, '%s')", paste(coalesce(listing$portal_id_page[closer], "?"), collapse = ", "),
                                                              substr(coalesce(listing$title[closer[1]], ""), 1, 70)) else ""))
      }
      row_title[i] <- tv$verdict
      if (tv$verdict == "contradicted") {
        add_check(TX, id, NA, ref$title[match(id, ref$instrument_id)], listing$title[pick], "DIFFERS",
                  sprintf("the listing row matched by its %s carries another instrument's title (%s); the row is not used", via_how, tv$note))
        pick <- NA_integer_; via_how <- NA_character_
      }
    }
    if (!is.na(pick) && !row_title[i] %in% "confirmed")
      add_check(TX, id, NA, ref$title[match(id, ref$instrument_id)], listing$title[pick], "not tested",
                sprintf("the listing row matched by its %s could not be confirmed as this instrument's by its title and signature date (%s); it is kept for the record and carries no test",
                        via_how, tv$note))
    if (!is.na(pick)) {
      pg <- listing$portal_id_page[pick]; on_file <- inst$portal_id[i]
      add_check(TX, id, NA, coalesce(on_file, "none on file"), pg,
                if (is.na(pg)) "not tested" else if (is.na(on_file)) "listed" else if (identical(pg, on_file)) "same" else "DIFFERS",
                if (is.na(pg)) "portal number not read on the listing row"
                else if (is.na(on_file)) "no portal number on file; the number printed on this instrument's row is shown"
                else sprintf("portal number on file vs the number printed today on this instrument's row (matched by its %s)", via_how))
      d_file <- ref$d_sign[match(id, ref$instrument_id)]; d_row <- listing$d_signature[pick]
      add_check(TX, id, NA, coalesce(d_file, "none on file"), coalesce(d_row, "not read"),
                if (is.na(d_row) || is.na(d_file)) "not tested" else if (identical(d_row, d_file)) "same" else "DIFFERS",
                "signing date on file vs the signature date on this instrument's listing row")
      others <- setdiff(by_num, pick)
      if (length(by_id) >= 1 && length(others)) {
        # whose row prints the number that is on file for this instrument?
        o_id <- vapply(others, function(k) { o <- unique(c(owner_of(listing$row_did[k]), listing$title_owner[k])); o <- o[!is.na(o)]
                                             if (length(o)) paste0("corpus ", paste(o, collapse = "/")) else "an instrument not on file" }, character(1))
        whose <- paste(sprintf("%s ('%s')", o_id, substr(coalesce(listing$title[others], "no title"), 1, 70)), collapse = "; ")
        add_check(TX, id, NA, sprintf("detail %s", inst$detail_id_on_file[i]),
                  paste("detail", paste(unique(coalesce(listing$row_did[others], "no link")), collapse = ", ")),
                  if (identical(pg, on_file)) "DIFFERS" else "listed",
                  if (identical(pg, on_file)) sprintf("another listing row prints portal number %s but links to a different detail page: the row of %s", on_file, whose)
                  else sprintf("portal number %s, on file for this instrument, is printed today on the row of %s", on_file, whose))
      }
    }
    ix[i] <- pick; how[i] <- via_how
  }
  lst <- listing[ix, , drop = FALSE]; rownames(lst) <- NULL
  inst <- bind_cols(inst, lst) %>%
    mutate(listing_row = !is.na(ix), matched_by = how, title_vs_file = row_title,
           portal_detail_id = coalesce(detail_id_on_file, detail_id_page),
           status_norm = status_of(status_text))

  # ---- detail pages -> instruments ----
  # the id on file decides; a listing link can only claim a page whose id is
  # on file for nobody
  lk <- inst %>% filter(!is.na(detail_id_on_file)) %>%
    transmute(page_detail_id = detail_id_on_file, instrument_id,
              attributed_by = paste0("id on file (", detail_id_source, ")"))
  via <- inst %>% filter(!is.na(detail_id_page), is.na(detail_id_on_file) | detail_id_page != detail_id_on_file) %>%
    transmute(page_detail_id = detail_id_page, instrument_id,
              attributed_by = as.character(ifelse(is.na(detail_id_on_file), "listing link",
                                                  paste0("listing link (the id on file is ", detail_id_on_file, ")"))))
  taken <- via$page_detail_id %in% sc$ids_on_file$detail_id
  for (k in which(taken))
    add_check(TX, via$instrument_id[k], NA, "a page of its own", paste("detail", via$page_detail_id[k]), "DIFFERS",
              sprintf("the listing row matched to this instrument links to detail %s, whose id is on file for %s; that page stays with the id's holder",
                      via$page_detail_id[k], paste(owner_of(via$page_detail_id[k]), collapse = ", ")))
  lk <- bind_rows(lk, via[!taken, , drop = FALSE])
  amb <- unique(lk$page_detail_id[duplicated(lk$page_detail_id)])
  for (a in amb)
    add_check(TX, paste(lk$instrument_id[lk$page_detail_id == a], collapse = " / "), NA, "one instrument per detail page",
              paste("detail", a), "DIFFERS", "one detail-page id is claimed by more than one pilot instrument; its page is not used")
  lk <- lk[!lk$page_detail_id %in% amb, , drop = FALSE]
  pages <- pages %>% left_join(lk, by = "page_detail_id")
  # whose page is it? The headings the page shows, the title its source
  # carries in a commented-out block, else the listing row that links to it
  pt <- lapply(seq_len(nrow(pages)), function(i) {
    if (is.na(pages$instrument_id[i])) return(list(verdict = NA_character_, note = NA_character_, heading = NA_character_, against = FALSE))
    vis <- if (is.na(pages$page_titles[i])) character(0) else strsplit(pages$page_titles[i], " | ", fixed = TRUE)[[1]]
    identify_title(c(vis, pages$block_title[i]), pages$instrument_id[i], ref,
                   c(rep(NA_character_, length(vis)), pages$block_d_signature[i]), namesakes = namesakes,
                   own_title = c(rep(FALSE, length(vis)), TRUE))
  })
  pages$title_on_page <- vapply(pt, function(x) x$verdict, character(1))
  pages$title_note <- vapply(pt, function(x) x$note, character(1))
  # A page that says itself which page it is (the feed link in its source
  # carries its id) must say the id its file is named after: a page saved by
  # hand under another page's name is not read as that page
  misnamed <- !is.na(pages$own_feed_id) & !vapply(seq_len(nrow(pages)), function(i)
    pages$page_detail_id[i] %in% strsplit(coalesce(pages$own_feed_id[i], ""), ";", fixed = TRUE)[[1]], logical(1))
  # The page of a row that merely CONTAINS this instrument's title, while
  # another row of the listing carries the closer title, is that other
  # instrument's page (reached through a wrong id on file)
  sibling_page <- vapply(seq_len(nrow(pages)), function(i) {
    if (is.na(pages$instrument_id[i])) return(FALSE)
    any(listing$title_contains[listing$row_did %in% pages$page_detail_id[i]] %in% pages$instrument_id[i])
  }, logical(1))
  by_block <- vapply(seq_len(nrow(pages)), function(i) {
    h <- pt[[i]]$heading
    !is.na(h) && h %in% pages$block_title[i]
  }, logical(1))
  # A listing row may vouch for the page it names when the row itself is
  # confirmed (title and signature date) and nothing on the page speaks
  # against the instrument: the page carries no title of its own, or a title
  # that fits the instrument's and has no date beside it. A page whose own
  # source names another title, another kind of instrument or another signing
  # day is not vouched for
  row_confirms <- vapply(seq_len(nrow(pages)), function(i) {
    k <- match(pages$instrument_id[i], inst$instrument_id)
    !is.na(k) && inst$listing_row[k] && inst$title_vs_file[k] %in% "confirmed" &&
      coalesce(inst$detail_id_page[k], inst$detail_id_commented[k]) %in% pages$page_detail_id[i] && !isTRUE(pt[[i]]$against)
  }, logical(1))
  pages$identity <- ifelse(is.na(pages$instrument_id), NA_character_,
                    ifelse(misnamed, "misnamed",
                    ifelse(pages$title_on_page %in% "contradicted", "contradicted",
                    ifelse(pages$title_on_page %in% "confirmed",
                           ifelse(sibling_page, "not confirmed",
                           ifelse(by_block, "confirmed by the title in the page's source (a commented-out block)",
                                  "confirmed by the page's own heading")),
                    ifelse(row_confirms, "confirmed by the listing row that names the page", "not confirmed")))))
  pages$identity <- as.character(pages$identity); pages$title_note <- as.character(pages$title_note)
  pages$title_note[which(sibling_page & pages$title_on_page %in% "confirmed")] <-
    "the page's title carries this instrument's title inside its own, but another row of the listing carries the closer title"
  pages$title_note[which(misnamed)] <- sprintf("the file is named after detail %s, but the page's own source names detail %s",
                                               pages$page_detail_id[which(misnamed)], gsub(";", ", ", pages$own_feed_id[which(misnamed)], fixed = TRUE))
  confirmed_pg <- grepl("^confirmed", ifelse(is.na(pages$identity), "", pages$identity))
  # A page can carry a test only if (1) something confirms whose page it is:
  # the title and signature date in its own source, or the listing row that
  # links to it (on the portal every detail page carries both, so a page that
  # nothing identifies is not a page to compare records with); (2) its
  # deposit table was found under its heading and read in full. The table
  # must show at least one member row, or else be EMPTY in a way that can be
  # told from "not read": its header row was recognised (it names the member
  # and the date column) and no other row follows
  hdr_cols <- coalesce(pages$header_cols, "")
  pages$table_empty <- pages$table_found_by %in% "heading" & num_id(pages$n_member_rows) == 0 &
    num_id(pages$n_unread_rows) == 0 & grepl("member", hdr_cols) & grepl("date", hdr_cols)
  pages$usable <- !is.na(pages$instrument_id) & pages$table_found_by %in% "heading" &
    (num_id(pages$n_member_rows) >= 1 | pages$table_empty) & num_id(pages$n_unread_rows) == 0 & confirmed_pg
  pages$why_not <- case_when(
    is.na(pages$instrument_id) ~ "the page is not linked to a pilot instrument",
    pages$identity %in% "misnamed" ~ paste0("the saved file is not the page its name says (", pages$title_note, ")"),
    pages$identity %in% "contradicted" ~ paste0("the page carries another instrument's title (", pages$title_note, ")"),
    !confirmed_pg ~ paste0("nothing confirms that this is the instrument's page: neither the title and signature date in its source nor a listing row that links to it name this instrument (", ifelse(is.na(pages$title_note), "no title read", pages$title_note), ")"),
    !pages$table_found_by %in% "heading" ~ paste0("deposit table not read under its heading (", pages$table_found_by, ")"),
    num_id(pages$n_unread_rows) > 0 ~ paste0(pages$n_unread_rows, " row(s) of the deposit table could not be read: ", coalesce(pages$unread_rows, "")),
    num_id(pages$n_member_rows) < 1 & !pages$table_empty ~ "the deposit table on the page has no member row, and no header row from which an empty table could be told",
    TRUE ~ NA_character_)
  for (i in which(is.na(pages$instrument_id)))
    add_check(TX, NA, NA, "a pilot instrument", pages$source_file[i], "not tested",
              "saved detail page is not linked to any pilot instrument (no id on file and no listing row gives this id)")
  for (i in which(pages$identity %in% "misnamed"))
    add_check(TX, pages$instrument_id[i], NA, paste("detail", pages$page_detail_id[i]),
              paste("detail", gsub(";", ", ", pages$own_feed_id[i], fixed = TRUE)), "DIFFERS",
              sprintf("%s is named after detail %s, but the page's own source (its feed link) names detail %s; the page is not used",
                      pages$source_file[i], pages$page_detail_id[i], gsub(";", ", ", pages$own_feed_id[i], fixed = TRUE)))
  for (i in which(pages$identity %in% "contradicted"))
    add_check(TX, pages$instrument_id[i], NA, ref$title[match(pages$instrument_id[i], ref$instrument_id)],
              paste(c(pages$page_titles[i], pages$block_title[i])[!is.na(c(pages$page_titles[i], pages$block_title[i]))], collapse = " | "), "DIFFERS",
              sprintf("%s carries another instrument's title (%s); the page is not used", pages$source_file[i], pages$title_note[i]))
  dup_pg <- pages$instrument_id[!is.na(pages$instrument_id) & duplicated(pages$instrument_id)]
  dep <- deposits %>%
    left_join(pages %>% select(page_detail_id, instrument_id, attributed_by, page_usable = usable, page_identity = identity),
              by = "page_detail_id") %>%
    left_join(inst %>% select(instrument_id, portal_id), by = "instrument_id") %>%
    mutate(upload_lag_days = suppressWarnings(as.numeric(as.Date(substr(upload_ts, 1, 10)) - as.Date(d_rat))),
           # an upper bound on receipt for files uploaded after 2014 only
           upload_lag_informative = !is.na(upload_ts) & suppressWarnings(as.integer(substr(upload_ts, 1, 4))) > 2014) %>%
    group_by(pdf_url) %>%
    # one PDF under two instruments, counted on usable pages only
    mutate(joint_instrument = as.integer(!is.na(pdf_url) & page_usable %in% TRUE &
                                           n_distinct(instrument_id[!is.na(instrument_id) & page_usable %in% TRUE]) >= 2)) %>%
    ungroup() %>%
    select(instrument_id, portal_id, page_detail_id, attributed_by, page_usable, page_identity, member, d_rat,
           date_basis, dates_in_row, document_type, act_type, act_two_named, pdf_url, upload_ts, upload_lag_days,
           upload_lag_informative, joint_instrument, table_found_by, source_file, capture_time)
  good <- dep[dep$page_usable %in% TRUE, , drop = FALSE]
  for (i in which(!is.na(good$upload_lag_days) & good$upload_lag_days < 0))
    add_check(TU, good$instrument_id[i], good$member[i], good$d_rat[i], good$upload_ts[i], "DIFFERS",
              "the file's upload stamp is earlier than the date on the row")

  pg1 <- pages %>% filter(!is.na(instrument_id), !duplicated(instrument_id))
  inst_out <- inst %>%
    left_join(pg1 %>%
                transmute(instrument_id, detail_file = source_file, detail_table_found_by = table_found_by,
                          detail_member_rows = n_member_rows, detail_unread_rows = n_unread_rows,
                          detail_table_empty = table_empty,
                          detail_identity = identity, detail_title_note = title_note,
                          detail_usable = usable, detail_capture_time = capture_time,
                          detail_block_title = block_title, detail_block_status = block_status_text,
                          detail_block_d_eif = block_d_eif, detail_block_d_signature = block_d_signature),
              by = "instrument_id") %>%
    select(instrument_id, portal_id, portal_id_page, portal_detail_id, detail_id_on_file, detail_id_source,
           detail_id_page, detail_id_commented, listing_row, matched_by, short_title, title, title_vs_file, pillar, text_pdf_url,
           signature_cell, d_signature, eif_clause_text, clause_like, status_text, status_norm,
           eif_cell_text, eif_cell_found, eif_read_from, d_eif, status_date, n_listed_deposits, row_parse, row_key, source_file, capture_time,
           detail_file, detail_table_found_by, detail_member_rows, detail_unread_rows, detail_table_empty, detail_identity,
           detail_title_note, detail_usable, detail_capture_time, detail_block_title, detail_block_status,
           detail_block_d_eif, detail_block_d_signature)
  write.csv(inst_out, file.path(PORTAL_DIR, "pilot_instruments.csv"), row.names = FALSE, na = "")
  write.csv(dep, file.path(PORTAL_DIR, "pilot_deposits.csv"), row.names = FALSE, na = "")

  # ---- the listing as read: every row, in page order ----
  # Not a result of the acceptance tests (only the pilot's instruments are
  # compared with hand reads): the portal's table of contents as the parser
  # read it, with the instrument on file that each row's detail-page id and
  # each row's title point to
  inv <- listing[order(listing$row_key), , drop = FALSE]
  # by id: the row's visible link, else the id in its commented-out Detail cell
  inv_id <- vapply(inv$row_did, function(d) { o <- unique(owner_of(d)); if (length(o) == 1) o else NA_character_ },
                   character(1), USE.NAMES = FALSE)
  # Relatives. A row that is no instrument's own row and whose title carries
  # the whole title of an instrument on file (a protocol to it, an amendment,
  # an extension, a later agreement of the same name): the instrument(s) are
  # named, for HP's lineage work. Words only; kind and date are not asked
  inv_rel <- vapply(seq_len(nrow(inv)), function(k) {
    o <- inv$title_contains[k]                 # the mark of the "one instrument, one row" step, whatever else the row is
    if (is.na(inv_id[k]) && is.na(inv$title_owner[k])) {
      f <- title_fit(inv$title[k], ref, rt)
      if (!is.null(f)) o <- c(o, ref$instrument_id[f$s1 == 1 & f$n_ref >= 2])
    }
    o <- unique(o[!is.na(o)])
    if (length(o)) paste(o[order(num_id(o))], collapse = ";") else NA_character_
  }, character(1))
  xw_num <- setNames(sc$portal_ids$portal_id, sc$portal_ids$instrument_id)
  inv_out <- data.frame(
    listing_file = inv$source_file, pillar = inv$pillar,
    portal_label_today = ifelse(is.na(inv$portal_id_page), NA_character_, paste("portal", inv$portal_id_page)),
    portal_id_today = inv$portal_id_page, detail_id = inv$detail_id_page,
    detail_id_commented = inv$detail_id_commented, title = inv$title,
    d_signature = inv$d_signature, status_text = inv$status_text, status_norm = status_of(inv$status_text),
    d_eif = inv$d_eif, status_date = inv$status_date,
    clause_chars = ifelse(is.na(inv$eif_clause_text), 0L, nchar(inv$eif_clause_text)),
    n_listed_deposits = inv$n_listed_deposits,
    instrument_by_detail_id = inv_id, instrument_by_title = inv$title_owner,
    title_contains_title_of = inv_rel,
    portal_id_on_file = unname(xw_num[coalesce(inv_id, inv$title_owner)]),
    in_pilot = coalesce(inv_id, inv$title_owner) %in% scope$instrument_id,
    capture_time = inv$capture_time, stringsAsFactors = FALSE)
  write.csv(inv_out, file.path(PORTAL_DIR, "pilot_listing_inventory.csv"), row.names = FALSE, na = "")

  # ---- the portal's two renderings of one record (informational) ----
  # (a) a listing row against the details the instrument's detail page
  # carries in its commented-out block; (b) the deposit list a listing row
  # carries in a comment against the deposit table of the detail page. Two
  # reading paths that agree are evidence that the parser reads the portal
  # right; a difference is either the portal's or the parser's, and is listed
  squash <- function(x) tolower(gsub("[^A-Za-z0-9]+", " ", clean_txt(x)))
  for (i in seq_len(nrow(inst_out))) {
    id <- inst_out$instrument_id[i]
    p <- pg1[pg1$instrument_id %in% id, , drop = FALSE]
    if (!inst_out$listing_row[i] || !inst_out$title_vs_file[i] %in% "confirmed" || !nrow(p) || p$identity %in% c("contradicted", "misnamed")) next
    add_check(TI, id, NA, coalesce(inst_out$detail_id_page[i], "no link"), coalesce(inst_out$detail_id_commented[i], "none"),
              if (identical(inst_out$detail_id_page[i], inst_out$detail_id_commented[i])) "same"
              else if (is.na(inst_out$detail_id_page[i]) || is.na(inst_out$detail_id_commented[i])) "listed" else "DIFFERS",
              "detail-page id: the row's visible link (expected) against the row's commented-out Detail cell (scraped)")
    if (!all(is.na(c(p$block_title, p$block_status_text, p$block_eif_text, p$block_clause, p$block_d_signature)))) {
      two <- function(what, a, b) add_check(TI, id, NA, coalesce(a, "none"), coalesce(b, "none"),
                                           if (identical(coalesce(a, "none"), coalesce(b, "none"))) "same" else "DIFFERS",
                                           paste0(what, ": the listing row (expected) against the detail page's commented-out block (scraped)"))
      two("status", status_of(inst_out$status_text[i]), status_of(p$block_status_text))
      two("EIF date", inst_out$d_eif[i], p$block_d_eif)
      two("signature date", inst_out$d_signature[i], p$block_d_signature)
      a <- squash(inst_out$eif_clause_text[i]); b <- squash(p$block_clause)
      add_check(TI, id, NA, if (is.na(a)) "none" else sprintf("%d characters", nchar(inst_out$eif_clause_text[i])),
                if (is.na(b)) "none" else sprintf("%d characters", nchar(p$block_clause)),
                if (identical(coalesce(a, ""), coalesce(b, ""))) "same" else "DIFFERS",
                "clause text: the listing row (expected) against the detail page's commented-out block (scraped), letters and figures only")
    }
    if (p$usable %in% TRUE && !is.na(inst_out$row_key[i])) {
      a <- good[good$instrument_id %in% id & good$page_detail_id %in% p$page_detail_id, , drop = FALSE]
      b <- ldep[ldep$row_key %in% inst_out$row_key[i], , drop = FALSE]
      ka <- paste(a$member, a$d_rat, coalesce(a$act_type, "?"), coalesce(a$pdf_url, "?"))
      kb <- paste(b$member, b$d_rat, coalesce(b$act_type, "?"), coalesce(b$pdf_url, "?"))
      if (setequal(ka, kb) && !anyDuplicated(ka) && !anyDuplicated(kb))
        add_check(TL, id, NA, sprintf("%d record(s) in the detail table", nrow(a)), sprintf("%d in the listing row's list", nrow(b)),
                  "same", "member, date, document type and file address agree record by record")
      else {
        for (k in setdiff(ka, kb)) add_check(TL, id, sub(" .*$", "", k), k, "not in the listing row's list", "DIFFERS",
                                             "a record of the detail table that the listing row's commented-out list does not carry in the same words")
        for (k in setdiff(kb, ka)) add_check(TL, id, sub(" .*$", "", k), "not in the detail table", k, "DIFFERS",
                                             "a record of the listing row's commented-out list that the detail table does not carry in the same words")
        if (anyDuplicated(ka) || anyDuplicated(kb))
          add_check(TL, id, NA, "each record once", "a record stands twice", "DIFFERS", "the same member, date, type and file stand twice in one of the two lists")
      }
    }
  }

  # ---- acceptance tests 1 and 2: the backlog against the deposit tables ----
  pg_of <- function(id) pages[pages$instrument_id %in% id, , drop = FALSE]
  for (i in seq_len(nrow(bk))) {
    b <- bk[i, ]
    tst <- if (b$basis %in% "table") T1 else T2
    exp_ <- if (b$absent %in% "1") "no record" else b$d_rat
    pg <- pg_of(b$instrument_id)
    if (!nrow(pg)) { add_check(tst, b$instrument_id, b$member, exp_, NA, "not tested", "detail page not available"); next }
    if (!any(pg$usable)) { add_check(tst, b$instrument_id, b$member, exp_, NA, "not tested", pg$why_not[1]); next }
    pu <- pg[pg$usable, , drop = FALSE]
    idn <- pu$identity[1]
    rows <- good[good$instrument_id %in% b$instrument_id & good$member %in% b$member &
                   good$page_detail_id %in% pu$page_detail_id, , drop = FALSE]
    if (b$absent %in% "1") {
      if (nrow(rows)) add_check(tst, b$instrument_id, b$member, exp_, paste(rows$d_rat, collapse = "; "), "DIFFERS", "the portal shows a record where the backlog has none")
      else if (!grepl("^confirmed", idn))
        add_check(tst, b$instrument_id, b$member, exp_, "no row for this member", "not tested",
                  "the member has no row in the table, but nothing confirms that this is the instrument's page (no heading on it, and no listing row linking to it, carries the instrument's title)")
      else add_check(tst, b$instrument_id, b$member, exp_, "no record", "same",
                     if (pu$table_empty[1]) sprintf("the table under its heading has its header row and no record at all (page %s)", idn)
                     else sprintf("the member has no row in the table read in full under its heading (page %s)", idn))
      next
    }
    if (!nrow(rows)) { add_check(tst, b$instrument_id, b$member, exp_, "no record", "DIFFERS", "no row for this member in the table"); next }
    if (nrow(rows) > 1)
      add_check(tst, b$instrument_id, b$member, "one row", sprintf("%d rows (%s)", nrow(rows), paste(rows$d_rat, collapse = "; ")),
                "DIFFERS", "more than one portal row for this member")
    hit <- which(rows$d_rat %in% exp_)
    r1 <- rows[if (length(hit)) hit[1] else 1, ]
    tail_note <- sprintf(" (%s; page %s)", r1$date_basis, idn)
    if (length(hit)) add_check(tst, b$instrument_id, b$member, exp_, r1$d_rat, "same", paste0("date", tail_note))
    else add_check(tst, b$instrument_id, b$member, exp_, r1$d_rat, "DIFFERS",
                   paste0(if (exp_ %in% strsplit(coalesce(r1$dates_in_row, ""), ";")[[1]]) "date: the expected date is another date on the same row (column choice)" else "date",
                          tail_note))
    if (!is.na(b$act_type)) {
      if (r1$act_two_named %in% "TRUE") add_check(tst, b$instrument_id, b$member, b$act_type, paste0("'", r1$document_type, "'"),
                                                  "not tested", "the document's label names two acts, so the act type could not be compared")
      else if (is.na(r1$act_type)) add_check(tst, b$instrument_id, b$member, b$act_type,
                                        ifelse(is.na(r1$document_type), "empty", paste0("'", r1$document_type, "'")),
                                        if (is.na(r1$document_type)) "listed" else "not tested",
                                        if (is.na(r1$document_type)) "the Document Type cell of the portal's row is empty (the portal lists no document for this deposit), so there is no act type to compare"
                                        else "the Document Type on the row names no act, so the act type could not be compared")
      else add_check(tst, b$instrument_id, b$member, b$act_type, r1$act_type,
                     if (identical(b$act_type, r1$act_type)) "same" else "DIFFERS", "act type (Document Type)")
    }
  }
  # portal rows the backlog does not have (the pasted tables were pasted in full)
  for (id in unique(bk$instrument_id)) {
    pg <- pg_of(id); if (!nrow(pg) || !any(pg$usable)) next
    extra <- good[good$instrument_id %in% id & good$page_detail_id %in% pg$page_detail_id[pg$usable] &
                    !good$member %in% bk$member[bk$instrument_id == id], , drop = FALSE]
    tb <- all(bk$basis[bk$instrument_id == id] %in% "table")
    for (j in seq_len(nrow(extra))) {
      tls <- extra$member[j] %in% "TLS"
      add_check(if (tb) T1 else T2, id, extra$member[j], "no row in the backlog",
                paste(c(extra$d_rat[j], extra$act_type[j])[!is.na(c(extra$d_rat[j], extra$act_type[j]))], collapse = " "),
                if (tb && !tls) "DIFFERS" else "listed",
                if (tls) "Timor-Leste record: harvested for the descriptive footnote only (no Timor-Leste dyad enters a risk set)"
                else if (tb) "the portal table has a row that HP's pasted table does not"
                else "a portal row for a member HP's notes do not cover")
    }
  }

  # ---- the backlog's holds: what the portal shows on each (informational) ----
  # A hold is a record on which HP's read and the legacy file disagree and
  # the portal is to decide. The portal's value is set beside both; nothing
  # is decided here and nothing is written anywhere else
  if ("hold" %in% names(bk)) for (i in which(bk$hold %in% "1")) {
    b <- bk[i, ]
    hp <- if (b$absent %in% "1") "no record" else b$d_rat
    nt <- coalesce(b$note, "")
    leg <- regmatches(nt, regexpr("legacy file has [0-9]{4}-[0-9]{2}-[0-9]{2}", nt))
    leg <- if (length(leg)) sub("^legacy file has ", "", leg) else NA_character_
    both <- sprintf("HP read: %s; legacy file: %s", hp, coalesce(leg, "not stated in the note"))
    pg <- pg_of(b$instrument_id)
    if (!nrow(pg) || !any(pg$usable)) {
      add_check(TB, b$instrument_id, b$member, both, NA, "not tested", "the instrument's detail page is not available or could not be used"); next
    }
    pu <- pg[pg$usable, , drop = FALSE]
    rows <- good[good$instrument_id %in% b$instrument_id & good$member %in% b$member &
                   good$page_detail_id %in% pu$page_detail_id, , drop = FALSE]
    shown <- if (nrow(rows)) paste(unique(rows$d_rat), collapse = "; ")
             else if (grepl("^confirmed", pu$identity[1])) "no record" else NA_character_
    if (is.na(shown)) {
      add_check(TB, b$instrument_id, b$member, both, "no row for this member", "not tested",
                "the member has no row in the table, but nothing confirms that this is the instrument's page"); next
    }
    with <- c(if (identical(shown, hp)) "HP's read", if (!is.na(leg) && identical(shown, leg)) "the legacy file")
    # does the legacy file's date stand under this member on another page read here? (a block of dates copied from a sibling)
    elsewhere <- if (is.na(leg) || identical(shown, leg)) character(0) else
      unique(good$instrument_id[good$member %in% b$member & good$d_rat %in% leg & !good$instrument_id %in% b$instrument_id])
    add_check(TB, b$instrument_id, b$member, both, shown, "listed",
              paste0(if (length(with)) paste0("backlog hold: the portal agrees with ", paste(with, collapse = " and "))
                     else "backlog hold: the portal agrees with neither HP's read nor the legacy file",
                     if (length(elsewhere)) sprintf("; the legacy file's date %s is this member's record on the portal page of %s", leg, paste(elsewhere, collapse = ", ")) else ""))
  }

  # ---- acceptance test 3: status and EIF date against HP's entries ----
  fin <- if (file.exists(FINAL_PATH)) readRDS(must_be_local(FINAL_PATH)) else NULL
  if (is.null(fin)) {
    add_check(T3, NA, NA, NA, NA, "not tested", sprintf("%s not found: HP's status and EIF entries could not be read", FINAL_PATH))
  } else {
    for (cc in c("inst_status", "d_eif_verified", "d_eif_final", "eif_verify_flag", "consent_act", "act_type", "act_type_source"))
      if (!cc %in% names(fin)) fin[[cc]] <- NA
    fi <- fin %>% distinct(instrument_id, .keep_all = TRUE) %>%
      transmute(instrument_id = as.character(instrument_id), hp_status = as.character(inst_status),
                hp_eif = as.character(if_else(eif_verify_flag %in% 1, coalesce(as.Date(d_eif_verified), as.Date(d_eif_final)), as.Date(NA))),
                hp_eif_basis = case_when(!eif_verify_flag %in% 1 ~ "EIF not examined by HP",
                                         !is.na(d_eif_verified) ~ "d_eif_verified",
                                         !is.na(d_eif_final) ~ "legacy date confirmed by HP's flag",
                                         TRUE ~ "examined by HP: no EIF date"),
                hp_examined = eif_verify_flag %in% 1, consent_act = as.character(consent_act))
    cmp <- inst_out %>% left_join(fi, by = "instrument_id")
    cmp$hp_examined <- cmp$hp_examined %in% TRUE     # an instrument outside the dyad file has no HP entry
    for (i in seq_len(nrow(cmp))) {
      id <- cmp$instrument_id[i]
      if (!cmp$listing_row[i]) { add_check(T3, id, NA, NA, NA, "not tested", "listing row not available or not identified"); next }
      if (!cmp$title_vs_file[i] %in% "confirmed") {
        add_check(T3, id, NA, NA, NA, "not tested", "the listing row is not confirmed as this instrument's by its title and signature date (see the crosswalk lines)"); next
      }
      on_hp_file <- id %in% fi$instrument_id        # an instrument outside the dyad file has no entry of HP's at all
      # status, both directions
      if (is.na(cmp$status_norm[i]))
        add_check(T3, id, NA, cmp$hp_status[i], paste0("'", cmp$status_text[i], "'"), "not tested", "status wording on the row not recognised")
      else if (is.na(cmp$hp_status[i]))
        add_check(T3, id, NA, if (on_hp_file) "blank" else "not in the dyad file", cmp$status_norm[i], "listed",
                  if (on_hp_file) "status: HP's cell is blank; the portal's value is shown for information"
                  else "status: the instrument is not in the dyad file, so HP has no entry; the portal's value is shown for information")
      else add_check(T3, id, NA, cmp$hp_status[i], cmp$status_norm[i],
                     if (identical(cmp$hp_status[i], cmp$status_norm[i])) "same" else "DIFFERS",
                     sprintf("status (the portal's wording: '%s')", cmp$status_text[i]))
      # EIF date, both directions. "None shown" is said only of an EIF cell
      # that was identified and holds no figure; a cell that holds figures
      # the date reader could not read is "not read", never "none"
      ecell <- cmp$eif_cell_text[i]
      found <- cmp$eif_cell_found[i] %in% "TRUE"
      shown <- if (!is.na(cmp$d_eif[i])) cmp$d_eif[i]
               else if (found && (is.na(ecell) || !grepl("[0-9]", ecell))) "none shown"
               else NA_character_
      why_unread <- if (!found) "the EIF date cell was not identified on the row" else sprintf("the EIF cell was not read ('%s')", ecell)
      # A terminated row. The listing prints no EIF date for a terminated
      # instrument (42 of 44 such rows on 2026-12-03 show no date at all), and
      # where a date stands beside the status it may be the termination date.
      # Either way the row has no EIF date to set beside HP's: the line is
      # shown for information, never as a difference
      terminated <- cmp$status_norm[i] %in% c("terminated", "expired") && is.na(cmp$d_eif[i])
      if (terminated && !is.na(cmp$status_date[i])) {
        add_check(T3, id, NA, if (cmp$hp_examined[i]) coalesce(cmp$hp_eif[i], "none") else "not examined",
                  sprintf("terminated; the date beside the status is %s", cmp$status_date[i]), "listed",
                  "EIF date: the portal marks the instrument terminated, and the date beside that status may be the termination date; it is not taken for the EIF date")
        next
      }
      if (terminated && (is.na(ecell) || !grepl("[0-9]", ecell))) {
        add_check(T3, id, NA, if (cmp$hp_examined[i]) coalesce(cmp$hp_eif[i], "none") else "not examined",
                  "terminated; no date shown", "listed",
                  "EIF date: the portal marks the instrument terminated and shows no date beside that status (the listing prints no EIF date for a terminated instrument), so there is nothing to compare")
        next
      }
      if (!cmp$hp_examined[i])
        add_check(T3, id, NA, if (on_hp_file) "not examined" else "not in the dyad file", coalesce(shown, "not read"), "listed",
                  if (on_hp_file) "EIF date: HP has not examined this EIF; the portal's value is shown for information"
                  else "EIF date: the instrument is not in the dyad file, so HP has no entry; the portal's value is shown for information")
      else if (is.na(shown))
        add_check(T3, id, NA, coalesce(cmp$hp_eif[i], "none"), NA, "not tested", paste0("EIF date: ", why_unread))
      else add_check(T3, id, NA, coalesce(cmp$hp_eif[i], "none"), shown,
                     if (identical(coalesce(cmp$hp_eif[i], "none shown"), shown)) "same" else "DIFFERS",
                     paste0("EIF date (HP: ", cmp$hp_eif_basis[i], ")"))
    }
    # act types on file for dyads the backlog does not type (the backlog's
    # own are compared in tests 1 and 2), on usable pages
    bk_typed <- paste(bk$instrument_id, bk$member)[!is.na(bk$act_type)]
    at <- fin %>% filter(!is.na(act_type)) %>%
      transmute(instrument_id = as.character(instrument_id), member = as.character(member), act_type = as.character(act_type)) %>%
      filter(!paste(instrument_id, member) %in% bk_typed)
    hv <- good %>% filter(!is.na(act_type), !is.na(instrument_id), !act_two_named %in% "TRUE") %>%
      select(instrument_id, member, got = act_type)
    dis <- inner_join(at, hv, by = c("instrument_id", "member"))
    for (i in seq_len(nrow(dis)))
      add_check(TA, dis$instrument_id[i], dis$member[i], dis$act_type[i], dis$got[i],
                if (identical(dis$act_type[i], dis$got[i])) "same" else "DIFFERS", "act type on file (not from the backlog) vs Document Type")
    # addendum 9: consent_act against the scraped record types (informational)
    fam <- function(a) ifelse(a %in% "notification", "notification", "ratification-type")
    for (i in seq_len(nrow(cmp))) {
      ca <- cmp$consent_act[i]; if (is.na(ca) || !ca %in% c("ratification", "notification")) next
      got <- unique(good$act_type[good$instrument_id %in% cmp$instrument_id[i] & !is.na(good$act_type) &
                                    !good$act_type %in% "accession" & !good$act_two_named %in% "TRUE"])
      if (!length(got)) next
      odd <- got[fam(got) != fam(ca)]
      add_check(TC, cmp$instrument_id[i], NA, ca, paste(got, collapse = ", "),
                if (length(odd)) "listed" else "same",
                if (length(odd)) "consent_act and the portal's record type are of different kinds (possible source-side mislabelling)" else "record types are of the kind consent_act names")
    }
  }

  # ---- acceptance test 4: the EIF clause text ----
  for (i in seq_len(nrow(inst_out))) {
    id <- inst_out$instrument_id[i]
    if (!inst_out$listing_row[i]) { add_check(T4, id, NA, "clause text", NA, "not tested", "listing row not available or not identified"); next }
    if (!inst_out$title_vs_file[i] %in% "confirmed") {
      add_check(T4, id, NA, "clause text", NA, "not tested", "the listing row is not confirmed as this instrument's by its title and signature date (see the crosswalk lines)"); next
    }
    cl <- inst_out$eif_clause_text[i]
    if (is.na(cl) || !nzchar(cl)) add_check(T4, id, NA, "clause text", NA, "DIFFERS", "MISSING: no clause text on the row")
    else if (grepl("^(not required|n/?a|none|-+)\\.?$", cl, ignore.case = TRUE))
      add_check(T4, id, NA, "clause text", cl, "listed", "captured: the portal's entry in the clause column is this wording, not a clause")
    else if (!inst_out$clause_like[i] %in% "TRUE") add_check(T4, id, NA, "clause text", substr(cl, 1, 80), "DIFFERS", "text captured, but it does not read like an entry-into-force clause")
    else add_check(T4, id, NA, "clause text", sprintf("%d characters", nchar(cl)), "same", "captured")
  }

  # ---- joint instruments on file: the same PDF under each instrument ----
  if (file.exists(JOINT_PATH)) {
    jn <- read_chr(JOINT_PATH)
    for (i in seq_len(nrow(jn))) {
      ids <- trimws(strsplit(jn$instruments[i], ";")[[1]])
      # the member's row of that date under each instrument, on usable pages
      rr <- good[good$instrument_id %in% ids & good$member %in% jn$member[i] & good$d_rat %in% jn$d_rat[i], , drop = FALSE]
      if (!all(ids %in% rr$instrument_id) || any(is.na(rr$pdf_url))) {
        add_check(TJ, paste(ids, collapse = ";"), jn$member[i], "one PDF under each instrument", NA, "not tested",
                  sprintf("the member's row dated %s was not read, with its PDF address, on a usable page of every instrument", jn$d_rat[i])); next
      }
      shared <- n_distinct(rr$pdf_url) == 1
      # two addresses are two uploads, not necessarily two documents: the
      # portal names a file by its upload time, and the pilot fetches pages,
      # not files. The addresses and the time between the uploads are shown
      up <- suppressWarnings(as.POSIXct(rr$upload_ts, format = "%Y-%m-%d %H:%M:%S", tz = "UTC"))
      gap <- if (all(!is.na(up)) && length(up) >= 2) as.numeric(difftime(max(up), min(up), units = "secs")) else NA_real_
      add_check(TJ, paste(ids, collapse = ";"), jn$member[i], "one PDF under each instrument",
                if (shared) "the same PDF address" else paste(basename(rr$pdf_url), collapse = " and "),
                if (shared) "same" else "listed",
                if (shared) "joint instrument on file (HP's read): the member's rows link to one file"
                else paste0("joint instrument on file (HP's read): the member's rows link to files at different addresses",
                            if (is.na(gap)) "" else sprintf(", uploaded %s apart", if (gap < 3600) sprintf("%d min %02d s", as.integer(gap %/% 60), as.integer(gap %% 60)) else sprintf("%.1f days", gap / 86400)),
                            "; whether they are one document cannot be told from the addresses (the files were not fetched)"))
    }
  }

  chk <- if (length(checks)) unique(do.call(rbind, checks)) else
    empty_df(c("test", "instrument_id", "member", "expected", "scraped", "result", "note"))
  write.csv(chk, file.path(REVIEW_DIR, "r10_pilot_checks.csv"), row.names = FALSE, na = "")
  write.csv(chk[!chk$result %in% "same", , drop = FALSE], file.path(REVIEW_DIR, "r10_pilot_mismatch.csv"),
            row.names = FALSE, na = "")
  # tests 1 and 4 must hold: PASS or FAIL. Tests 2 and 3 are comparisons whose
  # differences are listed for HP: they are not passed or failed
  verdict <- function(tst, must, of = "") {
    # counts are COMPARISONS (a record with a date and a document type gives
    # two); "shown for information" are lines where one side has nothing to
    # compare (HP's cell is blank, the portal's cell is empty, a member HP's
    # notes do not cover): they are neither agreements nor differences
    x <- chk[chk$test == tst & chk$result != "listed", , drop = FALSE]
    nl <- sum(chk$test == tst & chk$result == "listed")
    n <- sub(" .*$", "", tst)
    if (!nrow(x)) return(sprintf("%s: NOT RUN (no check made)", n))
    nd <- sum(x$result == "DIFFERS"); nn <- sum(x$result == "not tested"); ns <- sum(x$result == "same")
    info <- if (nl) sprintf("; %d more line(s) shown for information", nl) else ""
    if (must) sprintf("%s: %s (%d comparison(s)%s agree, %d differ, %d not tested%s)", n,
                      if (nd > 0) "FAIL" else if (nn > 0) "INCOMPLETE" else "PASS", ns, of, nd, nn, info)
    else sprintf("%s: %s, %d difference(s) listed (%d comparison(s)%s agree, %d not tested%s)", n,
                 if (nn > 0) "INCOMPLETE" else "COMPARED", nd, ns, of, nn, info)
  }
  rest <- chk[!chk$test %in% c(T1, T2, T3, T4), , drop = FALSE]
  other <- rest[rest$result %in% "DIFFERS", , drop = FALSE]
  two_ways <- chk[chk$test %in% c(TI, TL), , drop = FALSE]
  own_two <- grepl("^detail-page id: the row's visible link", two_ways$note)   # two places of the same listing row
  n_unconf <- sum(!is.na(pages$instrument_id) & !pages$usable & pages$identity %in% "not confirmed" & pages$table_found_by %in% "heading" &
                    num_id(pages$n_unread_rows) == 0)
  # the portal numbers of the pilot's rows: how many still print the number on file
  nx <- chk[chk$test == TX & grepl("^portal number on file vs", chk$note), , drop = FALSE]
  set_status(paste0(
    sprintf("RUN %s (%s%s): %d listing page(s) and %d detail page(s) read%s; %d listing row(s) read%s; %d of %d pilot instruments with a listing row%s, %d with a usable detail page%s; %d deposit record(s). ",
            today, if (ONLINE) "online" else "offline, saved pages",
            if (is.null(hold)) "" else paste0("; hold in force, only pages captured before ", as.character(hold$since)),
            length(listing_files), length(detail_files),
            if (length(excluded)) sprintf(" (%d more present but not read: %s)", length(excluded), paste(head(excluded, 3), collapse = "; ")) else "",
            nrow(listing), if (n_l_unread) sprintf(" (%d row(s) of a listing table could not be read)", n_l_unread) else "",
            sum(inst_out$listing_row), nrow(inst_out),
            if (nrow(nx)) sprintf(" (%d of them print the portal number on file, %d another number)", sum(nx$result == "same"), sum(nx$result == "DIFFERS")) else "",
            sum(inst_out$detail_usable %in% TRUE),
            if (n_unconf) sprintf(" (%d more could be read but nothing confirms whose page they are: not used)", n_unconf) else "",
            nrow(dep)),
    "Test ", verdict(T1, TRUE, sprintf(" on %d record(s)", sum(bk$basis %in% "table"))),
    ". Test ", verdict(T2, FALSE, sprintf(" on %d record(s)", sum(!bk$basis %in% "table"))),
    ". Test ", verdict(T3, FALSE, sprintf(" on %d instrument(s)", nrow(inst_out))),
    ". Test ", verdict(T4, TRUE, sprintf(" on %d instrument(s)", nrow(inst_out))), ". ",
    sprintf("Other differences: %d", nrow(other)),
    if (nrow(other)) paste0(" (", paste(sprintf("%s: %d", names(table(other$test)), as.integer(table(other$test))), collapse = "; "), ")") else "",
    sprintf("; other checks not made: %d. ", sum(rest$result %in% "not tested")),
    if (nrow(two_ways)) sprintf("The portal's two renderings of a record: listing row against detail page, %d comparison(s) agree, %d differ; a row's visible link against the id in its commented-out cell, %d agree, %d differ. ",
                                sum(two_ways$result[!own_two] == "same"), sum(two_ways$result[!own_two] == "DIFFERS"),
                                sum(two_ways$result[own_two] == "same"), sum(two_ways$result[own_two] == "DIFFERS")) else "",
    if (length(undated)) sprintf("%d page(s) have no capture date on record. ", length(undated)) else "",
    if (ONLINE && !is.na(net$halt)) paste0("Requests ended early: ", net$halt, ". ") else "",
    if (ONLINE && net$rejected > 0) sprintf("%d answer(s) were set aside as not the page asked for. ", net$rejected) else "",
    if (length(dup_pg)) paste0("More than one detail page for: ", paste(unique(dup_pg), collapse = ", "), ". ") else "",
    if (length(twice)) paste0("Saved twice, second copy ignored: ", paste(twice, collapse = ", "), ". ") else "",
    "Nothing was written into final values or the template."))
  invisible(list(inst = inst_out, dep = dep, checks = chk, pages = pages))
}

if (!SOURCE_ONLY) {
  # a fault in this script must leave a record, and no half-written result
  tryCatch(main(), error = function(e) {
    msg <- gsub("\\s+", " ", conditionMessage(e))
    try(set_status(paste0("ERROR ", format(Sys.Date()), ": the script stopped on an R error (", msg,
                          "). This is a fault in the script, not a finding; no result of this run should be used.",
                          drop_results())), silent = TRUE)
    quit(save = "no", status = 1)
  })
  quit(save = "no", status = 0)
}
