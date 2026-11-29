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
#
# THE HOLD. If data/portal/HOLD.txt exists, the script makes no request at
# all, whatever flag is given, and reads a saved page only if
# data/portal/raw/_provenance.csv says it was captured before the hold's
# `since` date. Only HP lifts the hold (by saying so; the file is then removed).
#
# Conduct (addendum 16L): robots.txt is honoured (wildcards, end anchors and
# Crawl-delay included); at most one request every two seconds; raw HTML is
# cached under data/portal/raw/ with its fetch time; a cached page is never
# fetched twice. If the site cannot be reached the script stops, says so, and
# does NOT try another route. A refusal, a throttle or a time-out at any point
# ends the requests of that run. Redirects are followed only within the same
# host, one polite request per hop. A page that does not look like a portal
# page is not cached under the expected name.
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
#
# Exit status: 0 the pilot ran (or --scope); 2 bad arguments; 3 hold in force;
# 4 the site could not be reached or refused; 5 robots.txt forbids the run;
# 6 no page to read.
#
# What the online mode can and cannot fetch. It requests robots.txt, the site
# root (kept as the first listing page) and the detail page of every pilot
# instrument whose detail-page id is on file (the crosswalk takes ids from the
# seed and from HP's inst_status_source cells); then, once, the detail pages
# whose id it finds on a listing row. It does NOT know the address of the
# other listing pages: that pattern has to be read off the first real page and
# added here. Until then a listing row the root does not show is "not tested".
#
# STATUS OF THE PARSER: written from the addendum's description of the pages
# (a listing row carries the portal number, the title linked to the text PDF
# under /media/download/<YYYYMMDDhhmmss>.pdf, place and date of signature, the
# entry-into-force clause, the status linked to /agreement/detail/<n>.html and
# the EIF date; a detail page carries the "Instruments of Ratification"
# table: member, date, document type linked to the instrument PDF). It has
# not yet met a real page. Its code paths are exercised on made-up pages by
# tests/test_r10_pilot.R. Expect to adjust the row rules on first contact.
# Where the parser cannot be sure what it read, the check is reported as
# "not tested", never as agreeing.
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
UA <- paste0(UA_TOKEN, "/0.2 (academic research; at most one request every 2 s)")
MIN_GAP <- 2            # seconds between the starts of two requests
MAX_REQUESTS <- 80      # hard cap for one run, redirect hops included
TIMEOUT <- 40           # seconds
MAX_CRAWL_DELAY <- 120  # a longer Crawl-delay stops the run instead
MAX_HOPS <- 3           # same-host redirects followed per page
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
PROV_FILE <- file.path(RAW, "_provenance.csv")
FETCH_LOG <- file.path(RAW, "_fetch_log.csv")
STATUS_FILE <- file.path(REVIEW_DIR, "r10_pilot_status.txt")
LOG_FILE <- file.path(REVIEW_DIR, "r10_pilot_log.txt")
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
set_status <- function(msg, keep_current = FALSE) {
  seed_log()
  log_line(msg)
  cat(msg, "\n")
  if (keep_current && file.exists(STATUS_FILE)) {
    cat("(status file left as it was; this line is in the log)\n")
    return(invisible())
  }
  dir.create(REVIEW_DIR, showWarnings = FALSE, recursive = TRUE)
  writeLines(msg, STATUS_FILE)
}
last_record_before_hold <- function() {
  lm <- log_messages()
  lm <- lm[!grepl("^HOLD", lm)]
  if (!length(lm)) return(NA_character_)
  x <- lm[length(lm)]
  # the first sentence is the record; the rest is advice that the hold supersedes
  sub("^(.*?[.)])\\s+(Pilot not run|Fallback|Save the pages).*$", "\\1", x, perl = TRUE)
}

# --- the hold ---------------------------------------------------------------------------
read_hold <- function() {
  if (!file.exists(HOLD_FILE)) return(NULL)
  ln <- readLines(HOLD_FILE, warn = FALSE, encoding = "UTF-8")
  kv <- function(k) {
    h <- grep(sprintf("^\\s*%s\\s*:", k), ln, value = TRUE, ignore.case = TRUE)
    if (length(h)) trimws(sub("^[^:]*:", "", h[1])) else NA_character_
  }
  since <- tryCatch(as.Date(kv("since")), error = function(e) as.Date(NA))
  list(since = since, reason = kv("reason"), reported_by = kv("reported_by"))
}

# --- provenance of saved pages -------------------------------------------------------------
# A file's time stamp does not survive an upload through git, so a hand-saved
# page gets its capture date from data/portal/raw/_provenance.csv:
#   file, captured_on (YYYY-MM-DD: the day the portal served the page; for an
#   archived copy, the day of the archive's snapshot), source, saved_by, note
read_prov <- function() {
  if (!file.exists(PROV_FILE))
    return(data.frame(file = character(0), captured_on = character(0), source = character(0),
                      saved_by = character(0), note = character(0), stringsAsFactors = FALSE))
  p <- read_chr(PROV_FILE)
  for (cc in c("file", "captured_on", "source", "saved_by", "note"))
    if (!cc %in% names(p)) p[[cc]] <- NA_character_
  p
}
read_fetch_log <- function() {
  cols <- c("url", "file", "fetch_time_utc", "http_status", "outcome", "content_type", "bytes", "md5")
  if (!file.exists(FETCH_LOG))
    return(as.data.frame(setNames(replicate(length(cols), character(0), simplify = FALSE), cols),
                         stringsAsFactors = FALSE))
  fl <- read_chr(FETCH_LOG)
  for (cc in cols) if (!cc %in% names(fl)) fl[[cc]] <- NA_character_
  fl[cols]
}
capture_time <- function(files) {
  # the script's own fetch (latest successful one) first, then HP's provenance row
  fl <- read_fetch_log(); pv <- read_prov()
  vapply(basename(files), function(f) {
    hit <- fl$fetch_time_utc[fl$file %in% f & fl$outcome %in% "saved"]
    if (length(hit)) return(max(hit))
    pd <- pv$captured_on[pv$file %in% f]
    pd <- pd[!is.na(pd)]
    if (length(pd)) pd[length(pd)] else NA_character_
  }, character(1), USE.NAMES = FALSE)
}
capture_date <- function(files)
  as.Date(vapply(substr(capture_time(files), 1, 10), function(s)
    tryCatch(as.character(as.Date(s)), error = function(e) NA_character_), character(1)))

