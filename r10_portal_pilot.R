# =============================================================================
# r10_portal_pilot.R -- R9 addendum 16, Part L: the R10 pilot.
#
# Purpose: test the scraper and the crosswalk on instruments HP has already
# read by hand, before any full scrape. Scope: the AFAS family (portal 20 and
# 20.1-20.27) and the other instruments in the backlog (Appendix B).
#
#   Rscript r10_portal_pilot.R             reachability check first; if the
#                                          site answers, fetch the pilot pages
#                                          politely, then parse and test
#   Rscript r10_portal_pilot.R --offline   never touches the network: parses
#                                          the pages saved under
#                                          data/portal/raw/ (the fallback when
#                                          the site cannot be reached here)
#   Rscript r10_portal_pilot.R --scope     only (re)write data/portal/pilot_scope.csv
#
# Conduct (addendum 16L): robots.txt is honoured; at most one request every
# two seconds; raw HTML is cached under data/portal/raw/ with its fetch time;
# a cached page is never fetched twice. If the site cannot be reached the
# script stops, says so, and does NOT try another route.
#
# Nothing here is written into final values or into the template. Outputs:
#   data/portal/pilot_scope.csv          which pages the pilot needs
#   data/portal/pilot_instruments.csv    one row per pilot instrument (listing)
#   data/portal/pilot_deposits.csv       one row per deposit (detail pages)
#   output/review/r10_pilot_mismatch.csv acceptance tests 1-4 + act types
#   output/review/r10_pilot_status.txt   one line: what happened
#
# STATUS OF THE PARSER: written from the addendum's description of the pages
# (a listing row carries the portal number, the title linked to the text PDF
# under /media/download/<YYYYMMDDhhmmss>.pdf, place and date of signature, the
# entry-into-force clause, the status linked to /agreement/detail/<n>.html and
# the EIF date; a detail page carries the "Instruments of Ratification"
# table: member, date, document type linked to the instrument PDF). It has
# not yet met a real page. Expect to adjust the row heuristics on first
# contact; the acceptance tests are what say whether it reads correctly.
# =============================================================================

suppressMessages({
  library(dplyr)
  library(xml2)
  library(rvest)
})
if (!isTRUE(l10n_info()[["UTF-8"]]))
  invisible(suppressWarnings(try(Sys.setlocale("LC_CTYPE", "C.UTF-8"), silent = TRUE)))

args <- commandArgs(trailingOnly = TRUE)
OFFLINE <- "--offline" %in% args
SCOPE_ONLY <- "--scope" %in% args
BASE <- "https://agreement.asean.org"
HOST <- "agreement.asean.org"
RAW <- "data/portal/raw"
UA <- "asean-ratification-research-pilot/0.1 (academic research; max one request per 2 s)"
MIN_GAP <- 2          # seconds between requests
MAX_REQUESTS <- 80    # hard cap for one pilot run
dir.create(RAW, showWarnings = FALSE, recursive = TRUE)
dir.create("output/review", showWarnings = FALSE, recursive = TRUE)
STATUS_FILE <- "output/review/r10_pilot_status.txt"
say_status <- function(...) {
  msg <- paste0(...)
  writeLines(msg, STATUS_FILE)
  cat(msg, "\n")
}
num_id <- function(x) suppressWarnings(as.numeric(x))

# --- scope ---------------------------------------------------------------------
xw <- read.csv("data/crosswalk/portal_crosswalk.csv", colClasses = "character",
               na.strings = "", stringsAsFactors = FALSE)
bk <- read.csv("data/hp_inputs/dyad_backlog.csv", colClasses = "character",
               na.strings = "", stringsAsFactors = FALSE)
afas <- xw$instrument_id[floor(num_id(xw$instrument_id)) == 61]
scope <- xw %>%
  filter(instrument_id %in% union(afas, bk$instrument_id)) %>%
  transmute(instrument_id, portal_id, portal_detail_id, short_title,
            in_dyad_file, in_backlog = instrument_id %in% bk$instrument_id,
            detail_url = ifelse(is.na(portal_detail_id), NA_character_,
                                sprintf("%s/agreement/detail/%s.html", BASE, portal_detail_id)),
            save_as = ifelse(is.na(portal_detail_id), "detail_<n>.html (n = the number in the status link)",
                             sprintf("detail_%s.html", portal_detail_id))) %>%
  arrange(num_id(instrument_id))
