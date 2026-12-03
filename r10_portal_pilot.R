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
#   (--offline is accepted and means the default. Any other argument stops the
#   script before anything happens, so a mistyped flag cannot send a request.)
#   Run it from the repository root.
#
# THE HOLD. If data/portal/HOLD.txt exists, no request is made, whatever flag
# is given: the check sits where the network is touched, on every request, and
# redirecting the script's directories does not switch it off. A saved page is
# then read only if its capture date on record is earlier than the hold's
# `since` date. Dates are accepted only as YYYY-MM-DD; a page with no date, an
# unreadable date, or one record without a date is not read, and of several
# dates the latest counts. Only HP lifts the hold (by saying so; the file is
# then removed).
#
# Conduct (addendum 16L): robots.txt is honoured (wildcards, end anchors and
# Crawl-delay included; an answer that is not a robots file stops the run); at
# most one request every two seconds, counted from the previous answer; raw
# HTML is cached under data/portal/raw/ with its fetch time; no address is
# requested twice in a run and a cached page is never fetched again. If the
# site cannot be reached the script stops, says so, and does NOT try another
# route. Any answer other than "found", "not found" or a redirect inside the
# host ends the requests of that run, and so do two unusable pages in a row.
# After a run that ended on a refusal, no new online run starts for an hour.
# A page that does not look like the page asked for is not cached under the
# expected name (it is set aside under raw/_rejected/).
#
# Nothing here is written into final values or into the template. Outputs:
#   data/portal/pilot_scope.csv          which pages the pilot needs
#   data/portal/pilot_instruments.csv    one row per pilot instrument (listing)
#   data/portal/pilot_deposits.csv       one row per deposit (detail pages)
#   output/review/r10_pilot_checks.csv   every comparison made, with its result
#   output/review/r10_pilot_mismatch.csv the comparisons that differ or could
#                                        not be made (acceptance tests 1-4,
#                                        act types, crosswalk)
#   output/review/r10_pilot_status.txt   one line: the current state
#   output/review/r10_pilot_log.txt      every state the script has reported
# When a run reads no page (hold, or nothing saved), the four result files of
# an earlier run are removed: they would describe pages that no longer count.
#
# Exit status: 0 the pilot ran (or --scope); 1 an R error (a fault in this
# script: the status line says so); 2 bad arguments; 3 hold in force; 4 the
# site could not be reached, refused, or the last refusal is under an hour
# old; 5 robots.txt forbids the run or cannot be read; 6 no page to read;
# 7 data/portal/raw/_provenance.csv cannot be read.
#
# What the online mode can and cannot fetch. It requests robots.txt, the site
# root (kept as the first listing page) and the detail page of every pilot
# instrument whose detail-page id is on file (the crosswalk takes ids from the
# seed and from HP's inst_status_source cells); then, once, the detail pages
# whose id it finds on a listing row. It does NOT know the address of the
# other listing pages: that pattern has to be read off the first real page and
# added here. If the root is not a listing page the run stops there, so that
# the page can be looked at before anything else is asked of the site.
#
# STATUS OF THE PARSER: written from the addendum's description of the pages
# (a listing row carries the portal number, the title linked to the text PDF
# under /media/download/<YYYYMMDDhhmmss>.pdf, place and date of signature, the
# entry-into-force clause, the status linked to /agreement/detail/<n>.html and
# the EIF date; a detail page carries the "Instruments of Ratification"
# table: member, date, document type linked to the instrument PDF). It has
# not yet met a real page. Its code paths are exercised on made-up pages by
# tests/test_r10_pilot.R. Expect to adjust the row rules on first contact.
# Dates on the pages are read day first (07/05/2025 is 7 May). Where the
# parser cannot be sure what it read, the check is reported as "not tested",
# never as agreeing: a "no record" row of the backlog agrees only on a page
# whose deposit table was found under its heading, was read in full, and
# whose title (on the page, or on the listing row that links to it) fits this
# instrument better than any other on file.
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
UA <- paste0(UA_TOKEN, "/0.3 (academic research; at most one request every 2 s)")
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
REPO_HOLD <- file.path("data", "portal", "HOLD.txt")
# the periods during which the portal was reported compromised (kept after a hold is lifted)
WINDOWS_FILE <- file.path(PORTAL_DIR, "suspect_windows.csv")
PROV_FILE <- file.path(RAW, "_provenance.csv")
FETCH_LOG <- file.path(RAW, "_fetch_log.csv")
STATUS_FILE <- file.path(REVIEW_DIR, "r10_pilot_status.txt")
LOG_FILE <- file.path(REVIEW_DIR, "r10_pilot_log.txt")
result_files <- function() c(file.path(PORTAL_DIR, c("pilot_instruments.csv", "pilot_deposits.csv")),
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
read_chr <- function(p) read.csv(p, colClasses = "character", na.strings = "",
                                 stringsAsFactors = FALSE, encoding = "UTF-8")
clean_txt <- function(x) {
  x <- gsub(NBSP, " ", x, fixed = TRUE)
  trimws(gsub("[[:space:]]+", " ", x))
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
finish <- function(code) {
  if (SOURCE_ONLY) stop(structure(class = c("r10_exit", "error", "condition"),
                                  list(message = paste("exit", code), call = NULL, code = code)))
  quit(save = "no", status = code)
}

# --- status and log ------------------------------------------------------------------
# The status file holds the current state in one line (00d reads it). The log
# keeps every state reported, so a later run never erases an earlier record.
log_messages <- function() {
  if (!file.exists(LOG_FILE)) return(character(0))
  sub("^[^ ]+  ", "", readLines(LOG_FILE, warn = FALSE, encoding = "UTF-8"))
}
log_line <- function(msg, stamp = now_utc()) {
  dir.create(REVIEW_DIR, showWarnings = FALSE, recursive = TRUE)
  lm <- log_messages()
  if (length(lm) && identical(lm[length(lm)], msg)) return(invisible())  # same state: no new line
  cat(sprintf("%s  %s\n", stamp, msg), file = LOG_FILE, append = TRUE)
}
seed_log <- function() {
  # first run of this version: carry the existing status line into the log
  if (!file.exists(LOG_FILE) && file.exists(STATUS_FILE)) {
    cur <- readLines(STATUS_FILE, warn = FALSE, encoding = "UTF-8")
    if (length(cur) && nzchar(cur[1])) log_line(cur[1], stamp = "(before-this-log)")
  }
}
set_status <- function(msg) {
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
  ln <- readLines(path, warn = FALSE, encoding = "UTF-8")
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
read_windows <- function() {
  if (!file.exists(WINDOWS_FILE)) return(NULL)
  w <- tryCatch(read_chr(WINDOWS_FILE), error = function(e) NULL)
  if (is.null(w) || !all(c("refuse_from", "refuse_until") %in% names(w)))
    input_problem(WINDOWS_FILE, "it must be a CSV file with the columns refuse_from and refuse_until")
  if (!nrow(w)) return(NULL)
  from <- strict_date(w$refuse_from)
  if (any(is.na(from))) input_problem(WINDOWS_FILE, "a refuse_from date is missing or is not YYYY-MM-DD")
  until <- strict_date(w$refuse_until)
  if (any(is.na(until) & !is.na(w$refuse_until))) input_problem(WINDOWS_FILE, "a refuse_until date is not YYYY-MM-DD")
  lifted <- as_instant(if ("lifted_at_utc" %in% names(w)) w$lifted_at_utc else rep(NA_character_, nrow(w)))
  # no moment on record: the script's own fetches count from the end of the first accepted day
  gap <- is.na(lifted) & !is.na(until)
  if (any(gap)) lifted[gap] <- as.POSIXct(paste(as.character(until[gap] + 1), "00:00:00"), tz = "UTC")
  data.frame(from = from, until = until, lifted_at = lifted, stringsAsFactors = FALSE)
}
window_reason <- function(date_txt, instant_txt, problem, windows) {
  # NA = the page may be read; otherwise why it is refused
  if (is.null(windows)) return(NA_character_)
  d <- strict_date(date_txt)
  if (is.na(d)) return(paste0(if (is.na(problem)) "no capture date on record" else problem,
                              "; a page without a capture date is not read while a period of reported compromise is on file"))
  inst <- as_instant(instant_txt)
  for (i in seq_len(nrow(windows))) {
    w <- windows[i, ]
    inside <- if (!is.na(inst)) d >= w$from && (is.na(w$lifted_at) || inst < w$lifted_at)
              else d >= w$from && (is.na(w$until) || d < w$until)
    if (inside) return(sprintf("captured %s, inside the period from %s to %s when the portal was reported compromised",
                               if (!is.na(inst)) instant_txt else date_txt, as.character(w$from),
                               if (is.na(w$until)) "(not yet closed)" else as.character(w$until)))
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
  ln <- readLines(PROV_FILE, warn = FALSE, encoding = "UTF-8")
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
FETCH_COLS <- c("url", "file", "fetch_time_utc", "http_status", "outcome", "ended_run", "content_type", "bytes", "md5")
read_fetch_log <- function() {
  if (!file.exists(FETCH_LOG)) return(empty_df(FETCH_COLS))
  fl <- tryCatch(read_chr(FETCH_LOG), error = function(e) NULL)
  if (is.null(fl)) return(empty_df(FETCH_COLS))
  for (cc in FETCH_COLS) if (!cc %in% names(fl)) fl[[cc]] <- rep(NA_character_, nrow(fl))
  fl[FETCH_COLS]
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
               # the moment of capture, where the script fetched the page itself
               capture_instant = if (is.na(why) && is_fetch[k]) txt[k] else NA_character_,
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
            dissalow = "disallow", allow = "allow", crawldelay = "crawl-delay", sitemap = "sitemap", host = "host")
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
    } else if (key %in% c("disallow", "allow", "crawl-delay")) {
      last_was_ua <- FALSE
      g <- length(groups)
      if (key == "disallow") groups[[g]]$disallow <- c(groups[[g]]$disallow, val)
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
  paste0("https://", HOST, if (!nzchar(p$rest)) "/" else if (startsWith(p$rest, "/")) p$rest else paste0("/", p$rest))
}
url_path <- function(url) { p <- sub("^[A-Za-z]+://[^/?#]*", "", url); if (nzchar(p)) p else "/" }
resolve_url <- function(loc, from) {
  if (is.null(loc) || is.na(loc) || !nzchar(trimws(loc))) return(NA_character_)
  tryCatch(xml2::url_absolute(trimws(loc), from), error = function(e) NA_character_)
}
detail_id_in <- function(url) {
  m <- regmatches(url, regexec("/agreement/detail/([0-9]+)(\\.html?)?/?([?#].*)?$", url))[[1]]
  if (length(m) >= 2) m[2] else NA_character_
}

# --- polite fetching ---------------------------------------------------------------------------
net <- new.env()
net_reset <- function() {
  net$last <- Sys.time() - 3600; net$n <- 0L; net$gap <- MIN_GAP; net$halt <- NA_character_
  net$rules <- list(disallow = character(0), crawl_delay = NA_real_)
  net$seen <- character(0); net$streak <- 0L; net$rejected <- 0L
}
net_reset()
http_get <- function(url, getter = NULL) {
  # one request, redirects NOT followed here (each hop is a request of its
  # own). The hold is checked HERE, on every request: nothing above this
  # function can send a request past it.
  if (network_hold()) return(list(ok = FALSE, hold = TRUE, error = "a hold is in force: no request is made"))
  if (is.null(getter)) getter <- httr::GET
  r <- tryCatch(getter(url, httr::user_agent(UA), httr::timeout(TIMEOUT),
                       httr::config(followlocation = 0L)),
                error = function(e) e)
  if (inherits(r, "error")) return(list(ok = FALSE, error = gsub("\\s+", " ", conditionMessage(r))))
  h <- httr::headers(r)
  list(ok = TRUE, status = httr::status_code(r),
       content_type = if (is.null(h[["content-type"]])) NA_character_ else h[["content-type"]],
       location = if (is.null(h[["location"]])) NA_character_ else h[["location"]],
       body = httr::content(r, "raw"))
}
log_fetch <- function(url, file, status, outcome, content_type = NA, bytes = NA, md5 = NA, ended_run = FALSE) {
  fl <- read_fetch_log()
  fl <- rbind(fl, data.frame(url = url, file = file, fetch_time_utc = now_utc(),
                             http_status = as.character(status), outcome = outcome,
                             ended_run = if (ended_run) "yes" else NA_character_,
                             content_type = as.character(content_type), bytes = as.character(bytes),
                             md5 = as.character(md5), stringsAsFactors = FALSE))
  dir.create(RAW, showWarnings = FALSE, recursive = TRUE)
  write.csv(fl, FETCH_LOG, row.names = FALSE, na = "")
}
polite_get <- function(url) {
  # nothing under a hold, nothing after a halt, no address twice in a run,
  # never sooner than net$gap seconds after the previous answer
  skip <- function(why) list(ok = FALSE, error = paste("not requested:", why), skipped = TRUE)
  if (file.exists(HOLD_FILE)) { net$halt <- "a hold is in force"; return(skip(net$halt)) }
  if (!is.na(net$halt)) return(skip(net$halt))
  if (url %in% net$seen) return(skip("this address was already requested in this run"))
  if (net$n >= MAX_REQUESTS) { net$halt <- "the request cap of this run was reached"; return(skip(net$halt)) }
  wait <- net$gap - as.numeric(difftime(Sys.time(), net$last, units = "secs"))
  if (wait > 0) Sys.sleep(wait)
  net$n <- net$n + 1L; net$seen <- c(net$seen, url)
  r <- http_get(url)
  net$last <- Sys.time()
  if (isTRUE(r$hold)) { net$n <- net$n - 1L; net$halt <- "a hold is in force"; return(skip(net$halt)) }
  r
}
REDIRECTS <- c(301, 302, 303, 307, 308)
html_doc <- function(x) {
  # a parsed document, or NULL when there is nothing to parse (an empty or
  # blank file gives a document without a root, on which every query fails)
  doc <- tryCatch(read_html(x), error = function(e) NULL)
  if (is.null(doc)) return(NULL)
  ok <- tryCatch(length(xml_find_all(doc, "//*")) > 0, error = function(e) FALSE)
  if (isTRUE(ok)) doc else NULL
}
UPPER <- "ABCDEFGHIJKLMNOPQRSTUVWXYZ"; LOWER <- "abcdefghijklmnopqrstuvwxyz"
# the heading of the deposit table, wherever it sits: any short piece of text
# that says "Instruments of Ratification" (plural: a row's own label,
# "Instrument of Ratification", is not the heading)
HEADING_XPATH <- sprintf("//*[not(self::script) and not(self::style) and not(self::html) and not(self::body) and not(self::head) and not(self::title) and not(self::table) and not(self::tbody) and not(self::thead) and not(.//table) and string-length(normalize-space(.)) < 90 and contains(translate(normalize-space(.), '%s', '%s'), 'instruments of ratification')]", UPPER, LOWER)
looks_like <- function(kind, body, content_type, expect_id = NA_character_) {
  # is the answer the page that was asked for? A block, an error or a
  # substitute page served with HTTP 200 must not be cached under its name.
  # NA = it looks right; otherwise the reason it does not.
  if (!is.na(content_type) && !grepl("html", content_type, ignore.case = TRUE))
    return(sprintf("content type is %s, not HTML", content_type))
  if (length(body) < 200) return("the body is shorter than 200 bytes")
  doc <- html_doc(body)
  if (is.null(doc)) return("the body does not parse as HTML")
  hrefs <- html_attr(html_elements(doc, xpath = "//*[@href]"), "href")
  if (kind == "listing" && !any(grepl("/agreement/detail/[0-9]+", hrefs)))
    return("no link to a detail page: not a listing page")
  if (kind == "detail") {
    # something only a detail page has: the deposit heading, a link to a
    # deposited instrument, or a link to its own address
    own <- !is.na(expect_id) && any(grepl(sprintf("/agreement/detail/%s([^0-9]|$)", expect_id), hrefs))
    if (length(html_elements(doc, xpath = HEADING_XPATH)) == 0 && !any(grepl("/media/download/", hrefs)) && !own)
      return("neither the 'Instruments of Ratification' heading, nor a link to a deposited instrument, nor a link to its own address: not a detail page")
  }
  NA_character_
}
cached_file <- function(file) {
  # the saved copy of this page, whatever the letter case or .htm/.html
  if (!dir.exists(RAW)) return(character(0))
  stem <- tolower(sub("\\.html?$", "", file, ignore.case = TRUE))
  have <- list.files(RAW)
  have[grepl("\\.html?$", have, ignore.case = TRUE) & tolower(sub("\\.html?$", "", have, ignore.case = TRUE)) == stem]
}
known_gone <- function(url) {
  # an address the log records as "not found" is not asked for again
  fl <- read_fetch_log()
  any(fl$url %in% url & fl$http_status %in% c("404", "410"))
}
fetch_page <- function(url, file, kind, hops = 0L, asked = url) {
  # returns the outcome in words; a cached page is never fetched twice
  if (length(cached_file(file))) return("cached")
  if (!is.na(net$halt)) return(paste("not requested:", net$halt))
  if (!same_host(url)) return("not requested: another host")
  url <- canonical(url)
  if (known_gone(url)) return("not requested: the log records this address as not found")
  if (!robots_allows(url_path(url), net$rules)) {
    log_fetch(url, "", NA, "skipped: robots.txt disallows this address")
    return("skipped: robots.txt disallows this address")
  }
  r <- polite_get(url)
  if (isTRUE(r$skipped)) return(r$error)
  if (!r$ok) {
    log_fetch(url, "", NA, paste("failed:", r$error), ended_run = TRUE)
    net$halt <- paste("a request failed:", r$error)
    return(paste("failed:", r$error))
  }
  st <- r$status
  unusable <- function(why, end_now = FALSE) {
    net$streak <- net$streak + 1L
    if (kind == "listing") net$halt <- sprintf("the site root was not usable (%s)", why)
    else if (end_now) net$halt <- why
    else if (net$streak >= 2L) net$halt <- "two pages in a row were not usable"
    why
  }
  if (st %in% REDIRECTS) {
    target <- resolve_url(r$location, url)
    if (is.na(target) || !same_host(target)) {
      log_fetch(url, "", st, paste("redirect away from the host, not followed:", r$location), ended_run = TRUE)
      net$halt <- paste0(url, " redirects away from the host (", r$location, "): not followed")
      return("redirect to another host: not followed")
    }
    target <- canonical(target)
    log_fetch(url, "", st, paste("redirect to", target))
    if (target %in% net$seen) {
      net$halt <- paste0(url, " redirects to an address already requested in this run (", target, ")")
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
    net$halt <- sprintf("HTTP %d on %s", st, url)
    return(paste("HTTP", st))
  }
  why <- tryCatch(looks_like(kind, r$body, r$content_type, detail_id_in(asked)),
                  error = function(e) paste("the body could not be inspected:", gsub("\\s+", " ", conditionMessage(e))))
  tf <- tempfile(); writeBin(r$body, tf); md5_body <- unname(tools::md5sum(tf)); unlink(tf)
  same_body <- FALSE
  if (is.na(why) && dir.exists(RAW)) {
    others <- list.files(RAW, pattern = "\\.html?$", full.names = TRUE, ignore.case = TRUE)
    if (length(others) && md5_body %in% unname(tools::md5sum(others))) {
      why <- "the same body was already saved under another name"; same_body <- TRUE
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
  writeBin(r$body, file.path(RAW, file))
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

# titles: which instrument on file does a heading fit best?
STOP_WORDS <- c("the", "of", "on", "to", "for", "and", "a", "an", "in", "under", "asean", "by", "with", "between", "among")
title_tokens <- function(s) {
  if (is.null(s) || length(s) != 1 || is.na(s)) return(character(0))
  s <- tolower(gsub("\\([^)]*\\)", " ", s))          # drop "(title inferred ...)" and acronyms in brackets
  tk <- unlist(strsplit(gsub("[^a-z0-9]+", " ", s), " "))
  tk <- setdiff(tk[nzchar(tk)], STOP_WORDS)
  unique(sub("(?<=[a-z]{3})s$", "", tk, perl = TRUE))  # services -> service, ships -> ship
}
INSTRUMENT_WORDS <- "agreement|protocol|treaty|memorandum|arrangement|declaration|charter|convention|framework"
identify_title <- function(candidates, id, ref) {
  # ref: data frame (instrument_id, title) of every instrument with a title on
  # file. A heading is scored against each: first the share of the
  # instrument's title words it carries, then the share of its own words that
  # the instrument's title carries. "confirmed": for some heading this
  # instrument is the single best fit and the heading carries at least 80% of
  # its title's words; "contradicted": no heading confirms and another
  # instrument is the single best fit of one that well, or a heading that
  # reads like an instrument title shares few words with this one;
  # "unclear": anything else (no usable heading, or a tie between siblings).
  candidates <- unique(candidates[!is.na(candidates) & nzchar(candidates)])
  me <- match(id, ref$instrument_id)
  if (is.na(me) || !length(title_tokens(ref$title[me])))
    return(list(verdict = "unclear", note = "no title on file for this instrument"))
  if (!length(candidates)) return(list(verdict = "unclear", note = "no heading read"))
  rt <- lapply(ref$title, title_tokens)
  res <- list()
  for (cn in candidates) {
    ct <- title_tokens(cn)
    if (length(ct) < 2) next
    s1 <- vapply(rt, function(t) if (length(t)) mean(t %in% ct) else 0, numeric(1))
    s2 <- vapply(rt, function(t) if (length(t)) mean(ct %in% t) else 0, numeric(1))
    top <- which(s1 == max(s1)); top <- top[s2[top] == max(s2[top])]
    res[[length(res) + 1]] <- list(heading = cn, top_ids = ref$instrument_id[top], top_s1 = max(s1), me_s1 = s1[me],
                                   inst_like = grepl(INSTRUMENT_WORDS, cn, ignore.case = TRUE) && length(ct) >= 3)
  }
  if (!length(res)) return(list(verdict = "unclear", note = "no heading long enough to compare"))
  strong <- Filter(function(x) x$top_s1 >= 0.8, res)
  for (x in strong) if (identical(x$top_ids, id))
    return(list(verdict = "confirmed", note = sprintf("'%s'", x$heading)))
  for (x in strong) if (!id %in% x$top_ids)
    return(list(verdict = "contradicted", note = sprintf("'%s' is the title of %s", x$heading, paste(x$top_ids, collapse = " / "))))
  for (x in strong)
    return(list(verdict = "unclear", note = sprintf("'%s' fits %s equally", x$heading, paste(x$top_ids, collapse = " / "))))
  for (x in res) if (x$inst_like && x$me_s1 < 0.34)
    return(list(verdict = "contradicted", note = sprintf("'%s' shares few words with the title on file", x$heading)))
  list(verdict = "unclear", note = sprintf("'%s' fits no title on file well", res[[1]]$heading))
}

LISTING_COLS <- c("portal_id_page", "detail_id_page", "title", "text_pdf_url", "signature_cell",
                  "d_signature", "eif_clause_text", "clause_like", "status_text", "eif_cell_text",
                  "eif_cell_found", "d_eif", "row_parse", "n_cells", "n_fields", "source_file", "capture_time")
DEPOSIT_COLS <- c("page_detail_id", "member", "d_rat", "date_basis", "dates_in_row", "document_type",
                  "act_type", "act_two_named", "pdf_url", "upload_ts", "table_found_by", "source_file", "capture_time")
PAGE_COLS <- c("page_detail_id", "source_file", "capture_time", "table_found_by", "n_member_rows",
               "n_unread_rows", "unread_rows", "page_titles")
header_pick <- function(cells_txt, rx, not = NULL) {
  lx <- tolower(cells_txt)
  h <- which(grepl(rx, lx) & (if (is.null(not)) TRUE else !grepl(not, lx)))
  if (length(h)) h[1] else NA_integer_
}
parse_listing <- function(file) {
  doc <- html_doc(file)
  if (is.null(doc)) return(NULL)
  links <- html_elements(doc, xpath = "//a[contains(@href, '/agreement/detail/')]")
  if (length(links) == 0) return(NULL)
  kinds <- new.env()
  force_kinds <- function(tb, hc) {
    # the columns about entry into force: which holds the clause, which the
    # date? The header decides where it says "date" or "provision"; otherwise
    # the column's own cells do (dates are short, clauses are not)
    key <- xml_path(tb)
    got <- get0(key, envir = kinds, inherits = FALSE)
    if (!is.null(got)) return(got)
    fj <- which(grepl("force|eif|effect", tolower(hc)) & !grepl("status", tolower(hc)))
    res <- list()
    if (length(fj)) {
      sets <- lapply(xml_find_all(tb, ".//tr"), function(tr) txt(html_elements(tr, xpath = "./td")))
      sets <- sets[vapply(sets, length, integer(1)) == length(hc)]
      for (j in fj) {
        hj <- tolower(hc[j])
        col <- vapply(sets, function(cs) cs[j], character(1)); col <- col[!is.na(col) & nzchar(col)]
        shortish <- if (length(col)) mean(nchar(col) <= 40 & !grepl(CLAUSE_WORDS, col, ignore.case = TRUE)) else NA_real_
        res[[as.character(j)]] <- if (grepl("date", hj)) "date"
          else if (grepl("provision|clause|article|requirement|condition", hj)) "clause"
          else if (is.na(shortish)) "unknown" else if (shortish >= 0.5) "date" else "clause"
      }
    }
    assign(key, res, envir = kinds)
    res
  }
  rows <- lapply(links, function(a) {
    row <- xml_find_first(a, "ancestor::tr[1]")
    in_table <- !inherits(row, "xml_missing")
    if (!in_table)
      row <- xml_find_first(a, "ancestor::*[.//a[contains(@href, '/media/download/')]][1]")
    if (inherits(row, "xml_missing")) return(NULL)
    cells <- html_elements(row, xpath = "./td|./th")
    if (!length(cells)) cells <- html_elements(row, xpath = "./*")
    if (!length(cells)) return(NULL)
    ct <- txt(cells)
    pdf <- html_element(row, xpath = ".//a[contains(@href, '/media/download/')]")
    has_pdf <- !inherits(pdf, "xml_missing")
    status_txt <- txt(a)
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
    hm <- NULL
    if (in_table) {
      tb <- xml_find_first(row, "ancestor::table[1]")
      hdr <- xml_find_first(tb, ".//tr[th][1]")
      if (!inherits(hdr, "xml_missing")) {
        hc <- txt(html_elements(hdr, xpath = "./th|./td"))
        if (length(hc) == length(ct))
          hm <- list(num = header_pick(hc, "^(no\\.?|number|#)$|^no\\b"),
                     title = header_pick(hc, "title|instrument|agreement|name", "status|date|force"),
                     signature = header_pick(hc, "sign"),
                     status = header_pick(hc, "status"),
                     force = force_kinds(tb, hc))
      }
    }
    cell <- function(i) if (!is.null(i) && length(i) == 1 && !is.na(i) && i <= length(ct)) ct[i] else NA_character_
    by_header <- !is.null(hm) && sum(!is.na(c(hm$num, hm$title, hm$status))) >= 2
    eif_txt <- NA_character_; eif_found <- FALSE; clause <- NA_character_
    if (by_header) {
      num <- cell(hm$num)
      if (is.na(title)) title <- cell(hm$title)
      sig_cell <- cell(hm$signature)
      dj <- as.integer(names(hm$force)[unlist(hm$force) == "date"])
      cj <- as.integer(names(hm$force)[unlist(hm$force) == "clause"])
      if (length(dj) == 1) { eif_txt <- cell(dj); eif_found <- TRUE }
      if (length(cj) >= 1) clause <- cell(cj[1])
    } else {
      rest <- setdiff(seq_along(ct), c(pdf_ix, det_ix))   # never the title cell or the status cell
      numc <- ct[rest][grepl("^[0-9]{1,3}(\\.[0-9]{1,2})?\\.?$", ct[rest])]
      num <- if (length(numc)) numc[1] else NA_character_
      other <- ct[rest]
      other <- other[!is.na(other) & nzchar(other) & !(other %in% numc)]
      has_date <- vapply(other, function(o) length(find_dates(o)) > 0, logical(1))
      clausey <- grepl(CLAUSE_WORDS, other, ignore.case = TRUE) & nchar(other) > 40
      datec <- other[has_date & !clausey & nchar(other) <= 120]
      # without a header the first date cell is the signature and a second
      # one, if there is one, the EIF date. A lone date cell is the signature:
      # every instrument was signed, not every one is in force
      sig_cell <- if (length(datec)) datec[1] else NA_character_
      if (length(datec) >= 2) { eif_txt <- datec[length(datec)]; eif_found <- TRUE }
      long <- other[!(other %in% datec)]
      long <- long[grepl(CLAUSE_WORDS, long, ignore.case = TRUE)]   # a clause can be short ("Upon signature.")
      clause <- if (length(long)) long[which.max(nchar(long))] else NA_character_
    }
    d_eif <- if (is.na(eif_txt)) as.Date(NA) else first_date(eif_txt)
    d_sig <- if (!is.na(sig_cell)) first_date(sig_cell) else as.Date(NA)
    if (!is.na(clause) && !nzchar(clause)) clause <- NA_character_
    did <- sub("^.*/agreement/detail/([0-9]+)(\\.html?)?.*$", "\\1", html_attr(a, "href"))
    fields <- c(num, title, sig_cell, clause, eif_txt)
    data.frame(
      portal_id_page = if (is.na(num)) NA_character_ else sub("\\.$", "", clean_txt(num)),
      detail_id_page = if (grepl("^[0-9]+$", did)) did else NA_character_,
      title = title,
      text_pdf_url = if (has_pdf) abs_url(html_attr(pdf, "href")) else NA_character_,
      signature_cell = sig_cell,
      d_signature = as.character(d_sig),
      eif_clause_text = clause,
      clause_like = as.character(!is.na(clause) && grepl(CLAUSE_WORDS, clause, ignore.case = TRUE)),
      status_text = status_txt,
      eif_cell_text = eif_txt,
      eif_cell_found = as.character(eif_found),
      d_eif = as.character(d_eif),
      row_parse = if (by_header) "header row" else "row rules (no usable header)",
      n_cells = as.character(length(ct)),
      n_fields = as.character(sum(!is.na(fields) & nzchar(fields))),
      source_file = basename(file), capture_time = NA_character_,
      stringsAsFactors = FALSE)
  })
  out <- do.call(rbind, rows[!vapply(rows, is.null, logical(1))])
  if (is.null(out)) NULL else out[LISTING_COLS]
}
detail_id_of <- function(files) sub("^detail_([0-9]+)\\.html?$", "\\1", basename(files), ignore.case = TRUE)
direct_rows <- function(tb) xml_find_all(tb, "./tr | ./tbody/tr | ./thead/tr | ./tfoot/tr")
deposit_like <- function(ct) {
  # a row of a deposit table: a cell that is a member's name, and a short cell holding a date
  length(ct) >= 2 && any(!is.na(member_cell(ct))) &&
    any(vapply(ct, function(x) length(find_dates(x)) > 0 && nchar(x) <= 80, logical(1)))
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
parse_detail <- function(file) {
  # returns list(page = one row about the page, deposits = one row per record)
  did <- detail_id_of(file)
  page <- data.frame(page_detail_id = did, source_file = basename(file), capture_time = NA_character_,
                     table_found_by = "no table read", n_member_rows = "0", n_unread_rows = "0",
                     unread_rows = NA_character_, page_titles = NA_character_, stringsAsFactors = FALSE)
  doc <- html_doc(file)
  if (is.null(doc)) { page$table_found_by <- "the file is empty or does not parse as HTML"; return(list(page = page, deposits = NULL)) }
  heads <- txt(html_elements(doc, xpath = "//title|//h1|//h2|//h3"))
  heads <- unique(heads[nzchar(heads)])
  page$page_titles <- if (length(heads)) paste(heads, collapse = " | ") else NA_character_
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
    if (length(hc) >= 2 && all(is.na(iso3(hc))) && !length(dates_in(hc)) &&
        any(grepl("date|member|country|document|instrument|type", hc, ignore.case = TRUE))) {
      # the date column: one that names deposit or receipt, before one that
      # names a note, a signature or the instrument's own date
      dcol <- header_pick(hc, "deposit|receipt|receiv|lodg")
      if (is.na(dcol)) dcol <- header_pick(hc, "date", "note|sign|dated")
      if (is.na(dcol)) dcol <- header_pick(hc, "date")
      hm <- list(member = header_pick(hc, "member|country|state|party|government"), date = dcol,
                 type = header_pick(hc, "document|type|instrument", "date|member|country|state|party"))
      n_hdr <- length(hc); hdr_ix <- k
      break
    }
    if (length(hc) >= 2 && any(!is.na(iso3(hc)))) break            # data began: there is no header row
  }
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
              ct[is.na(member_cell(ct)) & !vapply(ct, is_date_cell, logical(1)) & nzchar(ct)],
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
                    detail_id = xw$portal_detail_id, stringsAsFactors = FALSE)
  if (file.exists(FINAL_PATH)) {
    fin <- readRDS(FINAL_PATH)
    tcol <- intersect(c("title_any", "instrument_name"), names(fin))
    if (length(tcol)) {
      ft <- fin[!duplicated(fin$instrument_id), ]
      t2 <- as.character(ft[[tcol[1]]])[match(ref$instrument_id, as.character(ft$instrument_id))]
      ref$title <- ifelse(is.na(t2), ref$title, t2)
    }
  }
  list(scope = scope, bk = bk, afas = afas,
       ref = ref[!is.na(ref$title), c("instrument_id", "title")],
       ids_on_file = ref[!is.na(ref$detail_id), c("instrument_id", "detail_id")])
}

# --- online run --------------------------------------------------------------------------------------
fallback_words <- function() sprintf("Fallback: save the pages listed in %s under %s/, list them in %s, and run `Rscript r10_portal_pilot.R`.",
                                     file.path(PORTAL_DIR, "pilot_scope.csv"), RAW, PROV_FILE)
run_online <- function(scope) {
  if (!requireNamespace("httr", quietly = TRUE)) stop("httr is needed for the online mode")
  dir.create(RAW, showWarnings = FALSE, recursive = TRUE)
  today <- format(Sys.Date())
  # a run that ended on a refusal is not repeated within the hour, and a new
  # run never starts sooner than the gap after the last request on record
  fl <- read_fetch_log()
  if (nrow(fl)) {
    as_time <- function(x) suppressWarnings(as.POSIXct(x, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"))
    ended <- fl[fl$ended_run %in% "yes", , drop = FALSE]
    if (nrow(ended)) {
      t_end <- as_time(ended$fetch_time_utc[nrow(ended)])
      if (!is.na(t_end) && as.numeric(difftime(Sys.time(), t_end, units = "secs")) < COOL_OFF) {
        set_status(paste0("WAIT ", today, ": the last online run ended at ", ended$fetch_time_utc[nrow(ended)], " on '",
                          ended$outcome[nrow(ended)], "'. No new online run before ",
                          format(t_end + COOL_OFF, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"), ". Nothing was requested."))
        finish(4)
      }
    }
    t_last <- as_time(fl$fetch_time_utc[nrow(fl)])
    if (!is.na(t_last)) net$last <- max(net$last, t_last)
  }
  robots_url <- paste0(BASE, "/robots.txt")
  # reachability: one request for robots.txt, which the run needs anyway
  r <- polite_get(robots_url); hops <- 0L; cur <- robots_url
  while (isTRUE(r$ok) && r$status %in% REDIRECTS && hops < MAX_HOPS) {
    target <- resolve_url(r$location, cur)
    if (is.na(target) || !same_host(target)) {
      log_fetch(cur, "", r$status, paste("redirect away from the host, not followed:", r$location), ended_run = TRUE)
      set_status(paste0("STOPPED ", today, ": robots.txt on ", HOST, " redirects away from the host (", r$location,
                        "). Not followed; pilot not run; no other route tried."))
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
  if (!isTRUE(r$ok)) {
    # a refusal by this environment's own proxy never reached the site: it is
    # logged, but it does not start the one-hour wait that a refusal by the
    # site does
    by_proxy <- grepl("proxy|CONNECT tunnel", r$error, ignore.case = TRUE)
    log_fetch(cur, "", NA, paste0("failed: ", r$error, if (by_proxy) " (refused by this environment's proxy; the site was not contacted)" else ""),
              ended_run = !by_proxy)
    set_status(paste0("BLOCKED ", today, ": ", HOST, " cannot be reached from this environment (", r$error,
                      if (by_proxy) "; the environment's own proxy refuses the host, so the site was not contacted" else "",
                      "). Pilot not run; no other route tried. ", fallback_words()))
    finish(4)
  }
  st <- r$status
  if (st %in% c(404, 410)) {
    log_fetch(cur, "", st, "no robots.txt on the site: no rules", r$content_type, length(r$body))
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
      set_status(paste0("STOPPED ", today, ": robots.txt on ", HOST, " asks for ", net$rules$crawl_delay,
                        " s between requests, more than this script will wait (", MAX_CRAWL_DELAY, " s). Pilot not run."))
      finish(5)
    }
    net$gap <- max(MIN_GAP, net$rules$crawl_delay)
  }
  if (!robots_allows("/", net$rules) || !robots_allows("/agreement/detail/1.html", net$rules)) {
    set_status(paste0("STOPPED ", today, ": robots.txt on ", HOST, " disallows the pages the pilot needs for this agent. Pilot not run."))
    finish(5)
  }
  # the site root is kept as the first listing page (the address of the other
  # listing pages is not known yet: see the header)
  res <- c(listing_home = fetch_page(paste0(BASE, "/"), "listing_home.html", "listing"))
  for (i in which(!is.na(scope$portal_detail_id)))
    res[scope$instrument_id[i]] <- fetch_page(scope$detail_url[i],
                                               sprintf("detail_%s.html", scope$portal_detail_id[i]), "detail")
  # second pass, once: detail ids that a listing row gives for pilot
  # instruments without an id on file
  lf <- list.files(RAW, pattern = "^listing.*\\.html?$", full.names = TRUE, ignore.case = TRUE)
  ls <- do.call(rbind, lapply(lf, function(f) tryCatch(parse_listing(f), error = function(e) NULL)))
  if (!is.null(ls)) {
    need <- scope %>% filter(is.na(portal_detail_id), !is.na(portal_id))
    for (i in seq_len(nrow(need))) {
      hit <- ls$detail_id_page[ls$portal_id_page %in% need$portal_id[i]]
      hit <- unique(hit[!is.na(hit) & grepl("^[0-9]+$", hit)])
      if (length(hit) == 1 && !hit %in% scope$portal_detail_id)
        res[need$instrument_id[i]] <- fetch_page(sprintf("%s/agreement/detail/%s.html", BASE, hit),
                                                 sprintf("detail_%s.html", hit), "detail")
    }
  }
  tb <- table(sub(":.*$", "", res))
  cat(sprintf("Requests made: %d. Outcomes: %s.%s\n", net$n,
              paste(sprintf("%s %d", names(tb), as.integer(tb)), collapse = "; "),
              if (is.na(net$halt)) "" else paste0(" Requests ended early: ", net$halt, ".")))
  invisible(res)
}

# --- the pilot --------------------------------------------------------------------------------------
main <- function(args = commandArgs(trailingOnly = TRUE)) {
  known <- c("--online", "--offline", "--scope")
  bad <- setdiff(args, known)
  if (length(bad)) {
    cat(sprintf("Unknown argument(s): %s. Use --online, --offline (the default) or --scope. Nothing was done.\n",
                paste(sprintf("'%s'", bad), collapse = " ")))
    finish(2)
  }
  if (sum(known %in% args) > 1) {
    cat("--online, --offline and --scope cannot be combined. Nothing was done.\n")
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
  if (ONLINE) run_online(scope)

  all_files <- list.files(RAW, pattern = "^(listing.*|detail_[0-9]+)\\.html?$", full.names = TRUE,
                          ignore.case = TRUE)
  bad_input <- function(e) {
    set_status(paste0("STOPPED ", today, ": ", if (is.null(e$file)) PROV_FILE else e$file, " cannot be read: ", conditionMessage(e),
                      ". No page was read.", drop_results()))
    finish(7)
  }
  windows <- tryCatch(read_windows(), r10_input = bad_input)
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

  # one file that cannot be parsed must not stop the run
  safe <- function(f, fun) tryCatch(fun(f), error = function(e) {
    add_check(TP, NA, NA, "a readable page", basename(f), "not tested",
              sprintf("the file could not be parsed (%s)", gsub("\\s+", " ", conditionMessage(e))))
    NULL
  })
  listing <- do.call(rbind, lapply(listing_files, safe, fun = parse_listing))
  if (is.null(listing)) listing <- empty_df(LISTING_COLS)
  pd <- lapply(detail_files, safe, fun = parse_detail)
  pages <- do.call(rbind, lapply(pd, function(x) x$page))
  if (is.null(pages)) pages <- empty_df(PAGE_COLS)
  deposits <- do.call(rbind, lapply(pd, function(x) x$deposits))
  if (is.null(deposits)) deposits <- empty_df(DEPOSIT_COLS)
  listing$capture_time <- unname(ctime[listing$source_file])
  pages$capture_time <- unname(ctime[pages$source_file])
  deposits$capture_time <- unname(ctime[deposits$source_file])

  # ---- listing rows -> pilot instruments (this is the crosswalk under test) ----
  # a row is matched on the detail-page id where one is on file, else on the
  # portal number as the page prints it (text, so 20.10 is not 20.1). A row is
  # refused when its id belongs to another instrument or its title is another
  # instrument's
  listing <- listing[order(-num_id(listing$n_fields)), , drop = FALSE]            # the fuller copy of a row first
  listing <- listing[!duplicated(listing[c("portal_id_page", "detail_id_page")]), , drop = FALSE]
  rownames(listing) <- NULL
  inst <- scope %>% select(instrument_id, portal_id, detail_id_on_file = portal_detail_id,
                           detail_id_source, short_title)
  ix <- rep(NA_integer_, nrow(inst)); how <- rep(NA_character_, nrow(inst)); row_title <- rep(NA_character_, nrow(inst))
  owner_of <- function(did) sc$ids_on_file$instrument_id[sc$ids_on_file$detail_id %in% did]
  for (i in seq_len(nrow(inst))) {
    id <- inst$instrument_id[i]
    by_id <- if (is.na(inst$detail_id_on_file[i])) integer(0) else
      which(listing$detail_id_page %in% inst$detail_id_on_file[i])
    by_num <- if (is.na(inst$portal_id[i])) integer(0) else which(listing$portal_id_page %in% inst$portal_id[i])
    pick <- NA_integer_; via_how <- NA_character_
    if (length(by_id) >= 1) {
      # among the rows with this id: the one that prints the instrument's
      # number, then the fullest
      pref <- by_id[order(!(listing$portal_id_page[by_id] %in% inst$portal_id[i]), -num_id(listing$n_fields[by_id]))]
      pick <- pref[1]; via_how <- "detail-page id"
      if (length(by_id) > 1)
        add_check(TX, id, NA, "one listing row", sprintf("%d rows link to detail %s", length(by_id), inst$detail_id_on_file[i]),
                  "listed", sprintf("more than one listing row carries this detail-page id; the one printing %s (or the fullest) is used", inst$portal_id[i]))
      pg <- listing$portal_id_page[pick]
      add_check(TX, id, NA, inst$portal_id[i], pg,
                if (is.na(pg)) "not tested" else if (identical(pg, inst$portal_id[i])) "same" else "DIFFERS",
                if (is.na(pg)) "portal number not read on the listing row" else "portal number on file vs the number printed on the row with this detail-page id")
      if (length(setdiff(by_num, by_id)))
        add_check(TX, id, NA, sprintf("detail %s", inst$detail_id_on_file[i]),
                  paste("detail", paste(unique(listing$detail_id_page[setdiff(by_num, by_id)]), collapse = ", ")),
                  "DIFFERS", sprintf("another listing row prints portal number %s but links to a different detail page", inst$portal_id[i]))
    } else if (length(by_num) >= 1) {
      # a match on the number alone: never a row whose id is on file for another instrument
      foreign <- vapply(by_num, function(k) { o <- owner_of(listing$detail_id_page[k]); length(o) > 0 && !id %in% o }, logical(1))
      if (any(foreign))
        add_check(TX, id, NA, "this instrument's row", paste("detail", paste(listing$detail_id_page[by_num[foreign]], collapse = ", ")),
                  "DIFFERS", sprintf("a row prints portal number %s but its detail-page id is on file for %s; it is not used for this instrument",
                                     inst$portal_id[i], paste(unique(unlist(lapply(listing$detail_id_page[by_num[foreign]], owner_of))), collapse = ", ")))
      ok_num <- by_num[!foreign]
      if (length(ok_num) == 1) {
        pick <- ok_num; via_how <- "portal number"
        if (!is.na(inst$detail_id_on_file[i]))
          add_check(TX, id, NA, inst$detail_id_on_file[i], listing$detail_id_page[ok_num],
                    "DIFFERS", "the row printing this portal number links to a detail page other than the one on file; both ids are kept")
      } else if (length(ok_num) > 1)
        add_check(TX, id, NA, "one listing row", sprintf("%d rows print portal number %s", length(ok_num), inst$portal_id[i]),
                  "not tested", "ambiguous: several listing rows print this portal number and no detail-page id is on file to choose by")
    }
    if (!is.na(pick)) {
      tv <- identify_title(listing$title[pick], id, ref)
      row_title[i] <- tv$verdict
      if (tv$verdict == "contradicted") {
        add_check(TX, id, NA, ref$title[match(id, ref$instrument_id)], listing$title[pick], "DIFFERS",
                  sprintf("the listing row matched by its %s carries another instrument's title (%s); the row is not used", via_how, tv$note))
        pick <- NA_integer_; via_how <- NA_character_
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
  # whose page is it? the headings on the page, else the listing row that links to it
  pt <- lapply(seq_len(nrow(pages)), function(i) {
    if (is.na(pages$instrument_id[i])) return(list(verdict = NA_character_, note = NA_character_))
    identify_title(if (is.na(pages$page_titles[i])) character(0) else strsplit(pages$page_titles[i], " | ", fixed = TRUE)[[1]],
                   pages$instrument_id[i], ref)
  })
  pages$title_on_page <- vapply(pt, function(x) x$verdict, character(1))
  pages$title_note <- vapply(pt, function(x) x$note, character(1))
  row_confirms <- vapply(seq_len(nrow(pages)), function(i) {
    k <- match(pages$instrument_id[i], inst$instrument_id)
    !is.na(k) && inst$listing_row[k] && inst$title_vs_file[k] %in% "confirmed" &&
      inst$detail_id_page[k] %in% pages$page_detail_id[i]
  }, logical(1))
  pages$identity <- ifelse(is.na(pages$instrument_id), NA_character_,
                    ifelse(pages$title_on_page %in% "contradicted", "contradicted",
                    ifelse(pages$title_on_page %in% "confirmed", "confirmed by the page's own heading",
                    ifelse(row_confirms, "confirmed by the listing row that links to the page", "not confirmed"))))
  # a page can carry a test only if its deposit table was found under its
  # heading and read in full, with at least one member row, and its title is
  # not another instrument's
  pages$usable <- !is.na(pages$instrument_id) & pages$table_found_by %in% "heading" &
    num_id(pages$n_member_rows) >= 1 & num_id(pages$n_unread_rows) == 0 & !pages$identity %in% "contradicted"
  pages$why_not <- case_when(
    is.na(pages$instrument_id) ~ "the page is not linked to a pilot instrument",
    pages$identity %in% "contradicted" ~ paste0("the page carries another instrument's title (", pages$title_note, ")"),
    !pages$table_found_by %in% "heading" ~ paste0("deposit table not read under its heading (", pages$table_found_by, ")"),
    num_id(pages$n_unread_rows) > 0 ~ paste0(pages$n_unread_rows, " row(s) of the deposit table could not be read: ", coalesce(pages$unread_rows, "")),
    num_id(pages$n_member_rows) < 1 ~ "the deposit table on the page has no member row",
    TRUE ~ NA_character_)
  for (i in which(is.na(pages$instrument_id)))
    add_check(TX, NA, NA, "a pilot instrument", pages$source_file[i], "not tested",
              "saved detail page is not linked to any pilot instrument (no id on file and no listing row gives this id)")
  for (i in which(pages$identity %in% "contradicted"))
    add_check(TX, pages$instrument_id[i], NA, ref$title[match(pages$instrument_id[i], ref$instrument_id)], pages$page_titles[i], "DIFFERS",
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

  inst_out <- inst %>%
    left_join(pages %>% filter(!is.na(instrument_id), !duplicated(instrument_id)) %>%
                transmute(instrument_id, detail_file = source_file, detail_table_found_by = table_found_by,
                          detail_member_rows = n_member_rows, detail_unread_rows = n_unread_rows,
                          detail_identity = identity, detail_title_note = title_note,
                          detail_usable = usable, detail_capture_time = capture_time),
              by = "instrument_id") %>%
    select(instrument_id, portal_id, portal_id_page, portal_detail_id, detail_id_on_file, detail_id_source,
           detail_id_page, listing_row, matched_by, short_title, title, title_vs_file, text_pdf_url,
           signature_cell, d_signature, eif_clause_text, clause_like, status_text, status_norm,
           eif_cell_text, eif_cell_found, d_eif, row_parse, source_file, capture_time, detail_file,
           detail_table_found_by, detail_member_rows, detail_unread_rows, detail_identity, detail_title_note,
           detail_usable, detail_capture_time)
  write.csv(inst_out, file.path(PORTAL_DIR, "pilot_instruments.csv"), row.names = FALSE, na = "")
  write.csv(dep, file.path(PORTAL_DIR, "pilot_deposits.csv"), row.names = FALSE, na = "")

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
                     sprintf("the member has no row in the table read in full under its heading (page %s)", idn))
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
                                        ifelse(is.na(r1$document_type), "not read", paste0("'", r1$document_type, "'")),
                                        "not tested", "document type not read on the row, so the act type could not be compared")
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

  # ---- acceptance test 3: status and EIF date against HP's entries ----
  fin <- if (file.exists(FINAL_PATH)) readRDS(FINAL_PATH) else NULL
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
      # status, both directions
      if (is.na(cmp$status_norm[i]))
        add_check(T3, id, NA, cmp$hp_status[i], paste0("'", cmp$status_text[i], "'"), "not tested", "status wording on the row not recognised")
      else if (is.na(cmp$hp_status[i]))
        add_check(T3, id, NA, "blank", cmp$status_norm[i], "listed", "status: HP's cell is blank; the portal's value is shown for information")
      else add_check(T3, id, NA, cmp$hp_status[i], cmp$status_norm[i],
                     if (identical(cmp$hp_status[i], cmp$status_norm[i])) "same" else "DIFFERS", "status")
      # EIF date, both directions. "None shown" is said only of an EIF cell
      # that was identified and holds no figure; a cell that holds figures
      # the date reader could not read is "not read", never "none"
      ecell <- cmp$eif_cell_text[i]
      found <- cmp$eif_cell_found[i] %in% "TRUE"
      shown <- if (!is.na(cmp$d_eif[i])) cmp$d_eif[i]
               else if (found && (is.na(ecell) || !grepl("[0-9]", ecell))) "none shown"
               else NA_character_
      why_unread <- if (!found) "the EIF date cell was not identified on the row" else sprintf("the EIF cell was not read ('%s')", ecell)
      if (!cmp$hp_examined[i])
        add_check(T3, id, NA, "not examined", coalesce(shown, "not read"), "listed", "EIF date: HP has not examined this EIF; the portal's value is shown for information")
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
    cl <- inst_out$eif_clause_text[i]
    if (is.na(cl) || !nzchar(cl)) add_check(T4, id, NA, "clause text", NA, "DIFFERS", "MISSING: no clause text on the row")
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
      add_check(TJ, paste(ids, collapse = ";"), jn$member[i], "one PDF under each instrument",
                if (shared) "the same PDF address" else "different PDF addresses",
                if (shared) "same" else "DIFFERS", "joint instrument on file (HP's read) vs the PDF addresses on the member's rows")
    }
  }

  chk <- if (length(checks)) unique(do.call(rbind, checks)) else
    empty_df(c("test", "instrument_id", "member", "expected", "scraped", "result", "note"))
  write.csv(chk, file.path(REVIEW_DIR, "r10_pilot_checks.csv"), row.names = FALSE, na = "")
  write.csv(chk[!chk$result %in% "same", , drop = FALSE], file.path(REVIEW_DIR, "r10_pilot_mismatch.csv"),
            row.names = FALSE, na = "")
  # tests 1 and 4 must hold: PASS or FAIL. Tests 2 and 3 are comparisons whose
  # differences are listed for HP: they are not passed or failed
  verdict <- function(tst, must) {
    x <- chk[chk$test == tst & chk$result != "listed", , drop = FALSE]
    n <- sub(" .*$", "", tst)
    if (!nrow(x)) return(sprintf("%s: NOT RUN (no check made)", n))
    nd <- sum(x$result == "DIFFERS"); nn <- sum(x$result == "not tested"); ns <- sum(x$result == "same")
    if (must) sprintf("%s: %s (%d agree, %d differ, %d not tested)", n,
                      if (nd > 0) "FAIL" else if (nn > 0) "INCOMPLETE" else "PASS", ns, nd, nn)
    else sprintf("%s: %s, %d difference(s) listed (%d agree, %d not tested)", n,
                 if (nn > 0) "INCOMPLETE" else "COMPARED", nd, ns, nn)
  }
  rest <- chk[!chk$test %in% c(T1, T2, T3, T4), , drop = FALSE]
  other <- rest[rest$result %in% "DIFFERS", , drop = FALSE]
  n_unconf <- sum(pages$usable & !grepl("^confirmed", pages$identity))
  set_status(paste0(
    sprintf("RUN %s (%s%s): %d listing page(s) and %d detail page(s) read%s; %d of %d pilot instruments with a listing row, %d with a usable detail page%s; %d deposit record(s). ",
            today, if (ONLINE) "online" else "offline, saved pages",
            if (is.null(hold)) "" else paste0("; hold in force, only pages captured before ", as.character(hold$since)),
            length(listing_files), length(detail_files),
            if (length(excluded)) sprintf(" (%d more present but not read: %s)", length(excluded), paste(head(excluded, 3), collapse = "; ")) else "",
            sum(inst_out$listing_row), nrow(inst_out), sum(inst_out$detail_usable %in% TRUE),
            if (n_unconf) sprintf(" (%d of them without a confirmed title: their 'no record' rows are not tested)", n_unconf) else "",
            nrow(dep)),
    "Test ", verdict(T1, TRUE), ". Test ", verdict(T2, FALSE), ". Test ", verdict(T3, FALSE), ". Test ", verdict(T4, TRUE), ". ",
    sprintf("Other differences: %d", nrow(other)),
    if (nrow(other)) paste0(" (", paste(sprintf("%s: %d", names(table(other$test)), as.integer(table(other$test))), collapse = "; "), ")") else "",
    sprintf("; other checks not made: %d. ", sum(rest$result %in% "not tested")),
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