# --- robots.txt -----------------------------------------------------------------------------
parse_robots <- function(raw_or_text, ua_token = UA_TOKEN) {
  # returns the Disallow patterns and the Crawl-delay that apply to this agent.
  # Rules addressed to "*" and rules addressed to this agent are BOTH applied
  # (stricter than the standard asks); Allow lines are ignored (stricter too).
  if (is.raw(raw_or_text)) {
    b <- raw_or_text
    if (length(b) >= 3 && identical(b[1:3], as.raw(c(0xEF, 0xBB, 0xBF)))) b <- b[-(1:3)]
    text <- ascii_text(b)
  } else text <- paste(raw_or_text, collapse = "\n")
  lines <- unlist(strsplit(text, "\r\n|\r|\n"))
  lines <- trimws(sub("#.*$", "", lines))
  lines <- lines[nzchar(lines)]
  groups <- list(); last_was_ua <- FALSE
  for (ln in lines) {
    if (!grepl(":", ln, fixed = TRUE)) next
    key <- tolower(trimws(sub(":.*$", "", ln)))
    val <- trimws(sub("^[^:]*:", "", ln))
    if (key == "user-agent") {
      if (!last_was_ua) groups[[length(groups) + 1]] <-
          list(agents = character(0), disallow = character(0), crawl_delay = NA_real_)
      groups[[length(groups)]]$agents <- c(groups[[length(groups)]]$agents, tolower(val))
      last_was_ua <- TRUE
    } else if (key %in% c("disallow", "allow", "crawl-delay")) {
      last_was_ua <- FALSE
      if (!length(groups)) next
      g <- length(groups)
      if (key == "disallow") groups[[g]]$disallow <- c(groups[[g]]$disallow, val)
      if (key == "crawl-delay") groups[[g]]$crawl_delay <- suppressWarnings(as.numeric(val))
    }
  }
  tok <- tolower(ua_token)
  mine <- Filter(function(g) any(g$agents == "*") ||
                   any(nzchar(g$agents) & (startsWith(tok, g$agents) | startsWith(g$agents, tok))), groups)
  dis <- unlist(lapply(mine, function(g) g$disallow))
  dis <- unique(dis[!is.na(dis) & nzchar(dis)])
  cd <- suppressWarnings(max(unlist(lapply(mine, function(g) g$crawl_delay)), na.rm = TRUE))
  list(disallow = if (is.null(dis)) character(0) else dis,
       crawl_delay = if (is.finite(cd)) cd else NA_real_, n_groups = length(groups))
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
url_path <- function(url) { p <- sub("^https?://[^/]+", "", url); if (nzchar(p)) p else "/" }
url_host <- function(url) tolower(sub("^https?://([^/:]+).*$", "\\1", url))
same_host <- function(url) grepl("^https://", url) && identical(url_host(url), HOST)
resolve_url <- function(loc, from) {
  if (is.null(loc) || is.na(loc) || !nzchar(loc)) return(NA_character_)
  if (grepl("^https?://", loc)) return(loc)
  if (startsWith(loc, "//")) return(paste0("https:", loc))
  if (startsWith(loc, "/")) return(paste0(sub("^(https?://[^/]+).*$", "\\1", from), loc))
  paste0(sub("[^/]*$", "", sub("[?#].*$", "", from)), loc)
}

# --- polite fetching ---------------------------------------------------------------------------
net <- new.env()
net$last <- Sys.time() - 3600; net$n <- 0L; net$gap <- MIN_GAP; net$halt <- NA_character_
net$rules <- list(disallow = character(0), crawl_delay = NA_real_)
http_get <- function(url) {
  # one request, redirects NOT followed here (each hop is a request of its own)
  r <- tryCatch(httr::GET(url, httr::user_agent(UA), httr::timeout(TIMEOUT),
                          httr::config(followlocation = 0L)),
                error = function(e) e)
  if (inherits(r, "error")) return(list(ok = FALSE, error = gsub("\\s+", " ", conditionMessage(r))))
  h <- httr::headers(r)
  list(ok = TRUE, status = httr::status_code(r),
       content_type = if (is.null(h[["content-type"]])) NA_character_ else h[["content-type"]],
       location = if (is.null(h[["location"]])) NA_character_ else h[["location"]],
       body = httr::content(r, "raw"))
}
log_fetch <- function(url, file, status, outcome, content_type = NA, bytes = NA, md5 = NA) {
  fl <- read_fetch_log()
  fl <- rbind(fl, data.frame(url = url, file = file, fetch_time_utc = now_utc(),
                             http_status = as.character(status), outcome = outcome,
                             content_type = as.character(content_type), bytes = as.character(bytes),
                             md5 = as.character(md5), stringsAsFactors = FALSE))
  dir.create(RAW, showWarnings = FALSE, recursive = TRUE)
  write.csv(fl, FETCH_LOG, row.names = FALSE, na = "")
}
polite_get <- function(url) {
  # never faster than one request every net$gap seconds; nothing after a halt
  if (!is.na(net$halt)) return(list(ok = FALSE, error = paste("not requested:", net$halt), skipped = TRUE))
  if (net$n >= MAX_REQUESTS) {
    net$halt <- "request cap reached for this run"
    return(list(ok = FALSE, error = net$halt, skipped = TRUE))
  }
  wait <- net$gap - as.numeric(difftime(Sys.time(), net$last, units = "secs"))
  if (wait > 0) Sys.sleep(wait)
  net$last <- Sys.time(); net$n <- net$n + 1L
  http_get(url)
}
halting_status <- function(st) st %in% c(401, 403, 407, 429) || st >= 500
REDIRECTS <- c(301, 302, 303, 307, 308)
page_text <- function(body) {
  doc <- tryCatch(read_html(body), error = function(e) NULL)
  if (is.null(doc)) return(NULL)
  doc
}
looks_like <- function(kind, body, content_type) {
  # a weak check that the answer is a portal page and not a block, an error or
  # a substitute page served with HTTP 200
  if (!is.na(content_type) && !grepl("html", content_type, ignore.case = TRUE))
    return(sprintf("content type is %s, not HTML", content_type))
  if (length(body) < 200) return("the body is shorter than 200 bytes")
  doc <- page_text(body)
  if (is.null(doc)) return("the body does not parse as HTML")
  if (kind == "listing" &&
      length(html_elements(doc, xpath = "//a[contains(@href, '/agreement/detail/')]")) == 0)
    return("no link to a detail page: not a listing page")
  if (kind == "detail" && !grepl("asean", html_text(doc), ignore.case = TRUE))
    return("the page does not mention ASEAN")
  NA_character_
}
fetch_page <- function(url, file, kind, hops = 0L) {
  # returns the outcome in words; a cached page is never fetched twice
  dest <- file.path(RAW, file)
  if (file.exists(dest)) return("cached")
  if (!is.na(net$halt)) return(paste("not requested:", net$halt))
  if (!same_host(url)) return("not requested: another host")
  if (!robots_allows(url_path(url), net$rules)) {
    log_fetch(url, "", NA, "skipped: robots.txt disallows this address")
    return("skipped: robots.txt disallows this address")
  }
  r <- polite_get(url)
  if (isTRUE(r$skipped)) return(r$error)
  if (!r$ok) {
    log_fetch(url, "", NA, paste("failed:", r$error))
    net$halt <- paste("a request failed:", r$error)
    return(paste("failed:", r$error))
  }
  st <- r$status
  if (st %in% REDIRECTS) {
    target <- resolve_url(r$location, url)
    log_fetch(url, "", st, paste("redirect to", target))
    if (is.na(target) || !same_host(target)) {
      net$halt <- sprintf("%s redirects to another host (%s): not followed", url, target)
      return("redirect to another host: not followed")
    }
    if (hops >= MAX_HOPS) return("too many redirects: not followed")
    return(fetch_page(target, file, kind, hops + 1L))
  }
  if (halting_status(st)) {
    log_fetch(url, "", st, "refused or failing: requests end here", r$content_type, length(r$body))
    net$halt <- sprintf("HTTP %d on %s", st, url)
    return(paste("HTTP", st))
  }
  if (st != 200) {
    log_fetch(url, "", st, "not saved", r$content_type, length(r$body))
    return(paste("HTTP", st))
  }
  why <- looks_like(kind, r$body, r$content_type)
  if (!is.na(why)) {
    dir.create(REJECTED, showWarnings = FALSE, recursive = TRUE)
    writeBin(r$body, file.path(REJECTED, file))
    log_fetch(url, file.path("_rejected", file), st, paste("rejected:", why), r$content_type, length(r$body))
    return(paste("rejected:", why))
  }
  dir.create(RAW, showWarnings = FALSE, recursive = TRUE)
  writeBin(r$body, dest)
  log_fetch(url, file, st, "saved", r$content_type, length(r$body), unname(tools::md5sum(dest)))
  "saved"
}

# --- parsing -----------------------------------------------------------------------------------
MEMBERS <- c("brunei" = "BRN", "cambodia" = "KHM", "indonesia" = "IDN", "lao" = "LAO",
             "malaysia" = "MYS", "myanmar" = "MMR", "philippines" = "PHL",
             "singapore" = "SGP", "thailand" = "THA", "viet" = "VNM", "timor" = "TLS")
iso3 <- function(x) {
  lx <- tolower(x)
  out <- rep(NA_character_, length(x))
  for (k in names(MEMBERS)) out[is.na(out) & grepl(k, lx, fixed = TRUE)] <- MEMBERS[[k]]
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
  # read from a fixed English table (not the session's locale). A two-digit
  # year is NOT read: better no date than the year 19.
  s <- clean_txt(s)
  if (is.na(s) || !nzchar(s)) return(as.Date(character(0)))
  pats <- list(
    list("\\b([0-9]{1,2})(?:st|nd|rd|th)?[ -]([A-Za-z]{3,9})\\.?,?[ -]([0-9]{4})\\b", "dMy"),
    list("\\b([A-Za-z]{3,9})\\.? ([0-9]{1,2})(?:st|nd|rd|th)?,? ([0-9]{4})\\b", "Mdy"),
    list("\\b([0-9]{4})-([0-9]{2})-([0-9]{2})\\b", "ymd"),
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
        dmy = mk_date(g[4], g[3], g[2]))   # day first, as the portal writes its dates
      if (!is.na(dt)) found[[length(found) + 1]] <- list(pos = m[i], date = dt)
    }
  }
  if (!length(found)) return(as.Date(character(0)))
  pos <- vapply(found, function(f) f$pos, numeric(1))
  dts <- as.Date(vapply(found, function(f) as.character(f$date), character(1)))
  unique(dts[order(pos)])
}
first_date <- function(s) { d <- find_dates(s); if (length(d)) d[1] else as.Date(NA) }
is_date_cell <- function(s) {
  # a cell that holds a date and little else (not a date quoted inside a clause)
  s <- clean_txt(s)
  if (is.na(s) || !length(find_dates(s))) return(FALSE)
  nchar(s) <= 40
}
act_of <- function(x) {
  lx <- tolower(x)
  ifelse(grepl("ratif", lx), "ratification",
  ifelse(grepl("access|acced", lx), "accession",
  ifelse(grepl("accept", lx), "acceptance",
  ifelse(grepl("approv", lx), "approval",
  ifelse(grepl("notif", lx), "notification", NA_character_)))))
}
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
STOP_WORDS <- c("the", "of", "on", "to", "for", "and", "a", "an", "in", "under", "asean", "by", "with")
title_tokens <- function(s) {
  s <- tolower(gsub("\\([^)]*\\)", " ", s))          # drop "(title inferred ...)" and acronyms in brackets
  tk <- unlist(strsplit(gsub("[^a-z0-9]+", " ", s), " "))
  setdiff(tk[nzchar(tk)], STOP_WORDS)
}
track_of <- function(s) {
  ls <- tolower(s)
  if (grepl("air transport", ls)) "air" else if (grepl("financial", ls)) "finance" else "general"
}
title_check <- function(seed_title, candidates, use_track = FALSE) {
  # "confirmed": some heading on the page carries most of the seed title's
  # words (and, in the AFAS family, sits on the same track: general, air
  # transport or financial services); "contradicted": no heading confirms and
  # one that reads like an instrument title shares few of the words or sits on
  # another track; otherwise "unclear" (the seed titles are short forms, so a
  # partial overlap proves nothing either way)
  candidates <- candidates[!is.na(candidates) & nzchar(candidates)]
  if (is.na(seed_title) || !nzchar(seed_title)) return("no seed title")
  st <- title_tokens(seed_title)
  if (!length(st) || !length(candidates)) return("unclear")
  share <- vapply(candidates, function(cn) mean(st %in% title_tokens(cn)), numeric(1))
  same_track <- vapply(candidates, function(cn) !use_track || track_of(cn) == track_of(seed_title), logical(1))
  if (any(share >= 0.6 & same_track)) return("confirmed")
  inst_like <- grepl("agreement|protocol|treaty|memorandum|arrangement|declaration|charter",
                     candidates, ignore.case = TRUE) &
    vapply(candidates, function(cn) length(title_tokens(cn)) >= 3, logical(1))
  if (any(inst_like & (share < 0.34 | (share >= 0.6 & !same_track)))) return("contradicted")
  "unclear"
}
is_afas <- function(id) floor(num_id(id)) %in% 61