dir.create("data/portal", showWarnings = FALSE)
write.csv(scope, "data/portal/pilot_scope.csv", row.names = FALSE, na = "")
cat(sprintf("Pilot scope: %d instrument(s) (%d AFAS family, %d in the backlog); %d with a known detail-page id, %d without a portal number on file.\n",
            nrow(scope), sum(scope$instrument_id %in% afas), sum(scope$in_backlog),
            sum(!is.na(scope$portal_detail_id)), sum(is.na(scope$portal_id))))
if (SCOPE_ONLY) quit(save = "no", status = 0)

# --- polite fetching -------------------------------------------------------------
fetch_log_path <- file.path(RAW, "_fetch_log.csv")
fetch_log <- if (file.exists(fetch_log_path))
  read.csv(fetch_log_path, colClasses = "character", stringsAsFactors = FALSE) else
  data.frame(url = character(0), file = character(0), fetch_time_utc = character(0),
             http_status = character(0), stringsAsFactors = FALSE)
last_request <- Sys.time() - MIN_GAP
n_requests <- 0L
robots_disallow <- character(0)
raw_get <- function(url) {
  # one request, never faster than one every MIN_GAP seconds
  wait <- MIN_GAP - as.numeric(difftime(Sys.time(), last_request, units = "secs"))
  if (wait > 0) Sys.sleep(wait)
  last_request <<- Sys.time(); n_requests <<- n_requests + 1L
  if (n_requests > MAX_REQUESTS) stop("request cap reached for this run")
  tryCatch(httr::GET(url, httr::user_agent(UA), httr::timeout(40)),
           error = function(e) e)
}
allowed <- function(url) {
  path <- sub("^https?://[^/]+", "", url)
  !any(vapply(robots_disallow, function(d) nzchar(d) && startsWith(path, d), logical(1)))
}
fetch_cached <- function(url, file) {
  # a cached page is never fetched twice
  dest <- file.path(RAW, file)
  if (file.exists(dest)) return(dest)
  if (OFFLINE) return(NA_character_)
  if (!allowed(url)) { cat("  robots.txt disallows", url, "-- skipped\n"); return(NA_character_) }
  r <- raw_get(url)
  if (inherits(r, "error")) { cat("  request failed:", conditionMessage(r), "\n"); return(NA_character_) }
  st <- httr::status_code(r)
  now <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  if (st == 200) writeBin(httr::content(r, "raw"), dest)
  fetch_log <<- rbind(fetch_log, data.frame(url = url, file = if (st == 200) file else "",
                                            fetch_time_utc = now, http_status = as.character(st),
                                            stringsAsFactors = FALSE))
  write.csv(fetch_log, fetch_log_path, row.names = FALSE)
  if (st == 200) dest else NA_character_
}

if (!OFFLINE) {
  if (!requireNamespace("httr", quietly = TRUE)) stop("httr is needed for the online mode")
  # reachability: one request for robots.txt, which the run needs anyway
  r <- raw_get(paste0(BASE, "/robots.txt"))
  reach_fail <- if (inherits(r, "error")) conditionMessage(r) else
    if (httr::status_code(r) >= 500 || httr::status_code(r) %in% c(403, 407)) paste("HTTP", httr::status_code(r)) else NA
  if (!is.na(reach_fail)) {
    say_status(sprintf("BLOCKED %s: %s cannot be reached from this environment (%s). Pilot not run; no other route tried. Fallback: save the pages listed in data/portal/pilot_scope.csv under %s/ and run `Rscript r10_portal_pilot.R --offline`.",
                       format(Sys.Date()), HOST, gsub("\\s+", " ", reach_fail), RAW))
    quit(save = "no", status = 0)
  }
  if (httr::status_code(r) == 200) {
    rb <- strsplit(httr::content(r, "text", encoding = "UTF-8"), "\r?\n")[[1]]
    writeLines(rb, file.path(RAW, "robots.txt"))
    # rules for "*" (and for this agent, if named)
    grp <- cumsum(grepl("^\\s*user-agent\\s*:", rb, ignore.case = TRUE) &
                    !c(FALSE, grepl("^\\s*user-agent\\s*:", head(rb, -1), ignore.case = TRUE)))
    for (g in unique(grp[grp > 0])) {
      blk <- rb[grp == g]
      uas <- tolower(trimws(sub("^[^:]*:", "", grep("^\\s*user-agent\\s*:", blk, ignore.case = TRUE, value = TRUE))))
      if (any(uas == "*") || any(nzchar(uas) & startsWith(tolower(UA), uas)))
        robots_disallow <- c(robots_disallow,
                             trimws(sub("^[^:]*:", "", grep("^\\s*disallow\\s*:", blk, ignore.case = TRUE, value = TRUE))))
    }
    robots_disallow <- sub("\\s*#.*$", "", robots_disallow)
    cat(sprintf("robots.txt read: %d disallow rule(s) apply.\n", sum(nzchar(robots_disallow))))
    if (any(robots_disallow == "/")) {
      say_status(sprintf("STOPPED %s: robots.txt on %s disallows everything for this agent. Pilot not run.",
                         format(Sys.Date()), HOST))
      quit(save = "no", status = 0)
    }
  }
  # detail pages whose id is known; the listing is read from the home page
  # (the listing URL pattern is confirmed on first contact, then added here)
  fetch_cached(paste0(BASE, "/"), "listing_home.html")
  for (i in which(!is.na(scope$portal_detail_id)))
    fetch_cached(scope$detail_url[i], sprintf("detail_%s.html", scope$portal_detail_id[i]))
}