LISTING_COLS <- c("portal_id_page", "detail_id_page", "title", "text_pdf_url", "signature_cell",
                  "d_signature", "eif_clause_text", "clause_like", "status_text", "d_eif",
                  "row_parse", "n_cells", "source_file", "capture_time")
DEPOSIT_COLS <- c("page_detail_id", "member", "d_rat", "dates_in_row", "document_type", "act_type",
                  "pdf_url", "upload_ts", "table_found_by", "source_file", "capture_time")
PAGE_COLS <- c("page_detail_id", "source_file", "capture_time", "table_found_by", "n_member_rows",
               "page_titles")
empty_df <- function(cols) as.data.frame(setNames(replicate(length(cols), character(0), simplify = FALSE), cols),
                                         stringsAsFactors = FALSE)
header_map <- function(cells_txt) {
  # which column is which, from a header row's words; NA where not found
  lx <- tolower(cells_txt)
  pick <- function(rx, not = NULL) {
    h <- which(grepl(rx, lx) & (if (is.null(not)) TRUE else !grepl(not, lx)))
    if (length(h)) h[1] else NA_integer_
  }
  list(num = pick("^(no\\.?|number|#)$|^no\\b"),
       title = pick("title|instrument|agreement|name", not = "status|date"),
       signature = pick("sign"),
       clause = pick("force|eif", not = "date|status"),
       status = pick("status"),
       eif = pick("(force|eif).*date|date.*(force|eif)"),
       member = pick("member|country|state|party"),
       date = pick("date"),
       type = pick("document|instrument|type"))
}
parse_listing <- function(file) {
  doc <- tryCatch(read_html(file), error = function(e) NULL)
  if (is.null(doc)) return(NULL)
  links <- html_elements(doc, xpath = "//a[contains(@href, '/agreement/detail/')]")
  if (length(links) == 0) return(NULL)
  rows <- lapply(links, function(a) {
    row <- xml_find_first(a, "ancestor::tr[1]")
    in_table <- !inherits(row, "xml_missing")
    if (!in_table)
      row <- xml_find_first(a, "ancestor::*[.//a[contains(@href, '/media/download/')]][1]")
    if (inherits(row, "xml_missing")) return(NULL)
    cells <- html_elements(row, xpath = "./td|./th")
    if (!length(cells)) cells <- html_elements(row, xpath = "./*")
    ct <- txt(cells)
    pdf <- html_element(row, xpath = ".//a[contains(@href, '/media/download/')]")
    has_pdf <- !inherits(pdf, "xml_missing")
    status_txt <- txt(a)
    has_link <- function(cell, frag)
      length(html_elements(cell, xpath = sprintf(".//a[contains(@href, '%s')]", frag))) > 0
    pdf_ix <- which(vapply(cells, has_link, logical(1), frag = "/media/download/"))
    det_ix <- which(vapply(cells, has_link, logical(1), frag = "/agreement/detail/"))
    # the title: the PDF link's own text when it reads like a title, else the
    # text of the cell that holds the link (a link that only says "Download")
    title <- NA_character_
    if (has_pdf) {
      lt <- txt(pdf)
      title <- if (length(title_tokens(lt)) >= 2) lt else if (length(pdf_ix))
        clean_txt(sub(lt, "", ct[pdf_ix[1]], fixed = TRUE)) else lt
      if (!is.na(title) && !nzchar(title)) title <- NA_character_
    }
    hm <- NULL
    if (in_table) {
      hdr <- xml_find_first(row, "ancestor::table[1]//tr[th][1]")
      if (!inherits(hdr, "xml_missing")) {
        hc <- txt(html_elements(hdr, xpath = "./th|./td"))
        if (length(hc) == length(ct)) hm <- header_map(hc)
      }
    }
    cell <- function(i) if (!is.null(i) && !is.na(i) && i <= length(ct)) ct[i] else NA_character_
    by_header <- !is.null(hm) && sum(!is.na(unlist(hm[c("num", "title", "status")]))) >= 2
    if (by_header) {
      num <- cell(hm$num)
      if (is.na(title)) title <- cell(hm$title)
      sig_cell <- cell(hm$signature); clause <- cell(hm$clause)
      eif_txt <- cell(hm$eif)
      d_eif <- if (is.na(eif_txt)) as.Date(NA) else first_date(eif_txt)
    } else {
      rest <- setdiff(seq_along(ct), c(pdf_ix, det_ix))   # never the title cell or the status cell
      numc <- ct[rest][grepl("^[0-9]{1,3}(\\.[0-9]{1,2})?\\.?$", ct[rest])]
      num <- if (length(numc)) numc[1] else NA_character_
      other <- ct[rest]
      other <- other[!is.na(other) & nzchar(other) & !(other %in% numc)]
      datec <- other[vapply(other, is_date_cell, logical(1))]
      sigc <- other[vapply(other, function(o) length(find_dates(o)) > 0 && grepl("[A-Za-z]{3,}.*,", o) &&
                             nchar(o) <= 120 && !grepl(CLAUSE_WORDS, o, ignore.case = TRUE), logical(1))]
      sig_cell <- if (length(sigc)) sigc[1] else NA_character_
      long <- other[!(other %in% c(datec, sigc))]
      long <- long[grepl(CLAUSE_WORDS, long, ignore.case = TRUE)]   # a clause can be short ("Upon signature.")
      clause <- if (length(long)) long[which.max(nchar(long))] else NA_character_
      # the EIF date is a date standing in a cell of its own, never a date
      # quoted inside the clause; with several such cells, the last one
      eifc <- setdiff(datec, sig_cell)
      d_eif <- if (length(eifc)) first_date(eifc[length(eifc)]) else as.Date(NA)
    }
    d_sig <- if (!is.na(sig_cell)) first_date(sig_cell) else as.Date(NA)
    data.frame(
      portal_id_page = if (is.na(num)) NA_character_ else sub("\\.$", "", clean_txt(num)),
      detail_id_page = sub("^.*/agreement/detail/([0-9]+)\\.html?.*$", "\\1", html_attr(a, "href")),
      title = title,
      text_pdf_url = if (has_pdf) abs_url(html_attr(pdf, "href")) else NA_character_,
      signature_cell = sig_cell,
      d_signature = as.character(d_sig),
      eif_clause_text = clause,
      clause_like = as.character(!is.na(clause) && grepl(CLAUSE_WORDS, clause, ignore.case = TRUE)),
      status_text = status_txt,
      d_eif = as.character(d_eif),
      row_parse = if (by_header) "header row" else "row rules (no usable header)",
      n_cells = as.character(length(ct)),
      source_file = basename(file), capture_time = capture_time(file),
      stringsAsFactors = FALSE)
  })
  out <- do.call(rbind, rows[!vapply(rows, is.null, logical(1))])
  if (is.null(out)) NULL else out[LISTING_COLS]
}
detail_id_of <- function(files) sub("^detail_([0-9]+)\\.html?$", "\\1", basename(files), ignore.case = TRUE)
UPPER <- "ABCDEFGHIJKLMNOPQRSTUVWXYZ"; LOWER <- "abcdefghijklmnopqrstuvwxyz"
parse_detail <- function(file) {
  # returns list(page = one row about the page, deposits = one row per record)
  did <- detail_id_of(file)
  page <- data.frame(page_detail_id = did, source_file = basename(file),
                     capture_time = capture_time(file), table_found_by = "no table read",
                     n_member_rows = "0", page_titles = NA_character_, stringsAsFactors = FALSE)
  doc <- tryCatch(read_html(file), error = function(e) NULL)
  if (is.null(doc)) { page$table_found_by <- "the file does not parse as HTML"; return(list(page = page, deposits = NULL)) }
  heads <- txt(html_elements(doc, xpath = "//title|//h1|//h2|//h3"))
  heads <- unique(heads[nzchar(heads)])
  page$page_titles <- if (length(heads)) paste(heads, collapse = " | ") else NA_character_
  # the table that follows the "Instruments of Ratification" heading, wherever
  # that heading sits (a heading tag, bold text, a caption or a plain block)
  pick <- NULL; by <- "no table read"
  hx <- sprintf("//*[not(self::script) and not(self::style) and string-length(normalize-space(.)) < 90 and contains(translate(normalize-space(.), '%s', '%s'), 'of ratification')]", UPPER, LOWER)
  hn <- html_elements(doc, xpath = hx)
  for (h in hn) {
    tb <- if (identical(xml_name(h), "caption")) xml_find_first(h, "ancestor::table[1]") else
      xml_find_first(h, "following::table[1]")
    if (!inherits(tb, "xml_missing")) { pick <- tb; by <- "heading"; break }
  }
  tabs <- html_elements(doc, "table")
  if (is.null(pick))
    for (tb in tabs) {
      rt <- txt(html_elements(tb, "tr"))
      if (any(!is.na(iso3(rt)) & vapply(rt, function(r) length(find_dates(r)) > 0, logical(1)))) {
        pick <- tb; by <- "fallback: first table with a member and a date (heading not found)"; break
      }
    }
  if (is.null(pick)) return(list(page = page, deposits = NULL))
  page$table_found_by <- by
  trs <- html_elements(pick, "tr")
  hm0 <- NULL; n_hdr <- 0L
  if (length(trs)) {
    hc <- txt(html_elements(trs[[1]], xpath = "./th|./td"))
    if (length(hc) && all(is.na(iso3(hc))) && any(grepl("date|member|country|document|instrument|type", hc, ignore.case = TRUE))) {
      hm0 <- header_map(hc); n_hdr <- length(hc)
    }
  }
  out <- lapply(trs, function(tr) {
    cells <- html_elements(tr, xpath = "./td")
    if (length(cells) < 2) return(NULL)
    ct <- txt(cells)
    hm <- if (!is.null(hm0) && length(ct) == n_hdr) hm0 else NULL
    mcell <- if (!is.null(hm) && !is.na(hm$member) && hm$member <= length(ct)) ct[hm$member] else ct
    mem <- iso3(mcell); mem <- mem[!is.na(mem)]
    if (!length(mem)) return(NULL)
    all_d <- do.call(c, lapply(ct, find_dates))
    d_main <- if (!is.null(hm) && !is.na(hm$date) && hm$date <= length(ct)) first_date(ct[hm$date]) else
      if (length(all_d)) all_d[1] else as.Date(NA)
    a <- html_element(tr, xpath = ".//a[contains(translate(@href, 'PDF', 'pdf'), '.pdf') or contains(@href, '/media/download/')]")
    has_a <- !inherits(a, "xml_missing")
    href <- if (has_a) abs_url(html_attr(a, "href")) else NA_character_
    # the document type: the type column if the header names one; else a cell
    # (or the link text) that names an act; never a bare "Download"
    cand <- c(if (!is.null(hm) && !is.na(hm$type) && hm$type <= length(ct)) ct[hm$type],
              ct[is.na(iso3(ct)) & !vapply(ct, is_date_cell, logical(1)) & nzchar(ct)],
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
    data.frame(page_detail_id = did, member = mem[1],
               d_rat = as.character(d_main),
               dates_in_row = paste(as.character(unique(all_d)), collapse = ";"),
               document_type = doc_type, act_type = act_of(doc_type), pdf_url = href,
               upload_ts = ts_fmt, table_found_by = by,
               source_file = basename(file), capture_time = capture_time(file),
               stringsAsFactors = FALSE)
  })
  out <- do.call(rbind, out[!vapply(out, is.null, logical(1))])
  page$n_member_rows <- as.character(if (is.null(out)) 0L else nrow(out))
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
  list(scope = scope, bk = bk, afas = afas)
}

# --- online run --------------------------------------------------------------------------------------
run_online <- function(scope) {
  if (!requireNamespace("httr", quietly = TRUE)) stop("httr is needed for the online mode")
  dir.create(RAW, showWarnings = FALSE, recursive = TRUE)
  robots_url <- paste0(BASE, "/robots.txt")
  # reachability: one request for robots.txt, which the run needs anyway
  r <- polite_get(robots_url); hops <- 0L; cur <- robots_url
  while (isTRUE(r$ok) && r$status %in% REDIRECTS && hops < MAX_HOPS) {
    target <- resolve_url(r$location, cur)
    log_fetch(cur, "", r$status, paste("redirect to", target))
    if (is.na(target) || !same_host(target)) {
      set_status(sprintf("STOPPED %s: robots.txt on %s redirects to another host (%s). Not followed; pilot not run; no other route tried.",
                         format(Sys.Date()), HOST, target))
      finish(5)
    }
    cur <- target; hops <- hops + 1L
    r <- polite_get(cur)
  }
  if (!isTRUE(r$ok)) {
    log_fetch(cur, "", NA, paste("failed:", r$error))
    set_status(sprintf("BLOCKED %s: %s cannot be reached from this environment (%s). Pilot not run; no other route tried. Fallback: save the pages listed in %s under %s/, list them in %s, and run `Rscript r10_portal_pilot.R`.",
                       format(Sys.Date()), HOST, r$error, file.path(PORTAL_DIR, "pilot_scope.csv"), RAW, PROV_FILE))
    finish(4)
  }
  st <- r$status
  if (st >= 500 || st %in% c(401, 403, 407, 429) || st %in% REDIRECTS) {
    log_fetch(cur, "", st, "robots.txt not obtained", r$content_type, length(r$body))
    set_status(sprintf("BLOCKED %s: %s did not serve robots.txt to this client (HTTP %d). Pilot not run; no other route tried. Fallback: save the pages listed in %s under %s/, list them in %s, and run `Rscript r10_portal_pilot.R`.",
                       format(Sys.Date()), HOST, st, file.path(PORTAL_DIR, "pilot_scope.csv"), RAW, PROV_FILE))
    finish(4)
  }
  if (st == 200) {
    head_txt <- tolower(ascii_text(r$body[seq_len(min(length(r$body), 300))]))
    if (grepl("<!doctype|<html|<head|<body", head_txt)) {
      log_fetch(cur, "", st, "rejected: an HTML page where robots.txt was asked for", r$content_type, length(r$body))
      set_status(sprintf("STOPPED %s: %s answered the robots.txt request with an HTML page, so its rules cannot be read. Pilot not run.",
                         format(Sys.Date()), HOST))
      finish(5)
    }
    writeBin(r$body, file.path(RAW, "robots.txt"))
    log_fetch(cur, "robots.txt", st, "saved", r$content_type, length(r$body),
              unname(tools::md5sum(file.path(RAW, "robots.txt"))))
    net$rules <- parse_robots(r$body)
  } else if (st %in% c(404, 410)) {
    log_fetch(cur, "", st, "no robots.txt on the site: no rules", r$content_type, length(r$body))
    net$rules <- list(disallow = character(0), crawl_delay = NA_real_)
  } else {
    log_fetch(cur, "", st, "robots.txt not obtained", r$content_type, length(r$body))
    set_status(sprintf("STOPPED %s: the robots.txt request on %s answered HTTP %d, which this script does not interpret. Pilot not run.",
                       format(Sys.Date()), HOST, st))
    finish(5)
  }
  cat(sprintf("robots.txt: %d disallow rule(s) apply; crawl delay %s.\n", length(net$rules$disallow),
              if (is.na(net$rules$crawl_delay)) "not set" else paste(net$rules$crawl_delay, "s")))
  if (!is.na(net$rules$crawl_delay)) {
    if (net$rules$crawl_delay > MAX_CRAWL_DELAY) {
      set_status(sprintf("STOPPED %s: robots.txt on %s asks for %s s between requests, more than this script will wait (%d s). Pilot not run.",
                         format(Sys.Date()), HOST, net$rules$crawl_delay, MAX_CRAWL_DELAY))
      finish(5)
    }
    net$gap <- max(MIN_GAP, net$rules$crawl_delay)
  }
  if (!robots_allows("/", net$rules) || !robots_allows("/agreement/detail/1.html", net$rules)) {
    set_status(sprintf("STOPPED %s: robots.txt on %s disallows the pages the pilot needs for this agent. Pilot not run.",
                       format(Sys.Date()), HOST))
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
  ls <- do.call(rbind, lapply(lf, parse_listing))
  if (!is.null(ls)) {
    need <- scope %>% filter(is.na(portal_detail_id), !is.na(portal_id))
    for (i in seq_len(nrow(need))) {
      hit <- ls$detail_id_page[ls$portal_id_page %in% need$portal_id[i]]
      hit <- unique(hit[!is.na(hit) & grepl("^[0-9]+$", hit)])
      if (length(hit) == 1)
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
                paste(bad, collapse = " ")))
    finish(2)
  }
  if (all(c("--online", "--offline") %in% args)) {
    cat("--online and --offline cannot be given together. Nothing was done.\n")
    finish(2)
  }
  ONLINE <- "--online" %in% args
  dir.create(RAW, showWarnings = FALSE, recursive = TRUE)
  dir.create(REVIEW_DIR, showWarnings = FALSE, recursive = TRUE)
  seed_log()

  sc <- build_scope(); scope <- sc$scope; bk <- sc$bk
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
    prev <- last_record_before_hold()
    set_status(sprintf("HOLD since %s (%s): %s No request is made while %s exists; --online was refused. Pilot not run.%s",
                       ifelse(is.na(hold$since), "an unreadable date", as.character(hold$since)),
                       ifelse(is.na(hold$reported_by), "reported", paste("reported by", hold$reported_by)),
                       ifelse(is.na(hold$reason), "", hold$reason), HOLD_FILE,
                       if (is.na(prev)) "" else paste0(" Last record before the hold: ", prev)))
    finish(3)
  }
  if (ONLINE) run_online(scope)

  all_files <- list.files(RAW, pattern = "^(listing.*|detail_[0-9]+)\\.html?$", full.names = TRUE,
                          ignore.case = TRUE)
  cdate <- capture_date(all_files)
  excluded <- character(0)
  if (!is.null(hold)) {
    ok <- !is.na(cdate) & !is.na(hold$since) & cdate < hold$since
    excluded <- basename(all_files[!ok])
    all_files <- all_files[ok]
    if (!length(all_files)) {
      prev <- last_record_before_hold()
      set_status(sprintf("HOLD since %s (%s): %s No request is made, and a saved page is read only if %s gives it a capture date before the hold; %s. Pilot not run.%s",
                         ifelse(is.na(hold$since), "an unreadable date", as.character(hold$since)),
                         ifelse(is.na(hold$reported_by), "reported", paste("reported by", hold$reported_by)),
                         ifelse(is.na(hold$reason), "", hold$reason), PROV_FILE,
                         if (length(excluded)) sprintf("%d saved page(s) are present and none qualifies", length(excluded)) else "no page is saved",
                         if (is.na(prev)) "" else paste0(" Last record before the hold: ", prev)))
      finish(3)
    }
  }
  listing_files <- all_files[grepl("^listing", basename(all_files), ignore.case = TRUE)]
  detail_files <- all_files[grepl("^detail_", basename(all_files), ignore.case = TRUE)]
  twice <- basename(detail_files[duplicated(detail_id_of(detail_files))])
  detail_files <- detail_files[!duplicated(detail_id_of(detail_files))]   # detail_5.htm beside detail_5.html
  if (length(all_files) == 0) {
    # never replaces an earlier record (a BLOCKED or HOLD line stays the state)
    set_status(sprintf("NOT RUN %s: no saved page under %s/ (%s). Save the pages listed in %s there (listing pages as listing_*.html, detail pages as detail_<n>.html), list them in %s, and run `Rscript r10_portal_pilot.R`.",
                       format(Sys.Date()), RAW, if (ONLINE) "nothing could be fetched" else "offline",
                       file.path(PORTAL_DIR, "pilot_scope.csv"), PROV_FILE),
               keep_current = TRUE)
    finish(6)
  }
  undated <- basename(all_files[is.na(capture_date(all_files))])

  listing <- do.call(rbind, lapply(listing_files, parse_listing))
  if (is.null(listing)) listing <- empty_df(LISTING_COLS)
  pd <- lapply(detail_files, parse_detail)
  pages <- do.call(rbind, lapply(pd, function(x) x$page))
  if (is.null(pages)) pages <- empty_df(PAGE_COLS)
  deposits <- do.call(rbind, lapply(pd, function(x) x$deposits))
  if (is.null(deposits)) deposits <- empty_df(DEPOSIT_COLS)

  checks <- list()
  add_check <- function(test, instrument_id, member, expected, scraped, result, note)
    checks[[length(checks) + 1]] <<- data.frame(test = test, instrument_id = as.character(instrument_id),
      member = as.character(member), expected = as.character(expected), scraped = as.character(scraped),
      result = result, note = note, stringsAsFactors = FALSE)
  T1 <- "1 backlog (table) reproduced exactly"; T2 <- "2 backlog (notes) compared"
  T3 <- "3 status and EIF date vs HP"; T4 <- "4 eif_clause_text captured"
  TX <- "crosswalk"; TA <- "act type vs Document Type"; TC <- "consent_act vs record type (informational)"
  TJ <- "joint instrument"; TU <- "upload stamp"

  # ---- listing rows -> pilot instruments (this is the crosswalk under test) ----
  # a row is matched on the detail-page id where one is on file, else on the
  # portal number as the page prints it (text, so 20.10 is not 20.1)
  listing <- listing[!duplicated(listing[c("portal_id_page", "detail_id_page")]), , drop = FALSE]
  inst <- scope %>% select(instrument_id, portal_id, detail_id_on_file = portal_detail_id,
                           detail_id_source, short_title)
  ix <- rep(NA_integer_, nrow(inst)); how <- rep(NA_character_, nrow(inst))
  for (i in seq_len(nrow(inst))) {
    by_id <- if (is.na(inst$detail_id_on_file[i])) integer(0) else
      which(listing$detail_id_page %in% inst$detail_id_on_file[i])
    by_num <- if (is.na(inst$portal_id[i])) integer(0) else which(listing$portal_id_page %in% inst$portal_id[i])
    if (length(by_id) >= 1) {
      ix[i] <- by_id[1]; how[i] <- "detail-page id"
      if (length(by_id) > 1)
        add_check(TX, inst$instrument_id[i], NA, "one listing row", sprintf("%d rows link to detail %s", length(by_id), inst$detail_id_on_file[i]),
                  "DIFFERS", "more than one listing row carries this detail-page id; the first is used")
      pg <- listing$portal_id_page[by_id[1]]
      add_check(TX, inst$instrument_id[i], NA, inst$portal_id[i], pg,
                if (is.na(pg)) "not tested" else if (identical(pg, inst$portal_id[i])) "same" else "DIFFERS",
                if (is.na(pg)) "portal number not read on the listing row" else "portal number on file vs the number printed on the row with this detail-page id")
      if (length(setdiff(by_num, by_id)))
        add_check(TX, inst$instrument_id[i], NA, sprintf("detail %s", inst$detail_id_on_file[i]),
                  paste("detail", paste(unique(listing$detail_id_page[setdiff(by_num, by_id)]), collapse = ", ")),
                  "DIFFERS", sprintf("another listing row prints portal number %s but links to a different detail page", inst$portal_id[i]))
    } else if (length(by_num) == 1) {
      ix[i] <- by_num; how[i] <- "portal number"
      if (!is.na(inst$detail_id_on_file[i]))
        add_check(TX, inst$instrument_id[i], NA, inst$detail_id_on_file[i], listing$detail_id_page[by_num],
                  "DIFFERS", "the row printing this portal number links to a detail page other than the one on file; both ids are kept")
    } else if (length(by_num) > 1) {
      add_check(TX, inst$instrument_id[i], NA, "one listing row", sprintf("%d rows print portal number %s", length(by_num), inst$portal_id[i]),
                "not tested", "ambiguous: several listing rows print this portal number and no detail-page id is on file to choose by")
    }
  }
  lst <- listing[ix, , drop = FALSE]; rownames(lst) <- NULL
  inst <- bind_cols(inst, lst) %>%
    mutate(listing_row = !is.na(ix), matched_by = how,
           portal_detail_id = coalesce(detail_id_on_file, detail_id_page),
           status_norm = status_of(status_text),
           title_vs_seed = vapply(seq_len(n()), function(i) if (is.na(title[i])) NA_character_ else
             title_check(short_title[i], title[i], is_afas(instrument_id[i])), character(1)))
  for (i in which(inst$listing_row & inst$title_vs_seed %in% "contradicted"))
    add_check(TX, inst$instrument_id[i], NA, inst$short_title[i], inst$title[i], "DIFFERS",
              "the title on the matched listing row does not look like the seed title")

  # ---- detail pages -> instruments ----
  lk <- bind_rows(
    inst %>% filter(!is.na(detail_id_on_file)) %>%
      transmute(page_detail_id = detail_id_on_file, instrument_id, attributed_by = paste0("id on file (", detail_id_source, ")")),
    inst %>% filter(!is.na(detail_id_page), is.na(detail_id_on_file) | detail_id_page != detail_id_on_file) %>%
      transmute(page_detail_id = detail_id_page, instrument_id,
                attributed_by = as.character(ifelse(is.na(detail_id_on_file), "listing link",
                                                    paste0("listing link (the id on file is ", detail_id_on_file, ")")))))
  amb <- unique(lk$page_detail_id[duplicated(lk$page_detail_id)])
  for (a in amb)
    add_check(TX, paste(lk$instrument_id[lk$page_detail_id == a], collapse = " / "), NA, "one instrument per detail page",
              paste("detail", a), "DIFFERS", "one detail-page id is claimed by more than one pilot instrument; its page is not used")
  lk <- lk[!lk$page_detail_id %in% amb, , drop = FALSE]
  pages <- pages %>% left_join(lk, by = "page_detail_id") %>%
    left_join(inst %>% select(instrument_id, short_title), by = "instrument_id")
  pages$title_on_page <- vapply(seq_len(nrow(pages)), function(i) {
    if (is.na(pages$short_title[i])) return(NA_character_)
    title_check(pages$short_title[i],
                if (is.na(pages$page_titles[i])) character(0) else strsplit(pages$page_titles[i], " | ", fixed = TRUE)[[1]],
                is_afas(pages$instrument_id[i]))
  }, character(1))
  # a page can carry a test only if its deposit table was found under its
  # heading with at least one member row and its title does not contradict
  pages$usable <- pages$table_found_by %in% "heading" & num_id(pages$n_member_rows) >= 1 &
    !pages$title_on_page %in% "contradicted" & !is.na(pages$instrument_id)
  pages$why_not <- case_when(
    is.na(pages$instrument_id) ~ "the page is not linked to a pilot instrument",
    pages$title_on_page %in% "contradicted" ~ "the page's title does not match the instrument",
    pages$table_found_by %in% "heading" & num_id(pages$n_member_rows) < 1 ~ "the deposit table on the page has no member row",
    !pages$table_found_by %in% "heading" ~ paste0("deposit table not read under its heading (", pages$table_found_by, ")"),
    TRUE ~ NA_character_)
  for (i in which(is.na(pages$instrument_id)))
    add_check(TX, NA, NA, "a pilot instrument", pages$source_file[i], "not tested",
              "saved detail page is not linked to any pilot instrument (no id on file and no listing row gives this id)")
  for (i in which(pages$title_on_page %in% "contradicted"))
    add_check(TX, pages$instrument_id[i], NA, pages$short_title[i], pages$page_titles[i], "DIFFERS",
              sprintf("%s: the headings on the page do not look like the instrument's title", pages$source_file[i]))
  dup_pg <- pages$instrument_id[!is.na(pages$instrument_id) & duplicated(pages$instrument_id)]
  dep <- deposits %>%
    left_join(pages %>% select(page_detail_id, instrument_id, attributed_by, usable), by = "page_detail_id") %>%
    left_join(inst %>% select(instrument_id, portal_id), by = "instrument_id") %>%
    mutate(upload_lag_days = suppressWarnings(as.numeric(as.Date(substr(upload_ts, 1, 10)) - as.Date(d_rat))),
           # an upper bound on receipt for files uploaded after 2014 only
           upload_lag_informative = !is.na(upload_ts) & suppressWarnings(as.integer(substr(upload_ts, 1, 4))) > 2014) %>%
    group_by(pdf_url) %>%
    mutate(joint_instrument = as.integer(!is.na(pdf_url) & n_distinct(instrument_id[!is.na(instrument_id)]) >= 2)) %>%
    ungroup() %>%
    select(instrument_id, portal_id, page_detail_id, attributed_by, member, d_rat, dates_in_row,
           document_type, act_type, pdf_url, upload_ts, upload_lag_days, upload_lag_informative,
           joint_instrument, table_found_by, source_file, capture_time)
  for (i in which(!is.na(dep$upload_lag_days) & dep$upload_lag_days < 0))
    add_check(TU, dep$instrument_id[i], dep$member[i], dep$d_rat[i], dep$upload_ts[i], "DIFFERS",
              "the file's upload stamp is earlier than the date on the row")

  inst_out <- inst %>%
    left_join(pages %>% filter(!is.na(instrument_id), !duplicated(instrument_id)) %>%
                transmute(instrument_id, detail_file = source_file, detail_table_found_by = table_found_by,
                          detail_member_rows = n_member_rows, detail_title_check = title_on_page,
                          detail_usable = usable, detail_capture_time = capture_time),
              by = "instrument_id") %>%
    select(instrument_id, portal_id, portal_id_page, portal_detail_id, detail_id_on_file, detail_id_source,
           detail_id_page, listing_row, matched_by, short_title, title, title_vs_seed, text_pdf_url,
           signature_cell, d_signature, eif_clause_text, clause_like, status_text, status_norm, d_eif,
           row_parse, source_file, capture_time, detail_file, detail_table_found_by, detail_member_rows,
           detail_title_check, detail_usable, detail_capture_time)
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
    rows <- dep[dep$instrument_id %in% b$instrument_id & dep$member %in% b$member &
                  dep$page_detail_id %in% pg$page_detail_id[pg$usable], , drop = FALSE]
    if (b$absent %in% "1") {
      if (!nrow(rows)) add_check(tst, b$instrument_id, b$member, exp_, "no record", "same", "the member has no row in the table read under its heading")
      else add_check(tst, b$instrument_id, b$member, exp_, paste(rows$d_rat, collapse = "; "), "DIFFERS", "the portal shows a record where the backlog has none")
      next
    }
    if (!nrow(rows)) { add_check(tst, b$instrument_id, b$member, exp_, "no record", "DIFFERS", "no row for this member in the table"); next }
    if (nrow(rows) > 1)
      add_check(tst, b$instrument_id, b$member, "one row", sprintf("%d rows (%s)", nrow(rows), paste(rows$d_rat, collapse = "; ")),
                "DIFFERS", "more than one portal row for this member")
    hit <- which(rows$d_rat %in% exp_)
    r1 <- rows[if (length(hit)) hit[1] else 1, ]
    if (length(hit)) add_check(tst, b$instrument_id, b$member, exp_, r1$d_rat, "same", "date")
    else add_check(tst, b$instrument_id, b$member, exp_, ifelse(is.na(r1$d_rat), "date not read", r1$d_rat), "DIFFERS",
                   if (is.na(r1$d_rat)) "a row exists for this member but its date could not be read"
                   else if (exp_ %in% strsplit(coalesce(r1$dates_in_row, ""), ";")[[1]]) "date: the expected date is another date on the same row (column choice)"
                   else "date")
    if (!is.na(b$act_type)) {
      if (is.na(r1$act_type)) add_check(tst, b$instrument_id, b$member, b$act_type,
                                        ifelse(is.na(r1$document_type), "not read", paste0("'", r1$document_type, "'")),
                                        "not tested", "document type not read on the row, so the act type could not be compared")
      else add_check(tst, b$instrument_id, b$member, b$act_type, r1$act_type,
                     if (identical(b$act_type, r1$act_type)) "same" else "DIFFERS", "act type (Document Type)")
    }
  }
  # portal rows the backlog does not have (the pasted tables were pasted in full)
  for (id in unique(bk$instrument_id)) {
    pg <- pg_of(id); if (!nrow(pg) || !any(pg$usable)) next
    extra <- dep[dep$instrument_id %in% id & dep$page_detail_id %in% pg$page_detail_id[pg$usable] &
                   !dep$member %in% bk$member[bk$instrument_id == id], , drop = FALSE]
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
      if (!cmp$listing_row[i]) { add_check(T3, id, NA, NA, NA, "not tested", "listing row not available"); next }
      # status, both directions
      if (is.na(cmp$status_norm[i]))
        add_check(T3, id, NA, cmp$hp_status[i], paste0("'", cmp$status_text[i], "'"), "not tested", "status wording on the row not recognised")
      else if (is.na(cmp$hp_status[i]))
        add_check(T3, id, NA, "blank", cmp$status_norm[i], "listed", "status: HP's cell is blank; the portal's value is shown for information")
      else add_check(T3, id, NA, cmp$hp_status[i], cmp$status_norm[i],
                     if (identical(cmp$hp_status[i], cmp$status_norm[i])) "same" else "DIFFERS", "status")
      # EIF date, both directions
      if (!cmp$hp_examined[i])
        add_check(T3, id, NA, "not examined", coalesce(cmp$d_eif[i], "none shown"), "listed", "EIF date: HP has not examined this EIF; the portal's value is shown for information")
      else add_check(T3, id, NA, coalesce(cmp$hp_eif[i], "none"), coalesce(cmp$d_eif[i], "none shown"),
                     if (identical(coalesce(cmp$hp_eif[i], "none"), coalesce(cmp$d_eif[i], "none"))) "same" else "DIFFERS",
                     paste0("EIF date (HP: ", cmp$hp_eif_basis[i], ")"))
    }
    # act types on file from sources other than the backlog (the backlog's own
    # are compared in tests 1 and 2)
    at <- fin %>% filter(!is.na(act_type), !act_type_source %in% "backlog") %>%
      transmute(instrument_id = as.character(instrument_id), member = as.character(member), act_type = as.character(act_type))
    hv <- dep %>% filter(!is.na(act_type), !is.na(instrument_id)) %>% select(instrument_id, member, got = act_type)
    dis <- inner_join(at, hv, by = c("instrument_id", "member"))
    for (i in seq_len(nrow(dis)))
      add_check(TA, dis$instrument_id[i], dis$member[i], dis$act_type[i], dis$got[i],
                if (identical(dis$act_type[i], dis$got[i])) "same" else "DIFFERS", "act type on file (not from the backlog) vs Document Type")
    # addendum 9: consent_act against the scraped record types (informational)
    fam <- function(a) ifelse(a %in% "notification", "notification", "ratification-type")
    for (i in seq_len(nrow(cmp))) {
      ca <- cmp$consent_act[i]; if (is.na(ca) || !ca %in% c("ratification", "notification")) next
      got <- unique(dep$act_type[dep$instrument_id %in% cmp$instrument_id[i] & !is.na(dep$act_type) & !dep$act_type %in% "accession"])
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
    if (!inst_out$listing_row[i]) { add_check(T4, id, NA, "clause text", NA, "not tested", "listing row not available"); next }
    cl <- inst_out$eif_clause_text[i]
    if (is.na(cl) || !nzchar(cl)) add_check(T4, id, NA, "clause text", NA, "DIFFERS", "MISSING: no clause text on the row")
    else if (!inst_out$clause_like[i] %in% "TRUE") add_check(T4, id, NA, "clause text", substr(cl, 1, 80), "DIFFERS", "text captured, but it does not read like an entry-into-force clause")
    else add_check(T4, id, NA, "clause text", sprintf("%d characters", nchar(cl)), "same", "captured")
  }

  # ---- joint instruments on file against shared PDF addresses ----
  if (file.exists(JOINT_PATH)) {
    jn <- read_chr(JOINT_PATH)
    for (i in seq_len(nrow(jn))) {
      ids <- trimws(strsplit(jn$instruments[i], ";")[[1]])
      rr <- dep[dep$instrument_id %in% ids & dep$member %in% jn$member[i], , drop = FALSE]
      if (!all(ids %in% rr$instrument_id)) {
        add_check(TJ, paste(ids, collapse = ";"), jn$member[i], "one PDF under each instrument", NA, "not tested", "not every instrument's page was read"); next
      }
      shared <- any(rr$joint_instrument %in% 1)
      add_check(TJ, paste(ids, collapse = ";"), jn$member[i], "one PDF under each instrument",
                if (shared) "shared PDF address" else "different PDF addresses",
                if (shared) "same" else "DIFFERS", "joint instrument on file (HP's read) vs the PDF addresses on the pages")
    }
  }

  chk <- if (length(checks)) unique(do.call(rbind, checks)) else
    empty_df(c("test", "instrument_id", "member", "expected", "scraped", "result", "note"))
  write.csv(chk, file.path(REVIEW_DIR, "r10_pilot_checks.csv"), row.names = FALSE, na = "")
  write.csv(chk[!chk$result %in% "same", , drop = FALSE], file.path(REVIEW_DIR, "r10_pilot_mismatch.csv"),
            row.names = FALSE, na = "")
  verdict <- function(tst) {
    x <- chk[chk$test == tst & chk$result != "listed", , drop = FALSE]
    if (!nrow(x)) return(sprintf("%s: NOT RUN (no check made)", sub(" .*$", "", tst)))
    nd <- sum(x$result == "DIFFERS"); nn <- sum(x$result == "not tested"); ns <- sum(x$result == "same")
    sprintf("%s: %s (%d agree, %d differ, %d not tested)", sub(" .*$", "", tst),
            if (nd > 0) "FAIL" else if (nn > 0) "INCOMPLETE" else "PASS", ns, nd, nn)
  }
  other <- chk[!chk$test %in% c(T1, T2, T3, T4) & chk$result %in% "DIFFERS", , drop = FALSE]
  set_status(sprintf("RUN %s (%s%s): %d listing page(s) and %d detail page(s) read%s; %d of %d pilot instruments with a listing row, %d with a usable detail page; %d deposit record(s). Test %s. Test %s. Test %s. Test %s. Other differences: %d%s. %sNothing was written into final values or the template.",
                     format(Sys.Date()), if (ONLINE) "online" else "offline, saved pages",
                     if (is.null(hold)) "" else sprintf("; hold in force, only pages captured before %s", as.character(hold$since)),
                     length(listing_files), length(detail_files),
                     if (length(excluded)) sprintf(" (%d more present but not read under the hold)", length(excluded)) else "",
                     sum(inst_out$listing_row), nrow(inst_out),
                     sum(inst_out$detail_usable %in% TRUE), nrow(dep),
                     verdict(T1), verdict(T2), verdict(T3), verdict(T4), nrow(other),
                     if (nrow(other)) paste0(" (", paste(sprintf("%s: %d", names(table(other$test)), as.integer(table(other$test))), collapse = "; "), ")") else "",
                     paste0(if (length(undated)) sprintf("%d page(s) have no capture date on record. ", length(undated)) else "",
                            if (ONLINE && !is.na(net$halt)) sprintf("Requests ended early: %s. ", net$halt) else "",
                            if (length(dup_pg)) sprintf("More than one detail page for: %s. ", paste(unique(dup_pg), collapse = ", ")) else "",
                            if (length(twice)) sprintf("Saved twice, second copy ignored: %s. ", paste(twice, collapse = ", ")) else "")))
  invisible(list(inst = inst_out, dep = dep, checks = chk))
}

if (!SOURCE_ONLY) {
  main()
  quit(save = "no", status = 0)
}