# --- parsing -----------------------------------------------------------------------
MEMBERS <- c("brunei" = "BRN", "cambodia" = "KHM", "indonesia" = "IDN", "lao" = "LAO",
             "malaysia" = "MYS", "myanmar" = "MMR", "philippines" = "PHL",
             "singapore" = "SGP", "thailand" = "THA", "viet" = "VNM", "timor" = "TLS")
iso3 <- function(x) {
  lx <- tolower(x)
  out <- rep(NA_character_, length(x))
  for (k in names(MEMBERS)) out[is.na(out) & grepl(k, lx, fixed = TRUE)] <- MEMBERS[[k]]
  out
}
parse_date_any <- function(x) {
  x <- trimws(gsub("\\s+", " ", x))
  out <- rep(as.Date(NA), length(x))
  for (f in c("%d %B %Y", "%d %b %Y", "%Y-%m-%d", "%d/%m/%Y", "%B %d, %Y", "%d-%m-%Y", "%d.%m.%Y")) {
    try_ <- suppressWarnings(as.Date(x, format = f))
    out[is.na(out)] <- try_[is.na(out)]
  }
  # a date embedded in longer text ("Bangkok, Thailand, 15 December 1995")
  emb <- regmatches(x, regexpr("[0-9]{1,2} [A-Z][a-z]+ [0-9]{4}", x))
  has <- grepl("[0-9]{1,2} [A-Z][a-z]+ [0-9]{4}", x)
  if (any(has & is.na(out)))
    out[has & is.na(out)] <- suppressWarnings(as.Date(
      regmatches(x[has & is.na(out)], regexpr("[0-9]{1,2} [A-Z][a-z]+ [0-9]{4}", x[has & is.na(out)])),
      format = "%d %B %Y"))
  out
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
  lx <- tolower(gsub("\\s+", " ", x))
  ifelse(grepl("not (yet )?in force|not yet", lx), "not_yet_in_force",
  ifelse(grepl("terminat|supersed", lx), "terminated",
  ifelse(grepl("expire", lx), "expired",
  ifelse(grepl("in force", lx), "in_force", NA_character_))))
}
abs_url <- function(h) ifelse(is.na(h) | grepl("^https?://", h), h, paste0(BASE, ifelse(startsWith(h, "/"), "", "/"), h))
txt <- function(node) trimws(gsub("\\s+", " ", html_text(node)))
mtime_utc <- function(f) {
  lg <- fetch_log$fetch_time_utc[match(basename(f), fetch_log$file)]
  ifelse(is.na(lg), format(file.mtime(f), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"), lg)
}

parse_listing <- function(file) {
  doc <- tryCatch(read_html(file), error = function(e) NULL)
  if (is.null(doc)) return(NULL)
  links <- html_elements(doc, xpath = "//a[contains(@href, '/agreement/detail/')]")
  if (length(links) == 0) return(NULL)
  rows <- lapply(links, function(a) {
    row <- xml_find_first(a, "ancestor::tr[1]")
    if (inherits(row, "xml_missing"))
      row <- xml_find_first(a, "ancestor::*[.//a[contains(@href, '/media/download/')]][1]")
    if (inherits(row, "xml_missing")) return(NULL)
    cells <- html_elements(row, xpath = "./td|./th")
    ct <- if (length(cells)) txt(cells) else txt(html_elements(row, xpath = "./*"))
    pdf <- html_element(row, xpath = ".//a[contains(@href, '/media/download/')]")
    num <- ct[grepl("^[0-9]{1,3}(\\.[0-9]{1,2})?\\.?$", ct)]
    dts <- parse_date_any(ct)
    title <- if (inherits(pdf, "xml_missing")) NA_character_ else txt(pdf)
    status_txt <- txt(a)
    other <- ct[!is.na(ct) & nzchar(ct) & !(ct %in% c(num, title, status_txt))]
    sig_cell <- other[!is.na(parse_date_any(other)) & grepl("[A-Za-z]{3,}.*,", other)]
    clause <- other[is.na(parse_date_any(other)) | nchar(other) > 60]
    clause <- clause[which.max(nchar(clause))]
    data.frame(
      portal_id = if (length(num)) sub("\\.$", "", num[1]) else NA_character_,
      portal_detail_id = sub("^.*/agreement/detail/([0-9]+)\\.html.*$", "\\1", html_attr(a, "href")),
      title = title,
      text_pdf_url = if (inherits(pdf, "xml_missing")) NA_character_ else abs_url(html_attr(pdf, "href")),
      signature_cell = if (length(sig_cell)) sig_cell[1] else NA_character_,
      d_signature = as.character(if (length(sig_cell)) parse_date_any(sig_cell[1]) else {
        d <- dts[!is.na(dts)]; if (length(d)) min(d) else as.Date(NA) }),
      eif_clause_text = if (length(clause)) clause else NA_character_,
      status_text = status_txt,
      d_eif = as.character({ d <- dts[!is.na(dts)]; if (length(d) >= 2) max(d) else as.Date(NA) }),
      n_cells = length(ct),
      source_file = basename(file), fetch_time_utc = mtime_utc(file),
      stringsAsFactors = FALSE)
  })
  do.call(rbind, rows[!vapply(rows, is.null, logical(1))])
}
parse_detail <- function(file) {
  doc <- tryCatch(read_html(file), error = function(e) NULL)
  if (is.null(doc)) return(NULL)
  did <- sub("^detail_([0-9]+)\\.html$", "\\1", basename(file))
  tabs <- html_elements(doc, "table")
  if (length(tabs) == 0) return(NULL)
  # the table under the "Instruments of Ratification" heading; failing that,
  # the first table whose rows name member states
  pick <- NULL
  for (tb in tabs) {
    before <- txt(xml_find_all(tb, "preceding::*[self::h1 or self::h2 or self::h3 or self::h4 or self::h5 or self::strong or self::b or self::caption][1]"))
    if (length(before) && grepl("Instruments? of Ratification", before, ignore.case = TRUE)) { pick <- tb; break }
  }
  if (is.null(pick))
    for (tb in tabs) if (sum(!is.na(iso3(txt(html_elements(tb, "tr"))))) >= 1) { pick <- tb; break }
  if (is.null(pick)) return(NULL)
  out <- lapply(html_elements(pick, "tr"), function(tr) {
    cells <- html_elements(tr, xpath = "./td")
    if (length(cells) < 2) return(NULL)
    ct <- txt(cells)
    mem <- iso3(ct); mem <- mem[!is.na(mem)]
    if (!length(mem)) return(NULL)
    dts <- parse_date_any(ct); d <- dts[!is.na(dts)]
    a <- html_element(tr, xpath = ".//a[contains(@href, '.pdf') or contains(@href, '/media/download/')]")
    href <- if (inherits(a, "xml_missing")) NA_character_ else abs_url(html_attr(a, "href"))
    doc_type <- if (inherits(a, "xml_missing")) {
      o <- ct[is.na(iso3(ct)) & is.na(dts) & nzchar(ct)]; if (length(o)) o[1] else NA_character_
    } else txt(a)
    ts <- if (!is.na(href) && grepl("/([0-9]{14})\\.pdf", href))
      sub("^.*/([0-9]{14})\\.pdf.*$", "\\1", href) else NA_character_
    data.frame(portal_detail_id = did, member = mem[1],
               d_rat = as.character(if (length(d)) d[1] else as.Date(NA)),
               document_type = doc_type, act_type = act_of(doc_type), pdf_url = href,
               upload_ts = if (is.na(ts)) NA_character_ else
                 format(as.POSIXct(ts, format = "%Y%m%d%H%M%S", tz = "UTC"), "%Y-%m-%dT%H:%M:%SZ"),
               source_file = basename(file), fetch_time_utc = mtime_utc(file),
               stringsAsFactors = FALSE)
  })
  out <- do.call(rbind, out[!vapply(out, is.null, logical(1))])
  if (is.null(out)) data.frame(portal_detail_id = did, member = NA_character_, d_rat = NA_character_,
                               document_type = NA_character_, act_type = NA_character_, pdf_url = NA_character_,
                               upload_ts = NA_character_, source_file = basename(file),
                               fetch_time_utc = mtime_utc(file), stringsAsFactors = FALSE) else out
}

listing_files <- list.files(RAW, pattern = "^listing.*\\.html?$", full.names = TRUE)
detail_files <- list.files(RAW, pattern = "^detail_[0-9]+\\.html?$", full.names = TRUE)
if (length(listing_files) + length(detail_files) == 0) {
  say_status(sprintf("NOT RUN %s: no saved pages under %s/ (%s). Save the pages listed in data/portal/pilot_scope.csv there (listing pages as listing_*.html, detail pages as detail_<n>.html) and run `Rscript r10_portal_pilot.R --offline`.",
                     format(Sys.Date()), RAW, if (OFFLINE) "offline mode" else "nothing could be fetched"))
  quit(save = "no", status = 0)
}
listing <- do.call(rbind, lapply(listing_files, parse_listing))
deposits <- do.call(rbind, lapply(detail_files, parse_detail))
if (is.null(listing)) listing <- data.frame(portal_id = character(0), portal_detail_id = character(0), stringsAsFactors = FALSE)
if (is.null(deposits)) deposits <- data.frame(portal_detail_id = character(0), member = character(0), stringsAsFactors = FALSE)
listing <- listing[!duplicated(listing$portal_detail_id), , drop = FALSE]

# crosswalk: portal number -> corpus ID; detail id from the seed or the listing
key <- scope %>% select(instrument_id, portal_id_seed = portal_id, detail_seed = portal_detail_id)
inst <- key %>%
  left_join(listing, by = c("portal_id_seed" = "portal_id")) %>%
  mutate(portal_detail_id = coalesce(detail_seed, portal_detail_id),
         detail_id_agrees = is.na(detail_seed) | is.na(listing$portal_detail_id[match(portal_id_seed, listing$portal_id)]) |
           detail_seed == listing$portal_detail_id[match(portal_id_seed, listing$portal_id)],
         status_norm = if ("status_text" %in% names(.)) status_of(status_text) else NA_character_) %>%
  rename(portal_id = portal_id_seed) %>% select(-detail_seed)
dep <- deposits %>%
  filter(!is.na(member)) %>%
  left_join(inst %>% select(instrument_id, portal_id, portal_detail_id), by = "portal_detail_id") %>%
  mutate(upload_lag_days = as.numeric(as.Date(substr(upload_ts, 1, 10)) - as.Date(d_rat)),
         # an upper bound on receipt for files uploaded after 2014 only
         upload_lag_informative = !is.na(upload_ts) & as.integer(substr(upload_ts, 1, 4)) > 2014) %>%
  group_by(pdf_url) %>%
  mutate(joint_instrument = as.integer(!is.na(pdf_url) & n_distinct(instrument_id) >= 2)) %>%
  ungroup() %>%
  select(instrument_id, portal_id, portal_detail_id, member, d_rat, document_type, act_type,
         pdf_url, upload_ts, upload_lag_days, upload_lag_informative, joint_instrument,
         source_file, fetch_time_utc)
write.csv(inst, "data/portal/pilot_instruments.csv", row.names = FALSE, na = "")
write.csv(dep, "data/portal/pilot_deposits.csv", row.names = FALSE, na = "")

# --- acceptance tests ------------------------------------------------------------------
mm <- list()
add_mm <- function(test, instrument_id, member, expected, scraped, note)
  mm[[length(mm) + 1]] <<- data.frame(test = test, instrument_id = instrument_id, member = member,
                                      expected = expected, scraped = scraped, note = note,
                                      stringsAsFactors = FALSE)
have_detail <- unique(dep$instrument_id[!is.na(dep$instrument_id)])
parsed_detail <- inst$instrument_id[inst$portal_detail_id %in% sub("^detail_([0-9]+)\\.html?$", "\\1", basename(detail_files))]
bk2 <- bk %>% mutate(got = dep$d_rat[match(paste(instrument_id, member), paste(dep$instrument_id, dep$member))],
                     got_act = dep$act_type[match(paste(instrument_id, member), paste(dep$instrument_id, dep$member))])
for (i in seq_len(nrow(bk2))) {
  b <- bk2[i, ]
  tst <- if (b$basis %in% "table") "1 backlog (table) reproduced exactly" else "2 backlog (notes) compared"
  if (!b$instrument_id %in% parsed_detail) {
    add_mm(tst, b$instrument_id, b$member, coalesce(b$d_rat, "no record"), NA, "detail page not available: not tested")
    next
  }
  exp_ <- if (b$absent %in% "1") "no record" else b$d_rat
  got_ <- if (is.na(b$got)) "no record" else b$got
  if (!identical(exp_, got_)) add_mm(tst, b$instrument_id, b$member, exp_, got_, "DIFFERS")
  if (!is.na(b$act_type) && !is.na(b$got_act) && b$act_type != b$got_act)
    add_mm("act type vs Document Type", b$instrument_id, b$member, b$act_type, b$got_act, "DIFFERS")
}
fin <- if (file.exists("data/ratification_final.rds")) readRDS("data/ratification_final.rds") else NULL
if (!is.null(fin)) {
  fi <- fin %>% distinct(instrument_id, .keep_all = TRUE) %>%
    transmute(instrument_id, hp_status = inst_status,
              hp_eif = as.character(if_else(eif_verify_flag %in% 1, d_eif, as.Date(NA))))
  cmp <- inst %>% left_join(fi, by = "instrument_id")
  for (i in seq_len(nrow(cmp))) {
    if (is.na(cmp$status_text[i])) {
      add_mm("3 status and EIF date vs HP", cmp$instrument_id[i], NA, NA, NA, "listing row not available: not tested"); next
    }
    if (!is.na(cmp$hp_status[i]) && !identical(cmp$hp_status[i], cmp$status_norm[i]))
      add_mm("3 status and EIF date vs HP", cmp$instrument_id[i], NA, cmp$hp_status[i],
             paste0(cmp$status_norm[i], " ('", cmp$status_text[i], "')"), "status DIFFERS")
    if (!is.na(cmp$hp_eif[i]) && !identical(cmp$hp_eif[i], cmp$d_eif[i]))
      add_mm("3 status and EIF date vs HP", cmp$instrument_id[i], NA, cmp$hp_eif[i], cmp$d_eif[i], "EIF date DIFFERS")
  }
  # act types on file (template notes) against the harvested Document Type
  at <- fin %>% filter(!is.na(act_type)) %>% select(instrument_id, member, act_type)
  hv <- dep %>% filter(!is.na(act_type)) %>% select(instrument_id, member, got = act_type)
  dis <- inner_join(at, hv, by = c("instrument_id", "member")) %>% filter(act_type != got)
  for (i in seq_len(nrow(dis)))
    add_mm("act type vs Document Type", dis$instrument_id[i], dis$member[i], dis$act_type[i], dis$got[i], "DIFFERS (merged data)")
}
for (i in which(is.na(inst$eif_clause_text) | !nzchar(coalesce(inst$eif_clause_text, ""))))
  add_mm("4 eif_clause_text captured", inst$instrument_id[i], NA, "clause text", NA,
         if (is.na(inst$status_text[i])) "listing row not available: not tested" else "MISSING")
if (any(!inst$detail_id_agrees))
  for (i in which(!inst$detail_id_agrees))
    add_mm("crosswalk: detail id", inst$instrument_id[i], NA, NA, inst$portal_detail_id[i], "seed and listing disagree on the detail id")
mism <- if (length(mm)) unique(do.call(rbind, mm)) else
  data.frame(test = character(0), instrument_id = character(0), member = character(0),
             expected = character(0), scraped = character(0), note = character(0))
write.csv(mism, "output/review/r10_pilot_mismatch.csv", row.names = FALSE, na = "")
real <- mism[!grepl("not tested", mism$note), , drop = FALSE]
say_status(sprintf("RUN %s (%s): %d listing page(s), %d detail page(s) parsed; %d of %d pilot instruments with a listing row, %d with a detail page; %d deposit record(s). Acceptance: %d difference(s) (%s); %d check(s) not tested for want of a page. Nothing was written into final values or the template.",
                   format(Sys.Date()), if (OFFLINE) "offline, saved pages" else "online",
                   length(listing_files), length(detail_files),
                   sum(!is.na(inst$status_text)), nrow(inst), length(parsed_detail), nrow(dep),
                   nrow(real),
                   if (nrow(real)) paste(sprintf("%s: %d", names(table(real$test)), as.integer(table(real$test))), collapse = "; ") else "none",
                   sum(grepl("not tested", mism$note))))
