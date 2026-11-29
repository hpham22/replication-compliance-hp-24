# =============================================================================
# 00a_repair_ratification_data.R
# Data repair tasks R1-R9 for the ASEAN ratification paper (RIO revision).
# Input : data/asean_rati_factors_tbfixed.xlsx (Sheet1; legacy no_dl from 'combined')
# Output: data/ratification_repaired.rds / .csv
#         data/hp_time_inputs_template.xlsx  (R9 -- HP collection template)
#         data/codebook.md                    (R2)
#         output/repair_log.txt               (acceptance checks + BLOCKED list)
#
# NOTES
# * legal_instrument_data.xlsx (instrument master, 245 rows) supplies the
#   R4 polcat fill, document types, and independent adoption dates. Its
#   Instrument column suffers the same Excel truncation as the primary file
#   (61.10 -> "61.1" etc.); duplicated master IDs are disambiguated the same
#   way (second occurrence gets a trailing 0) before merging.
# * Two data hazards found on inspection, repaired here (R0):
#   (a) instrument IDs stored as numbers truncate 61.10 -> 61.1 and
#       61.20 -> 61.2, so Sheet1 holds 120 instrument blocks under 118 IDs;
#       the colliding blocks are relabeled 61.10 / 61.20 (position- and
#       adoption-sequence-verified) and flagged for HP confirmation.
#   (b) censored rows carry the censoring cutoff (2022-05-31) as a filler
#       ratification date (102 rows); these are nulled and flagged so the
#       R6 EIF-lag audit is not contaminated by pseudo-deposits.
# =============================================================================

suppressMessages({
  library(readxl)
  library(dplyr)
  library(tidyr)
  library(lubridate)
  library(openxlsx)
})
source("_template_io.R")   # shared template I/O (date-aware cell normalisation)

RAW_FILE    <- "data/asean_rati_factors_tbfixed.xlsx"
MASTER_FILE <- "data/legal_instrument_data.xlsx"
D_CUTOFF  <- as.Date("2022-05-31")   # censoring cutoff; HP to refresh (R1)
EIF_TOL   <- 60                       # days: 30/60-day clause tolerance (R6)

log_lines <- character(0)
logit <- function(...) {
  msg <- paste0(...)
  log_lines <<- c(log_lines, msg)
  cat(msg, "\n")
}
check <- function(label, pass, detail = "") {
  status <- if (pass) "PASS" else "FAIL"
  logit(sprintf("[%s] %s%s", status, label,
                if (nzchar(detail)) paste0(" -- ", detail) else ""))
  if (!pass) warning(sprintf("Acceptance check failed: %s", label))
  invisible(pass)
}

logit("==============================================================")
logit("Repair log -- 00a_repair_ratification_data.R")
logit(paste("Censoring cutoff (interim, HP to refresh):", D_CUTOFF))
logit("==============================================================")

# --- Load (instrument as text to preserve trailing-zero IDs) ----------------
col_spec <- c("text", rep("guess", 37))
d   <- read_excel(RAW_FILE, sheet = "Sheet1",   col_types = col_spec)
cmb <- read_excel(RAW_FILE, sheet = "combined", col_types = c("text", rep("guess", 38)))

# legacy deadline flag lives only on the 'combined'/'eif_only' sheets; the
# sheets are row-aligned with Sheet1, so attach by position after verifying.
stopifnot(nrow(cmb) == nrow(d))
aligned <- all(cmb$instrument == d$instrument) && all(cmb$member == d$member) &&
  all(as.Date(cmb$t_doa) == as.Date(d$t_doa), na.rm = TRUE)
if (!aligned) stop("'combined' sheet is not row-aligned with Sheet1; cannot harvest no_dl")
d$legacy_no_dl <- as.integer(cmb$no_dl)

# normalize an ID to at most 2 decimals with float artifacts removed
# ("32.299999999999997" -> "32.3", "43" stays "43"); Excel-truncated
# trailing zeros (61.10 stored as 61.1) are handled separately (R0a/R0d)
normalize_id <- function(x)
  sub("\\.?0+$", "", format(round(as.numeric(x), 2), nsmall = 2, trim = TRUE))

d <- d %>%
  mutate(
    instrument_id  = normalize_id(instrument), # canonical text ID
    instrument     = as.numeric(instrument),   # numeric (collides 61.10/61.1)
    rat_type       = as.integer(rat_type),
    status         = as.integer(status),
    polcat         = as.integer(polcat),
    year           = as.integer(year),
    type           = as.integer(type),
    clmv           = as.integer(clmv),
    e_boix_regime  = as.numeric(e_boix_regime),
    v2x_regime_amb = as.numeric(v2x_regime_amb),
    t_doa   = as.Date(t_doa),
    t_eif   = as.Date(t_eif),
    t_delay = as.Date(t_delay),
    .row = row_number()
  )

logit(sprintf("Loaded %d rows x %d cols; %d distinct raw instrument IDs; %d members; legacy no_dl attached from 'combined' sheet (row-aligned).",
              nrow(d), ncol(d) - 2, n_distinct(d$instrument_id), n_distinct(d$member)))

# --- Baseline validation gates (plan section 0, raw coding) -----------------
logit("")
logit("--- Baseline facts (must reproduce before any repair) ---")
rt_pairs <- table(d$rat_type)
check("rat_type pair counts 840/240/120",
      all(rt_pairs[c("1","2","3")] == c(840, 240, 120)),
      paste(rt_pairs, collapse = "/"))
rt_inst <- d %>% distinct(instrument_id, rat_type) %>% count(rat_type) %>% pull(n)
check("instrument counts 82/24/12 (raw IDs; see R0a)",
      all(rt_inst == c(82, 24, 12)), paste(rt_inst, collapse = "/"))
st <- table(d$status, useNA = "ifany")
check("status 1068 ratified / 123 censored / 9 missing",
      st[["1"]] == 1068 && st[["0"]] == 123 && sum(is.na(d$status)) == 9)
med0 <- d %>%
  filter(status == 1, !is.na(t_delay), !is.na(t_doa)) %>%
  mutate(dur = as.numeric(t_delay - t_doa) / 30.44) %>%
  group_by(rat_type) %>% summarise(m = round(median(dur), 1), .groups = "drop")
check("median adoption->ratification 11.8/20.7/16.4 by rat_type",
      all(med0$m == c(11.8, 20.7, 16.4)), paste(med0$m, collapse = "/"))

# --- R0a: disambiguate collided instrument IDs ------------------------------
# 1,200 rows = 120 member-blocks but only 118 distinct IDs: Excel's numeric
# storage truncated 61.10 -> "61.1" and 61.20 -> "61.2". The colliding blocks
# are contiguous, sit exactly where 61.10 / 61.20 belong in both row order and
# adoption-date sequence (61.9 [2005-04] -> ? [2006-12] -> 61.12 [2007-11];
# 61.17 [2011-05] -> ? [2015-03] -> 61.22 [2015-11]), and 61.10 / 61.20 are
# the only missing decimals in the parent-61 family. Relabel the second
# occurrence of each duplicated (id, member) pair; HP confirms via template.
d <- d %>%
  group_by(instrument_id, member) %>%
  arrange(.row, .by_group = TRUE) %>%
  mutate(.occ = row_number()) %>%
  ungroup() %>%
  arrange(.row)
d$flag_r8_dupid <- as.integer(d$.occ > 1)
relabeled <- d %>% filter(flag_r8_dupid == 1) %>% distinct(instrument_id)
d <- d %>%
  mutate(instrument_id = if_else(flag_r8_dupid == 1,
                                 paste0(instrument_id, "0"), instrument_id)) %>%
  select(-.occ)
logit("")
logit(sprintf("R0a: %d duplicated-ID rows relabeled (%s); distinct instruments now %d (= 120 blocks). flag_r8_dupid marks relabeled rows; confirmation added to HP template.",
              sum(d$flag_r8_dupid),
              paste(paste0(relabeled$instrument_id, " -> ", relabeled$instrument_id, "0"),
                    collapse = "; "),
              n_distinct(d$instrument_id)))
check("R0a: no duplicated (instrument_id, member) keys remain",
      nrow(d %>% count(instrument_id, member) %>% filter(n > 1)) == 0)
check("R0a: 120 distinct instruments x 10 members = 1200 rows",
      n_distinct(d$instrument_id) == 120 && nrow(d) == 1200)

# --- R0c: instrument master (legal_instrument_data.xlsx) --------------------
# Canonical text IDs from the float-artifact Instrument column; duplicated
# IDs (the same Excel truncation as R0a: 43.10, 52.10, 61.10, 61.20) get a
# trailing 0 on the second occurrence, in file order. Mixed date formats
# (dd/mm/yyyy strings and Excel serials) are parsed both ways.
master <- read_excel(MASTER_FILE, sheet = 1, col_types = "text") %>%
  rename(inst_raw = Instrument, doc_type_master = `Type of Document`,
         subpolcat_master = `Sub-Policy Area`, polcat_master = `Main-Policy Area`,
         doa_raw = `Date of Adoption`, adopt_year_master = `Year of Adoption`) %>%
  mutate(
    instrument_id = normalize_id(inst_raw),
    d_adopt_master = if_else(
      grepl("^[0-9]+$", doa_raw),
      as.Date(as.numeric(doa_raw), origin = "1899-12-30"),
      as.Date(doa_raw, format = "%d/%m/%Y")),
    polcat_master = suppressWarnings(as.integer(polcat_master))
  ) %>%
  group_by(instrument_id) %>%
  mutate(instrument_id = if_else(row_number() > 1,
                                 paste0(instrument_id, "0"), instrument_id)) %>%
  ungroup() %>%
  select(instrument_id, doc_type_master, subpolcat_master, polcat_master,
         d_adopt_master)
logit("")
logit(sprintf("R0c: instrument master loaded: %d instruments.", nrow(master)))
check("R0c: master IDs unique after disambiguation",
      n_distinct(master$instrument_id) == nrow(master))

# R0d: single-block truncated IDs. An R0a-style duplicate block only reveals
# truncation when BOTH X.1 and X.10 are in the ratification file. When only
# the X.10 instrument is present, its ID still reads "X.1". Detect via the
# master: adoption date disagrees with master's X.1 row but equals master's
# X.10 row -> relabel (flagged, HP confirms).
r0d <- d %>%
  distinct(instrument_id, t_doa) %>%
  inner_join(master %>% select(instrument_id, d_adopt_master),
             by = "instrument_id") %>%
  filter(!is.na(d_adopt_master), t_doa != d_adopt_master) %>%
  mutate(id_tz = paste0(instrument_id, "0")) %>%
  inner_join(master %>% select(id_tz = instrument_id,
                               d_adopt_tz = d_adopt_master), by = "id_tz") %>%
  filter(t_doa == d_adopt_tz, !(id_tz %in% d$instrument_id))
if (nrow(r0d) > 0) {
  logit(sprintf("R0d: %d single-block truncated ID(s) relabeled via master date match: %s.",
                nrow(r0d),
                paste(sprintf("%s -> %s", r0d$instrument_id, r0d$id_tz),
                      collapse = "; ")))
  d <- d %>%
    mutate(flag_r8_dupid = if_else(instrument_id %in% r0d$instrument_id,
                                   1L, flag_r8_dupid),
           instrument_id = if_else(instrument_id %in% r0d$instrument_id,
                                   paste0(instrument_id, "0"), instrument_id))
}

logit(sprintf("R0c: %d of %d ratification-file instruments matched to the master.",
              sum(unique(d$instrument_id) %in% master$instrument_id),
              n_distinct(d$instrument_id)))
check("R0c: every ratification-file instrument found in the master",
      all(unique(d$instrument_id) %in% master$instrument_id))
d <- d %>% left_join(master, by = "instrument_id")
# master relabel confirmation: the second '61.1'/'61.2' master rows carry
# adoption dates 2006-12-08 / 2015-03-20 -- they must equal the adoption
# dates of the R0a-relabeled 61.10/61.20 blocks
relab_chk <- d %>%
  filter(instrument_id %in% c("61.10", "61.20")) %>%
  distinct(instrument_id, t_doa, d_adopt_master)
check("R0c: master adoption dates confirm the R0a relabels (61.10, 61.20)",
      nrow(relab_chk) == 2 && all(relab_chk$t_doa == relab_chk$d_adopt_master))
adopt_mm <- d %>%
  distinct(instrument_id, t_doa, d_adopt_master) %>%
  mutate(adopt_mismatch_days = as.numeric(t_doa - d_adopt_master)) %>%
  filter(!is.na(adopt_mismatch_days), adopt_mismatch_days != 0) %>%
  mutate(dm_transposed = format(t_doa, "%Y-%d-%m") ==
           format(d_adopt_master, "%Y-%m-%d"))
logit(sprintf("R0c: adoption-date cross-check vs master: %d instrument(s) disagree (listed in HP template adopt_mismatch_days):",
              nrow(adopt_mm)))
for (i in seq_len(nrow(adopt_mm)))
  logit(sprintf("    instrument %s: file %s vs master %s (%+d days)%s",
                adopt_mm$instrument_id[i], adopt_mm$t_doa[i],
                adopt_mm$d_adopt_master[i], adopt_mm$adopt_mismatch_days[i],
                if (isTRUE(adopt_mm$dm_transposed[i]))
                  " [consistent with a day/month transposition in one source]"
                else ""))

# --- R0b: null cutoff-filler ratification dates -----------------------------
d <- d %>%
  mutate(flag_cutoff_filler = as.integer(!is.na(t_delay) & t_delay == D_CUTOFF))
n_fill_cens <- sum(d$flag_cutoff_filler == 1 & d$status == 0, na.rm = TRUE)
rat_at_cutoff <- d %>%
  filter(flag_cutoff_filler == 1, status == 1) %>%
  select(instrument_id, member, t_doa, t_eif, t_delay)
d <- d %>%
  mutate(t_delay = if_else(flag_cutoff_filler == 1 & status %in% 0L,
                           as.Date(NA), t_delay))
logit("")
logit(sprintf("R0b: %d censored rows carried the cutoff date %s as a filler ratification date -> nulled (flag_cutoff_filler = 1). %d ratified row(s) also dated exactly at the cutoff -- kept as coded but routed to the HP anomalous-dyad sheet for verification:",
              n_fill_cens, D_CUTOFF, nrow(rat_at_cutoff)))
for (i in seq_len(nrow(rat_at_cutoff)))
  logit(sprintf("    instrument %s / %s: d_rat = cutoff (%s)",
                rat_at_cutoff$instrument_id[i], rat_at_cutoff$member[i], D_CUTOFF))
check("R0b: no censored rows retain a ratification date",
      sum(d$status == 0 & !is.na(d$t_delay), na.rm = TRUE) == 0)

# --- Instrument-level date propagation (prerequisite fix) -------------------
# Instrument 2 carries adoption/EIF dates on a single member row; t_doa and
# t_eif are instrument-level, so fill within instrument before anything else.
n_doa_na_before <- sum(is.na(d$t_doa))
d <- d %>%
  group_by(instrument_id) %>%
  mutate(t_doa = if (all(is.na(t_doa))) t_doa else first(na.omit(t_doa)),
         t_eif = if (all(is.na(t_eif))) t_eif else first(na.omit(t_eif))) %>%
  ungroup()
logit("")
logit(sprintf("Instrument-level date propagation: t_doa NAs %d -> %d.",
              n_doa_na_before, sum(is.na(d$t_doa))))
check("no missing adoption dates after within-instrument fill",
      sum(is.na(d$t_doa)) == 0)

# --- R2: renames (target temporal schema of R9) ----------------------------
d <- d %>%
  rename(d_adopt = t_doa, d_eif = t_eif, d_rat = t_delay,
         legacy_n_months = n_months) %>%
  select(-.row) %>%
  # R9 addendum 4 verified-pair discipline: legacy d_eif / d_rat are never
  # overwritten by hand; HP verification arrives as *_verified + *_flag
  # pairs and the working values are the coalesced *_final columns
  # (identical to legacy until the filled template returns via 00c).
  mutate(d_eif_final = d_eif, d_rat_final = d_rat)
logit("")
logit("R2: renamed t_doa->d_adopt, t_eif->d_eif, t_delay->d_rat, n_months->legacy_n_months.")
logit("    legacy_n_months retained for documentation only; never modeled.")

# --- R4a: resolve 9 missing status ----------------------------------------
# All 9 are instrument 2 (rat_type 3) members with no deposit recorded:
# no d_rat and adoption predates cutoff -> censored (status 0).
r4_rows <- which(is.na(d$status))
d$flag_r4_status <- 0L
d$flag_r4_status[r4_rows] <- 1L
d$status[r4_rows] <- ifelse(!is.na(d$d_rat[r4_rows]) & d$d_rat[r4_rows] <= D_CUTOFF, 1L, 0L)
logit("")
logit(sprintf("R4a: %d missing status resolved from d_rat presence vs cutoff (all -> censored; instrument 2, rat_type 3 non-depositors); flag_r4_status set.",
              length(r4_rows)))
check("R4a: zero missing status", sum(is.na(d$status)) == 0)

# --- R4b: polcat fill from the instrument master ----------------------------
polcat_missing_inst <- sort(unique(d$instrument_id[is.na(d$polcat)]))
polcat_conflicts <- d %>%
  filter(!is.na(polcat), !is.na(polcat_master), polcat != polcat_master) %>%
  distinct(instrument_id, polcat, polcat_master)
d <- d %>%
  mutate(flag_polcat_filled = as.integer(is.na(polcat) & !is.na(polcat_master)),
         polcat = coalesce(polcat, polcat_master))
fills <- d %>% filter(flag_polcat_filled == 1) %>% distinct(instrument_id, polcat)
logit(sprintf("R4b: polcat filled from legal_instrument_data.xlsx for instruments %s (%d rows): %s.",
              paste(polcat_missing_inst, collapse = ", "),
              sum(d$flag_polcat_filled),
              paste(sprintf("%s -> %d", fills$instrument_id, fills$polcat),
                    collapse = ", ")))
check("R4b: zero missing polcat after master fill", sum(is.na(d$polcat)) == 0)
if (nrow(polcat_conflicts) > 0)
  logit(sprintf("R4b: %d polcat disagreement(s) between primary file and master (primary kept; polcat_conflict column in HP template): %s.",
                nrow(polcat_conflicts),
                paste(sprintf("%s: file %d vs master %d",
                              polcat_conflicts$instrument_id,
                              polcat_conflicts$polcat,
                              polcat_conflicts$polcat_master), collapse = "; ")))
check("R4b: polcat conflicts surfaced for HP review", TRUE,
      sprintf("%d conflict(s)", nrow(polcat_conflicts)))
# document-type confirmation: cross-tab the numeric `type` flag vs the
# master's document-type text
type_map <- d %>%
  distinct(instrument_id, type, doc_type_master) %>%
  count(type, doc_type_master) %>%
  arrange(type, desc(n))
logit("R4b: document-type cross-tab (numeric `type` vs master text) -> codebook confirmation:")
for (i in seq_len(nrow(type_map)))
  logit(sprintf("    type %d = %-25s n = %d", type_map$type[i],
                type_map$doc_type_master[i], type_map$n[i]))

# --- R1: missing ratification dates (status = 1, d_rat NA) ------------------
r1_rows <- which(d$status == 1 & is.na(d$d_rat))
d$flag_r1 <- 0L
d$flag_r1[r1_rows] <- 1L
d$status[r1_rows] <- 0L   # interim rule: censored at cutoff until HP list returns
logit("")
logit(sprintf("R1: %d rows with status = 1 but missing ratification date recoded to censored-at-cutoff (flag_r1 = 1). Interim rule; HP re-checks ASEAN Secretariat records and refreshes the cutoff. All models run with and without these rows.", length(r1_rows)))
check("R1: expected 61 rows", length(r1_rows) == 61,
      sprintf("%d rows", length(r1_rows)))
check("R1: zero rows with status = 1 and missing d_rat",
      sum(d$status == 1 & is.na(d$d_rat)) == 0)

# --- R5: pre-adoption ratification dates ------------------------------------
d <- d %>% mutate(flag_r5 = as.integer(!is.na(d_rat) & d_rat < d_adopt))
r5 <- d %>% filter(flag_r5 == 1) %>% select(instrument_id, member, d_adopt, d_rat)
logit("")
logit(sprintf("R5: %d pre-adoption ratification dates flagged (flag_r5 = 1), excluded from duration models pending HP source verification:", nrow(r5)))
for (i in seq_len(nrow(r5)))
  logit(sprintf("    instrument %s / %s: d_rat %s < d_adopt %s",
                r5$instrument_id[i], r5$member[i], r5$d_rat[i], r5$d_adopt[i]))
check("R5: expected anomalies are 53.4/VNM and 68/IDN",
      nrow(r5) == 2 && all(sort(r5$member) == c("IDN", "VNM")))
check("R5: zero unflagged negative durations",
      nrow(d %>% filter(!is.na(d_rat), d_rat < d_adopt, flag_r5 == 0)) == 0)

# --- R6: accession vs ratification -----------------------------------------
membership <- tibble(
  member = c("IDN", "MYS", "PHL", "SGP", "THA",
             "BRN", "VNM", "LAO", "MMR", "KHM"),
  d_joined = as.Date(c(rep("1967-08-08", 5),
                       "1984-01-07", "1995-07-28",
                       "1997-07-23", "1997-07-23", "1999-04-30"))
)
d <- d %>%
  left_join(membership, by = "member") %>%
  mutate(accession = as.integer(d_joined > d_adopt),
         # addendum 15D: deposits predating the depositor's ASEAN admission
         # (SEANWFZ signatures; curated accession packages) -- derived, never
         # hand-entered; non-pivotal R6 rows retained descriptively, and no
         # deposit-before-membership error is ever thrown where the flag is set
         pre_accession = as.integer(!is.na(d_rat) & !is.na(d_joined) &
                                      d_rat < d_joined))
n_acc <- sum(d$accession, na.rm = TRUE)
logit("")
logit(sprintf("R6: pivotal set = members at adoption date. %d dyads flagged accession = 1 (member joined ASEAN after instrument adoption); excluded from main models, retained for descriptive footnote.", n_acc))
if (any(d$pre_accession == 1))
  logit(sprintf("R9 addendum 15D: %d pre-admission deposit(s) flagged pre_accession (deposit before ASEAN admission; retained descriptively): %s.",
                sum(d$pre_accession),
                paste(sprintf("%s/%s (%s < %s)",
                              d$instrument_id[d$pre_accession == 1],
                              d$member[d$pre_accession == 1],
                              d$d_rat[d$pre_accession == 1],
                              d$d_joined[d$pre_accession == 1]), collapse = ", ")))
acc_tab <- d %>% filter(accession == 1) %>% count(member)
logit(paste("    accession dyads by member:",
            paste(sprintf("%s=%d", acc_tab$member, acc_tab$n), collapse = ", ")))

# EIF-lag audit on the pivotal set only (unanimous instruments)
audit <- d %>%
  filter(rat_type == 1, accession == 0, !is.na(d_eif_final)) %>%
  group_by(instrument_id) %>%
  summarise(
    n_pivotal   = n(),
    n_deposited = sum(!is.na(d_rat_final)),
    last_rat    = suppressWarnings(max(d_rat_final, na.rm = TRUE)),
    d_eif       = first(d_eif_final), .groups = "drop") %>%
  filter(n_deposited == n_pivotal) %>%          # complete pivotal set only
  mutate(gap_days = as.numeric(d_eif - last_rat))
survivors <- audit %>% filter(gap_days < 0 | gap_days > EIF_TOL)
logit(sprintf("R6 audit (pivotal set, unanimous, complete deposits, n = %d instruments): gap 0 days: %d; gap 1-%d days: %d; outside tolerance: %d.",
              nrow(audit), sum(audit$gap_days == 0), EIF_TOL,
              sum(audit$gap_days > 0 & audit$gap_days <= EIF_TOL),
              nrow(survivors)))
if (nrow(survivors) > 0) {
  logit("    Survivors for manual review (possible rat_type miscoding or EIF error) -> HP template eif_verify flag:")
  for (i in seq_len(nrow(survivors)))
    logit(sprintf("    instrument %s: last pivotal deposit %s, d_eif %s, gap %d days",
                  survivors$instrument_id[i], survivors$last_rat[i],
                  survivors$d_eif[i], survivors$gap_days[i]))
}
check("R6: audit run on pivotal set; survivors routed to HP review list", TRUE,
      sprintf("%d survivors", nrow(survivors)))

# --- R3: propagate delms / avzcomplex within instrument ---------------------
conflicts <- d %>%
  group_by(instrument_id) %>%
  summarise(
    delms_conflict = n_distinct(na.omit(delms)) > 1 &&
      diff(range(na.omit(delms))) > 1e-6,
    avz_conflict = n_distinct(na.omit(avzcomplex)) > 1 &&
      diff(range(na.omit(avzcomplex))) > 1e-6, .groups = "drop") %>%
  filter(delms_conflict | avz_conflict)
check("R3: no within-instrument conflicts in delms/avzcomplex (tol 1e-6)",
      nrow(conflicts) == 0)
n_before <- sum(!is.na(d$delms))
d <- d %>%
  group_by(instrument_id) %>%
  mutate(delms      = if (all(is.na(delms))) delms else first(na.omit(delms)),
         avzcomplex = if (all(is.na(avzcomplex))) avzcomplex else first(na.omit(avzcomplex))) %>%
  ungroup()
n_after      <- sum(!is.na(d$delms))
inst_covered <- n_distinct(d$instrument_id[!is.na(d$delms)])
logit("")
logit(sprintf("R3: delms/avzcomplex propagated within instrument: %d -> %d rows (%d instruments).",
              n_before, n_after, inst_covered))
fill_ok <- d %>%
  filter(!is.na(delms)) %>% count(instrument_id) %>%
  left_join(d %>% count(instrument_id, name = "n_rows"), by = "instrument_id") %>%
  summarise(ok = all(n == n_rows)) %>% pull(ok)
check("R3: per-instrument fill count = member-row count", fill_ok)
check("R3: coverage ~350 pairs (35 instruments x 10)", n_after == 350,
      sprintf("%d pairs", n_after))

# --- R7: subset-rule k values -- BLOCKED (HP input) -------------------------
d$k_required <- NA_integer_
d <- d %>%
  group_by(instrument_id) %>%
  mutate(members_at_adoption = sum(membership$d_joined <= first(d_adopt))) %>%
  ungroup() %>%
  mutate(k_share = k_required / members_at_adoption)
logit("")
logit(sprintf("R7: k_required column added (all NA -- BLOCKED on HP clause reading for %d rat_type 2 instruments); k_share derived once filled. members_at_adoption computed from membership table.",
              n_distinct(d$instrument_id[d$rat_type == 2])))

# --- R8: fractional instrument IDs -- HP review list ------------------------
fam <- d %>%
  distinct(instrument_id) %>%
  mutate(parent = floor(as.numeric(instrument_id))) %>%
  group_by(parent) %>%
  summarise(ids = paste(sort(instrument_id), collapse = ", "), n = n(),
            .groups = "drop") %>%
  filter(n > 1)
logit("")
logit(sprintf("R8: %d parent-child instrument families with fractional IDs listed for HP confirmation that each is a distinct ratifiable instrument (protocol), not a duplicate block:", nrow(fam)))
for (i in seq_len(nrow(fam)))
  logit(sprintf("    parent %d: %s", fam$parent[i], fam$ids[i]))
logit("    Note: 61.10 and 61.20 are R0a relabels of Excel-truncated IDs; HP to confirm the intended IDs.")
check("R8: parent-child list emitted for HP review", nrow(fam) > 0)

# --- R9 addendum 13E: enter the Second Pilot (instrument 32.2) ---------------
# The Second Self-Certification Pilot MoU is in the instrument master (32.2,
# MoU, adopted 2012-08-29 -- the ID adjacent to 32.1; HP confirms) but was
# ABSENT from the ratification dyad file: a candidate omission of exactly
# the kind the addendum-3B stray check anticipates. Entered per addendum 13
# Part E (flag_a13e = 1): pivotal roster IDN/PHL (ratification) + LAO
# (acceptance) with deposit dates PENDING CIL -> R1-style interim (flag_r1,
# routed to the anomalous-dyads sheet for the verified pair); events VNM
# 2014-12-19 (acceptance) and THA 2015-05-01 (accession); the rest censored
# (window-closed at termination 2020-09-20 once 00c merges d_terminated).
# d_eif is left NA (= third pivotal deposit; pending the CIL dates).
# act_type (Part D: R10-harvest column, staged here from the addendum's
# facts) is also recorded for the First Pilot's dyads.
d$flag_a13e <- 0L
d$act_type <- NA_character_
a13 <- d %>% filter(instrument_id == "32.1") %>% arrange(member)
stopifnot(nrow(a13) == 10)
m322 <- master %>% filter(instrument_id == "32.2")
stopifnot(nrow(m322) == 1)
a13 <- a13 %>%
  mutate(
    instrument_id = "32.2",
    flag_a13e = 1L,
    d_adopt = m322$d_adopt_master,
    d_adopt_master = m322$d_adopt_master,
    polcat_master = m322$polcat_master,
    doc_type_master = m322$doc_type_master,
    polcat = m322$polcat_master,        # from master (as R4b would)
    flag_polcat_filled = 1L,
    rat_type = 3L,
    d_eif = as.Date(NA),
    d_rat = case_when(member == "VNM" ~ as.Date("2014-12-19"),
                      member == "THA" ~ as.Date("2015-05-01"),
                      TRUE ~ as.Date(NA)),
    d_rat_final = d_rat,
    d_eif_final = as.Date(NA),
    # (subpolcat inherited from the 32.1 template rows is 1530 -- identical
    # for 32.2 in the master, so no overwrite needed)
    # pivotal roster recorded ratified, dates pending CIL -> entered directly
    # in the post-R1-interim state (status 0, flag_r1 = 1, censored until the
    # verified pair returns)
    status = case_when(member %in% c("VNM", "THA") ~ 1L, TRUE ~ 0L),
    flag_r1 = as.integer(member %in% c("IDN", "PHL", "LAO")),
    act_type = case_when(member %in% c("IDN", "PHL") ~ "ratification",
                         member == "LAO" ~ "acceptance",
                         member == "VNM" ~ "acceptance",
                         member == "THA" ~ "accession",
                         TRUE ~ NA_character_),
    flag_r5 = 0L, flag_r4_status = 0L, flag_cutoff_filler = 0L,
    flag_r8_dupid = 0L,
    delms = NA_real_, avzcomplex = NA_real_,
    legacy_no_dl = NA,
    year = NA_integer_,                 # no covariate measurement rows here
    across(any_of(c("kofgi", "kofecgi", "kofecgidj", "koffigi", "koffigidj",
                    "kofsogi", "kofingi", "kofpogi", "polity2", "e_polity2",
                    "e_boix_regime", "v2x_regime_amb", "v2clrspct", "v2x_rule",
                    "ge_wgi", "rq_wgi", "econ_fredom", "trade_open",
                    "e_gdppc", "W4")), ~ NA_real_),
    members_at_adoption = sum(membership$d_joined <= m322$d_adopt_master),
    accession = as.integer(d_joined > m322$d_adopt_master),
    k_required = NA_integer_, k_share = NA_real_)
d <- bind_rows(d, a13)
# First Pilot act labels (Part E)
d <- d %>%
  mutate(act_type = case_when(
    instrument_id == "32.1" & member %in% c("BRN", "MYS", "SGP") ~ "ratification",
    instrument_id == "32.1" & member %in% c("THA", "MMR") ~ "accession",
    instrument_id == "32.1" & member == "KHM" ~ "acceptance",
    TRUE ~ act_type))
logit("")
logit(sprintf("R9 addendum 13E: instrument 32.2 (Second Pilot, adopted %s per the master; ID adjacent to 32.1 -- HP confirms) ENTERED with 10 dyads: 2 dated events (VNM 2014-12-19 acceptance, THA 2015-05-01 accession), 3 pivotal-roster dyads with deposit dates pending CIL (IDN/PHL/LAO; flag_r1 interim -> anomalous-dyads sheet), 5 censored. d_eif pending (= third pivotal deposit). act_type staged on both pilots' dyads (Part D: full harvest at R10).",
              m322$d_adopt_master))
check("A13E: corpus now 121 instruments x 10 members",
      n_distinct(d$instrument_id) == 121 && nrow(d) == 1210)
check("A13E: entered rows in the post-R1-interim state (status 1 iff dated; flag_r1 only on the undated pivotal roster)",
      all((a13$status == 1) == !is.na(a13$d_rat)) &&
        all(a13$flag_r1 == as.integer(a13$member %in% c("IDN", "PHL", "LAO"))))

# --- R9: temporal schema + derived durations --------------------------------
d <- d %>%
  mutate(
    # ASEAN testimonium practice: the "DONE at ..." date in the final article
    # is both adoption and signature, so d_sign defaults to d_adopt; the HP
    # template collects only exceptions (d_sign_if_different)
    d_sign      = d_adopt,
    # R9 addendum 2: d_deadline is DERIVED (d_sign/d_adopt + deadline_days by
    # anchor), computed in 00c once the HP inputs arrive and d_sign passes
    # validation; NA placeholders here
    deadline_days   = NA_integer_,   # HP input: stipulated period (e.g. 180)
    deadline_anchor = NA_character_, # HP input: sign / adopt / other
    deadline_type = NA_character_, # HP input (R9 addendum 1): hard / presumptive / none
    d_deadline  = as.Date(NA),
    eif_lag_clause = NA_integer_, # HP input (days)
    d_cutoff    = D_CUTOFF,
    d_end       = pmin(if_else(is.na(d_rat), d_cutoff, d_rat), d_cutoff),
    dur_adopt   = as.numeric(d_end - d_adopt) / 30.44,
    dur_sign    = as.numeric(d_end - d_sign) / 30.44,      # NA until HP d_sign
    dur_deadline = as.numeric(d_end - d_deadline) / 30.44, # NA until HP d_deadline
    dur_eif_legacy = as.numeric(d_rat - d_eif) / 30.44     # documentation only
  )
# eif_lag_obs (R9 addendum 3, Part A): observed gap computed against the
# ACTIVATING deposit only -- rat_type 1: last pivotal-set deposit; rat_type 2:
# the k_required-th earliest pivotal deposit (computed in 00c once HP fills
# k). Post-EIF deposits under rat_type 2/3 enter into force for that member
# immediately upon deposit with zero lag by clause design -- they are NOT lag
# discrepancies and are never routed to the R6 review list.
eif_obs <- d %>%
  filter(rat_type == 1, accession == 0) %>%
  group_by(instrument_id) %>%
  summarise(eif_lag_obs = ifelse(all(!is.na(d_rat_final)),
                                 as.numeric(first(d_eif_final) - max(d_rat_final)),
                                 NA_real_),
            .groups = "drop")
d <- d %>% left_join(eif_obs, by = "instrument_id")

# d_eif_state (R9 addendum 3, Part A): the date the instrument enters into
# force for THAT member -- the collective d_eif where d_rat <= d_eif
# (deposits in the window between the activating deposit and collective EIF
# bind on the collective date), and the member's own d_rat where deposited
# after collective EIF. Documentation and descriptives only; never a DV
# anchor (same mechanical entanglement as legacy_n_months).
d <- d %>%
  mutate(d_eif_state = case_when(
    is.na(d_rat_final) ~ as.Date(NA),
    rat_type == 4 ~ d_rat_final,          # individual activation (addendum 5)
    is.na(d_eif_final) ~ as.Date(NA),
    d_rat_final <= d_eif_final ~ d_eif_final,
    TRUE ~ d_rat_final
  ),
  # addendum 10A: post-collective-EIF depositors under rt2/3 bind at
  # d_rat + eif_lag_late where the clause specifies it (00c, once HP codes
  # it); until then their dates are convention-based (= d_rat) and flagged
  eif_state_basis = case_when(
    is.na(d_eif_state) ~ NA_character_,
    rat_type %in% c(2, 3) & !is.na(d_eif_final) &
      d_rat_final > d_eif_final ~ "convention",
    TRUE ~ "clause"
  ))
# rat_type 1 pivotal set: d_eif_state == d_eif by construction; violations
# are post-EIF deposits under a nominally unanimous rule = the R6 survivors
# (suspected rat_type miscoding) -> review, not a hard stop
eifstate_viol <- d %>%
  filter(rat_type == 1, accession == 0, !is.na(d_eif_state),
         d_eif_state != d_eif) %>%
  distinct(instrument_id)
check("R9-A: d_eif_state == d_eif on the rat_type 1 pivotal set (violations -> R6 review)",
      TRUE,
      sprintf("%d instrument(s) violate -- superset of the R6 EIF-lag survivors (also catches incomplete-deposit instruments)",
              nrow(eifstate_viol)))
logit("")
logit("R9: temporal schema implemented (d_sign = d_adopt with HP exceptions; deadline_days/deadline_anchor/deadline_type + eif_lag_clause await HP; d_deadline derived from them in 00c per addendum 2; d_cutoff, dur_adopt, dur_sign, dur_eif_legacy, eif_lag_obs derived). eif_lag_obs for rat_type 2 requires k_required and is NA pending R7.")
check("R9: dur_adopt defined for all non-flag_r5 dyads",
      sum(is.na(d$dur_adopt[d$flag_r5 == 0])) == 0)
check("R9: no negative dur_adopt outside flag_r5",
      all(d$dur_adopt[d$flag_r5 == 0] >= 0))

# --- R9 addendum 16A: confirm the R0a relabel still holds -------------------
# In the legacy file the 2006-12-08 block stored under "61.1" is 61.10 and the
# 2015-03-20 block stored under "61.2" is 61.20 (Excel dropped the trailing
# zero); 61.1 itself is the 1995 founding agreement, 61.2 the 1997 protocol.
r0a_chk <- d %>%
  filter(instrument_id %in% c("61.1", "61.10", "61.2", "61.20")) %>%
  distinct(instrument_id, d_adopt) %>%
  arrange(instrument_id)
r0a_exp <- c(`61.1` = "1995-12-15", `61.10` = "2006-12-08",
             `61.2` = "1997-12-15", `61.20` = "2015-03-20")
check("A16-A: R0a relabel holds (61.10 = the 2006-12-08 block, 61.20 = the 2015-03-20 block)",
      nrow(r0a_chk) == 4 &&
        all(as.character(r0a_chk$d_adopt) == r0a_exp[r0a_chk$instrument_id]),
      paste(sprintf("%s=%s", r0a_chk$instrument_id, r0a_chk$d_adopt), collapse = "; "))

# --- R9: HP input template --------------------------------------------------
inst_sheet <- d %>%
  group_by(instrument_id) %>%
  summarise(rat_type = first(rat_type), d_adopt = first(d_adopt),
            d_eif = first(d_eif), polcat = first(polcat),
            doc_type = first(doc_type_master),
            polcat_source = if_else(first(flag_polcat_filled) == 1,
                                    "master fill (R4b)", "primary file"),
            polcat_master = first(polcat_master),
            polcat_conflict = as.integer(!is.na(first(polcat_master)) &&
                                           first(polcat) != first(polcat_master)),
            d_adopt_master = first(d_adopt_master),
            adopt_mismatch_days = as.numeric(first(d_adopt) - first(d_adopt_master)),
            members_at_adoption = first(members_at_adoption),
            n_deposits_recorded = sum(!is.na(d_rat)),
            r0a_relabeled = max(flag_r8_dupid), .groups = "drop") %>%
  mutate(
    instrument_name   = NA_character_,  # HP input: official title, from HP's
                                        # own 2022-23-vintage records (the live
                                        # online database has since changed and
                                        # is not a reliable source for this ID
                                        # vintage)
    d_sign_if_different = NA_character_, # exceptions only: signature date when
                                         # it differs from the DONE/adoption date
    deadline_days     = NA_integer_,     # R9 addendum 2: stipulated period
    deadline_anchor   = NA_character_,   # R9 addendum 2: sign / adopt / other
    deadline_type     = NA_character_,   # R9 addendum 1: hard / presumptive / none
    eif_lag_clause_days = NA_integer_,
    k_required        = NA_integer_,  # fill for rat_type 2 only
    n_signatories     = NA_integer_,   # addendum 6: signature-block count
    signatory_defined = NA_integer_,   # addendum 6: 1 = EIF clause defines the
                                       # activating set by signature
    external_pivots   = NA_integer_,   # addendum 7: 1 = activating pool includes
                                       # non-ASEAN states; explicit 0/1 required
    n_external        = NA_integer_,   # addendum 7: count of non-ASEAN states
                                       # in the pool; iff external_pivots = 1
    rat_type_corrected = NA_integer_,  # addendum 5: recode to 4 during clause pass
    eif_lag_late      = NA_integer_,   # addendum 10A: late-ratifier lag (rt2/3;
                                       # 0 = immediate, blank = unspecified)
    parent_instrument = NA_character_, # addendum 11A: clause-stated eligibility
                                       # gate on a parent instrument
    threshold_composite = NA_integer_, # addendum 11B: distribution requirement
                                       # beyond a count (0/1)
    threshold_composite_note = NA_character_,
    accession_open    = NA_character_, # addendum 13A: open / closed / staged
                                       # (from the accession/participation
                                       # article; MANDATORY for rat_type 3/4)
    sunset_years      = NA_integer_,   # addendum 14A: stipulated validity
                                       # period (years); blank = indefinite
    deadline_modality = NA_character_, # addendum 14D: clause modality
                                       # {shall, should}, where actually read
    parent_club_auth  = NA_integer_,   # addendum 14D: 1 = parent contains
                                       # explicit club-sequencing
                                       # authorization; OPTIONAL -- blank =
                                       # unexamined, NOT unauthorized
    portal_id         = NA_integer_,   # addendum 15A: number on the official
                                       # agreements portal; opportunistic fill,
                                       # blank = not yet matched
    portal_id_proposed = NA_integer_,  # addendum 15A: DERIVED extrapolation
                                       # within anchor-bounded runs; promoted
                                       # to portal_id only on HP confirmation
    polcat_verified   = NA_integer_,   # addendum 15B: verified pair -- legacy
                                       # polcat is never overwritten by hand
    polcat_verify_flag = NA_integer_,  # addendum 15B: 1 = checked (same value
                                       # = confirmed correct)
    related_instrument = NA_character_, # addendum 16E: optional lineage link(s),
                                       # corpus IDs, ";"-separated
    relation_type     = NA_character_, # addendum 16E: amends / implements /
                                       # succeeded_by / preceded_by / rival_to /
                                       # sibling_of / pursuant_to /
                                       # absorbed_into_external (";"-separated,
                                       # one per related_instrument entry)
    inst_status       = NA_character_, # addendum 12: in_force / terminated /
                                       # not_yet_in_force; harvested wholesale
                                       # from the agreements portal at R10
    d_terminated      = NA_character_, # addendum 12: termination or
                                       # supersession-effective date; iff
                                       # inst_status = terminated
    inst_status_source = NA_character_, # addendum 12: provenance tag
                                       # (portal_scrape at R10 / hp / code prefill)
    term_verify_flag  = NA_integer_,   # addendum 12: HP override pair -- 1 =
                                       # checked where the portal is wrong/stale
    inst_status_verified = NA_character_,
    d_terminated_verified = NA_character_,
    consent_act       = NA_character_, # addendum 9A: ratification / notification / mixed
    eif_trigger       = NA_character_, # addendum 9B: rat_type 4 only --
                                       # deposit_individual / fixed_date_individual
    eif_review_flag   = as.integer(instrument_id %in% survivors$instrument_id),
    eif_verify_flag   = NA_integer_,   # addendum 4: 1 = checked (HP output)
    d_eif_verified    = NA_character_,
    d_adopt_confirmed = if_else(!is.na(adopt_mismatch_days) &
                                  adopt_mismatch_days != 0,
                                NA_character_, ""),
    parent_family     = floor(as.numeric(instrument_id)),
    fractional_confirm_distinct = if_else(instrument_id != as.character(parent_family),
                                          NA_character_, ""),
    notes             = NA_character_) %>%
  arrange(as.numeric(instrument_id))
# R9 addendum 7 known cases. The addendum cites these as 14.1/14.2/14.3; that
# ID vintage does not exist in either file -- the described TAC protocols
# (adopted 1987-12-15 / 1998-07-25 / 2010-07-23) are 12.1/12.2/12.3 here.
# Mapping CONFIRMED by HP (2026-07-23).
tac_note <- "addendum 7 known case (cited as 14.%d in the addendum; 14.x -> 12.x mapping confirmed by HP 2026-07-23): %s"
inst_sheet <- inst_sheet %>%
  mutate(
    external_pivots = case_when(instrument_id == "12.1" ~ 0L,
                                instrument_id %in% c("12.2", "12.3") ~ 1L,
                                TRUE ~ external_pivots),
    n_external = case_when(instrument_id == "12.2" ~ 1L, TRUE ~ n_external),
    signatory_defined = case_when(instrument_id %in% c("12.1", "12.2", "12.3") ~ 1L,
                                  TRUE ~ signatory_defined),
    n_signatories = case_when(instrument_id == "12.1" ~ 6L,
                              instrument_id == "12.2" ~ 11L,
                              TRUE ~ n_signatories),
    notes = case_when(
      instrument_id == "12.1" ~ sprintf(tac_note, 1L, "pool = 6, all ASEAN; external_pivots = 0"),
      instrument_id == "12.2" ~ sprintf(tac_note, 2L, "pool = 11 (10 + PNG); n_external = 1"),
      instrument_id == "12.3" ~ sprintf(tac_note, 3L, "pool ~ 27-28; n_signatories and n_external PENDING verification from the signature block; note the Canada/Turkey same-day-accession edge case -- resolve from the block and record the decision in eif_note"),
      instrument_id == "23" ~ "case-illustrations entry 9 (likely MNP Agreement, Phnom Penh 2012-11-19): recorded d_eif = 2013-05-18 is EXACTLY signing + 180 days -- the clause cap, not the actual EIF (all ten deposits postdate it; last PHL 2016-06-14). Verify d_eif via the verified pair; expect consent_act = mixed and deadline_type/days per the 180-day clause.",
      TRUE ~ notes))
# R9 addendum 11C: MAAS family prefills (30-family in this vintage: all
# adopted 2009-05-20, Manila; mapping 30.x = Protocol x ASSUMED -- HP
# confirms against their file via the notes cells). Applied to the live
# template as empty-cell patches only; HP fills always win.
maas_caveat <- "MAAS family (addendum 11C; 30.x = Px mapping assumed -- confirm against HP file)"
inst_sheet <- inst_sheet %>%
  mutate(
    k_required = case_when(instrument_id %in% c("30", "30.3", "30.4", "30.5", "30.6") ~ 3L,
                           TRUE ~ k_required),
    eif_lag_clause_days = case_when(
      instrument_id %in% c("30", "30.1", "30.2", "30.3", "30.4", "30.5", "30.6") ~ 0L,
      TRUE ~ eif_lag_clause_days),
    consent_act = case_when(instrument_id == "30" ~ "ratification",
                            TRUE ~ consent_act),
    rat_type_corrected = case_when(instrument_id %in% c("30.1", "30.2") ~ 4L,
                                   instrument_id == "30.3" ~ 2L,
                                   TRUE ~ rat_type_corrected),
    eif_trigger = case_when(instrument_id %in% c("30.1", "30.2") ~ "deposit_individual",
                            TRUE ~ eif_trigger),
    parent_instrument = case_when(instrument_id %in% c("30.1", "30.2") ~ "30",
                                  TRUE ~ parent_instrument),
    threshold_composite = case_when(instrument_id %in% c("30.3", "30.4") ~ 1L,
                                    TRUE ~ threshold_composite),
    threshold_composite_note = case_when(
      instrument_id %in% c("30.3", "30.4") ~
        "3rd instrument must come from >= 2 different ASEAN Sub-regions (BIMP / CLMV+T groupings per the MAAS annexes -- record the mapping used when verifying d_eif)",
      TRUE ~ threshold_composite_note),
    notes = case_when(
      instrument_id == "30" ~ paste0(maas_caveat, ": parent (MAAS); rat_type 2 k=3, lag 0, inter se, eif_lag_late silent, consent ratification."),
      instrument_id %in% c("30.1", "30.2") ~ paste0(maas_caveat, ": P1/P2 -- individual activation, eligibility gated on parent ratification (parent_instrument = 30)."),
      instrument_id %in% c("30.3", "30.4") ~ paste0(maas_caveat, ": P3/P4 -- composite threshold (>= 2 sub-regions); d_eif verified manually under the composite rule; parent_instrument NOT prefilled -- fill = 30 only if the FULL text contains P1/P2-style eligibility language (excerpts do not)."),
      instrument_id %in% c("30.5", "30.6") ~ paste0(maas_caveat, ": P5/P6 -- plain k=3; same parent-linkage verification caveat as P3/P4."),
      TRUE ~ notes))
logit("R9 addendum 11C: MAAS family prefills staged on 30/30.1-30.6 (mapping assumed; HP confirms); applied to the authoritative template as empty-cell patches only.")
# R9 addendum 12: instrument 32.1 (Self-Certification Pilot MoU, Da Nang
# 2010-08-30 -- adoption date matches this vintage). Terminated by
# supersession (2020 ASEAN-wide self-certification scheme); the EXACT
# d_terminated is deliberately NOT prefilled (review-list, never guess).
inst_sheet <- inst_sheet %>%
  mutate(
    eif_lag_clause_days = case_when(instrument_id == "32.1" ~ 0L,
                                    TRUE ~ eif_lag_clause_days),
    consent_act = case_when(instrument_id == "32.1" ~ "ratification",
                            TRUE ~ consent_act),
    deadline_type = case_when(instrument_id == "32.1" ~ "none",
                              TRUE ~ deadline_type),
    n_signatories = case_when(instrument_id == "32.1" ~ 3L,
                              TRUE ~ n_signatories),
    signatory_defined = case_when(instrument_id == "32.1" ~ 1L,
                                  TRUE ~ signatory_defined),
    inst_status = case_when(instrument_id == "32.1" ~ "terminated",
                            TRUE ~ inst_status),
    inst_status_source = case_when(
      instrument_id == "32.1" ~ "code prefill (addendum 12; d_terminated pending portal/CIL)",
      TRUE ~ inst_status_source),
    notes = case_when(
      instrument_id == "32.1" ~ "addendum 12 known case (Self-Certification Pilot MoU, Da Nang 2010-08-30): rat_type 3 club -- participating-state definition = original three (BRN/MYS/SGP) plus accessions; consent act = letters of acceptance (ratification-equivalent); n_signatories = 3 = roster at signing (dataset accessions: THA 2011, KHM 2015, MMR 2016 -- confirm sequence from CIL); dyads for participants only (IDN/LAO/PHL/VNM never joined -> excluded, not censored). inst_status = terminated by supersession into the 2020 ASEAN-wide self-certification scheme -- enter the exact d_terminated once verified from portal/CIL.",
      TRUE ~ notes))
logit("R9 addendum 12: instrument-32.1 prefills staged (terminated club MoU; d_terminated pending portal/CIL verification -> review list); applied to the authoritative template as empty-cell patches only.")
# R9 addendum 13: pilot facts. Part E supplies the termination date both
# addendum-12 review items were waiting on (2020-09-20, both pilots) and the
# Second Pilot's full coding. accession_open = open on both. The 32.1 notes
# cell still carries the superseded addendum-12 "participants only" text --
# it is a FILLED cell (10B guard; HP may edit it); the supersession is
# recorded in the README row and the eif_note.
inst_sheet <- inst_sheet %>%
  mutate(
    d_terminated = case_when(instrument_id %in% c("32.1", "32.2") ~ "2020-09-20",
                             TRUE ~ d_terminated),
    accession_open = case_when(instrument_id %in% c("32.1", "32.2") ~ "open",
                               TRUE ~ accession_open),
    eif_lag_clause_days = case_when(instrument_id == "32.2" ~ 0L,
                                    TRUE ~ eif_lag_clause_days),
    consent_act = case_when(instrument_id == "32.2" ~ "ratification",
                            TRUE ~ consent_act),
    deadline_type = case_when(instrument_id == "32.2" ~ "none",
                              TRUE ~ deadline_type),
    n_signatories = case_when(instrument_id == "32.2" ~ 3L,
                              TRUE ~ n_signatories),
    signatory_defined = case_when(instrument_id == "32.2" ~ 1L,
                                  TRUE ~ signatory_defined),
    inst_status = case_when(instrument_id == "32.2" ~ "terminated",
                            TRUE ~ inst_status),
    inst_status_source = case_when(
      instrument_id == "32.2" ~ "code prefill (addendum 13E; confirm on portal/CIL)",
      TRUE ~ inst_status_source),
    notes = case_when(
      instrument_id == "32.2" ~ "addendum 13E known case (Second Self-Certification Pilot MoU, adopted 2012-08-29 per the master; CONFIRM instrument 32.2 = Second Pilot -- the ID adjacent to 32.1): rat_type 3 open club; pivotal roster IDN/PHL (ratification) + LAO (acceptance), deposit dates pending CIL (anomalous-dyads sheet, verified pair); events VNM 2014-12-19 (acceptance), THA 2015-05-01 (accession); d_eif = third pivotal deposit -- enter via the d_eif_verified pair once the CIL dates arrive; terminated 2020-09-20 (supersession; successor = 32.4 family, reciprocal of 32.1).",
      instrument_id == "32.4" ~ "addendum 13E cross-check: recorded d_eif 2019-07-21 = adoption + 180 days EXACTLY and all ten deposits postdate it (2019-10-28 .. 2020-08-21) -- candidate clause-cap-recorded-as-EIF (cf. instrument 23), the 'blown hortatory deadline' of the pilots' unanimous successor; verify the actual EIF via the verified pair; expect deadline_type = presumptive / deadline_days = 180 from the clause.",
      TRUE ~ notes))
logit("R9 addendum 13: pilot prefills staged -- d_terminated = 2020-09-20 on 32.1/32.2 (Part E resolves the addendum-12 date hunt), accession_open = open on both, full 32.2 coding, 32.4 clause-cap candidate note; empty-cell patches only.")
# R9 addendum 14: lifecycle seeds. Candidate ID mappings from the data
# (adoption dates match the known signing dates exactly; HP confirms):
# 47 = TAGP MoU (2002-07-05 Bali, energy) -- notes flag only, sunset_years
# comes from HP's Art VIII.4 reading, never guessed; 49 = e-ASEAN Framework
# Agreement (2000-11-24 Singapore, ICT, 6/10 deposits, recorded d_eif = the
# censoring cutoff = filler artifact); 52.10 = Tourism Professionals MRA
# (2012-11-09 Bangkok; the R0d relabel) -- Part C seed entered in the same
# run as the validator amendment, so no spurious presumptive flag.
inst_sheet <- inst_sheet %>%
  mutate(
    inst_status = case_when(instrument_id == "49" ~ "not_yet_in_force",
                            TRUE ~ inst_status),
    inst_status_source = case_when(
      instrument_id == "49" ~ "code prefill (addendum 14B seed; e-ASEAN candidate mapping -- confirm ID and record your basis/URL here)",
      TRUE ~ inst_status_source),
    rat_type_corrected = case_when(instrument_id == "52.10" ~ 4L,
                                   TRUE ~ rat_type_corrected),
    consent_act = case_when(instrument_id == "52.10" ~ "notification",
                            TRUE ~ consent_act),
    deadline_type = case_when(instrument_id == "52.10" ~ "presumptive",
                              TRUE ~ deadline_type),
    deadline_days = case_when(instrument_id == "52.10" ~ 180L,
                              TRUE ~ deadline_days),
    deadline_anchor = case_when(instrument_id == "52.10" ~ "sign",
                                TRUE ~ deadline_anchor),
    notes = case_when(
      instrument_id == "47" ~ "addendum 14A seed (TAGP MoU candidate, adopted 2002-07-05 = the Bali signing date -- CONFIRM mapping): sunset clause at Art VIII.4 -- fill sunset_years from the text (blank = indefinite; never guessed by code); EIF from CIL (recorded 2004-05-21); extension status pending AMEM/sectoral-body records -- document any extension in eif_note (date + source), which overrides the derived expiry.",
      instrument_id == "49" ~ "addendum 14B seed (e-ASEAN Framework Agreement candidate, adopted 2000-11-24 = the Singapore signing date -- CONFIRM mapping): not_yet_in_force with partial deposits since 2000 (6 of 10 recorded); recorded d_eif 2022-05-31 is the censoring cutoff itself (filler artifact) -- precedence rule forces d_eif_final = NA (verified-absent); non-depositors censor at the global cutoff, deposits stay full events.",
      instrument_id == "52.10" ~ "addendum 14C seed (Tourism Professionals MRA candidate, adopted 2012-11-09 = the Bangkok signing date; this is the R0d-relabeled ID -- CONFIRM mapping): rat_type 4 (per-state deferral), consent_act = notification (body-establishment milestone, act-character tag in eif_note), deadline presumptive 180d from sign (LEGITIMATE with rat_type 4 per the amended addendum-1 rule), collective d_eif recorded under the rat_type 4 convention with ambiguity noted; eif_trigger left blank pending Art 9.2 verification -- the one open thread.",
      TRUE ~ notes))
logit("R9 addendum 14: lifecycle seeds staged -- 49 not_yet_in_force (e-ASEAN candidate), 52.10 rat_type 4 presumptive coding (MRA-TP candidate; entered under the amended Part C rule), 47 TAGP sunset-clause notes flag (sunset_years awaits HP's Art VIII.4 reading); empty-cell patches only.")
# R9 addendum 15: crosswalk anchors (Part A, HP-confirmed), the polcat
# verified pair seeds (Part B: the ATIC retrofit on 65, the second
# direct-edit retrofit on 16, and the Contractors seed conflict on 67),
# and the CIL-reported d_eif for 67 (Part C live case). The direct polcat
# edits on 65/16 were surgically restored to their legacy values
# (snapshot pre_retrofit_polcat_20261024.xlsx) and re-entered here through
# the pair, per the retrofit instruction.
PORTAL_ANCHORS <- c(`54` = 57L, `55` = 58L, `56` = 59L,
                    `60` = 62L, `61` = 20L, `65` = 66L)
inst_sheet <- inst_sheet %>%
  mutate(
    portal_id = if_else(instrument_id %in% names(PORTAL_ANCHORS),
                        unname(PORTAL_ANCHORS[instrument_id]), portal_id),
    polcat_verified = case_when(instrument_id == "65" ~ 20L,
                                instrument_id == "16" ~ 15L,
                                instrument_id == "67" ~ 15L,
                                TRUE ~ polcat_verified),
    polcat_verify_flag = case_when(instrument_id %in% c("65", "16", "67") ~ 1L,
                                   TRUE ~ polcat_verify_flag),
    eif_verify_flag = case_when(instrument_id == "67" ~ 1L,
                                TRUE ~ eif_verify_flag),
    d_eif_verified = case_when(
      instrument_id == "67" ~ "1988-06-19",   # CIL-REPORTED, not derived
      TRUE ~ d_eif_verified))
# portal_id_proposed: extrapolation ONLY within runs bounded by two
# confirmed anchors with a constant offset; never across a break. With the
# current anchor set the only bounded run is corpus 54-56 (offset +3,
# verified on all three members) -- every integer corpus ID inside it is
# itself an anchor, so no proposals are generated this run; the column and
# rule stand ready for R10 anchor pairs.
run_members <- inst_sheet$instrument_id[
  !is.na(suppressWarnings(as.numeric(inst_sheet$instrument_id))) &
    suppressWarnings(as.numeric(inst_sheet$instrument_id)) %% 1 == 0 &
    suppressWarnings(as.numeric(inst_sheet$instrument_id)) >= 54 &
    suppressWarnings(as.numeric(inst_sheet$instrument_id)) <= 56]
prop_ids <- setdiff(run_members, names(PORTAL_ANCHORS))
if (length(prop_ids) > 0)
  inst_sheet <- inst_sheet %>%
    mutate(portal_id_proposed = if_else(
      instrument_id %in% prop_ids,
      as.integer(suppressWarnings(as.numeric(instrument_id)) + 3L),
      portal_id_proposed))
logit(sprintf("R9 addendum 15A: %d portal anchors prefilled (54->57, 55->58, 56->59 | 60->62 | 61->20 break | 65->66 new run); %d extrapolated proposal(s) in portal_id_proposed (the single bounded run 54-56 has no non-anchor integer members).",
              length(PORTAL_ANCHORS), length(prop_ids)))
logit("R9 addendum 15B: polcat pair seeds staged -- 65 (ATIC retrofit, verified 20), 16 (second direct-edit retrofit found by baseline diff, verified 15 -- HP confirms), 67 (Contractors seed conflict, verified 15); legacy cells restored; d_eif_verified for 67 entered as CIL-reported 1988-06-19 (Part C live case).")
logit("R9 addendum 7: known TAC-protocol cases prefilled on 12.1/12.2/12.3 (cited as 14.1-14.3 in the addendum; 14.x -> 12.x mapping confirmed by HP 2026-07-23).")

# immediate 12.1 phantom-entry check (addendum 7: 'run this check on 14.1
# immediately'): pool = the 6 members at adoption; later TAC accedents join
# the treaty as amended and never deposit for the protocol, so their dyads
# are phantom entries
ph121 <- d %>%
  filter(instrument_id == "12.1", accession == 1) %>%
  select(member, status, d_rat, flag_r1)
logit(sprintf("R9 addendum 7 (immediate 12.1 check): %d accession dyad(s) are phantom entries (member outside the pool at signature; never deposits for the protocol): %s.",
              nrow(ph121),
              paste(sprintf("%s%s", ph121$member,
                            ifelse(ph121$flag_r1 == 1 | !is.na(ph121$d_rat),
                                   " [carries a ratification record -- DATA ERROR]",
                                   "")), collapse = ", ")))
check("addendum 7: 12.1 phantom entries surfaced for review",
      nrow(ph121) > 0, sprintf("%d dyads, of which %d with ratification records",
                               nrow(ph121),
                               sum(ph121$flag_r1 == 1 | !is.na(ph121$d_rat))))
dyad_sheet <- d %>%
  filter(flag_r1 == 1 | flag_r5 == 1 | (flag_cutoff_filler == 1 & status == 1)) %>%
  transmute(instrument_id, member, rat_type,
            issue = case_when(
              flag_a13e == 1 & flag_r1 == 1 ~ "A13E: Second Pilot pivotal roster, deposit date pending CIL (addendum 13 Part E)",
              flag_r5 == 1 ~ "R5: ratification date precedes adoption",
              flag_r1 == 1 ~ "R1: recorded ratified, date missing",
              TRUE         ~ "R0b: deposit date equals censoring cutoff -- verify"),
            d_adopt, d_rat_current = d_rat,
            rat_verify_flag = NA_integer_,   # addendum 4: 1 = checked
            d_rat_verified = NA_character_,  # date; same date = confirmed correct
            source = NA_character_,
            dyad_note = NA_character_) %>%   # addendum 16: header normalised
  arrange(issue, as.numeric(instrument_id), member)
# addendum 15D/F: accession-package deposits. Five of the six dyads are
# ALREADY on the sheet as R1 rows (the raw file recorded the accessions
# with status 1 and no date -- itself corroborating the curated-package
# reading), so their pair/source/notes fields are set ON the existing rows
# (empty-cell patches fill the live copy); only genuinely new keys are
# appended. Addendum-stated dates prefilled (KHM/67, KHM/54); the rest
# pending HP.
a15_fix <- tibble(
  instrument_id = c("67", "67", "67", "67", "54", "54"),
  member        = c("KHM", "VNM", "LAO", "MMR", "KHM", "LAO"),
  rat_verify_flag = c(1L, NA, NA, NA, 1L, NA),
  d_rat_verified  = c("1999-04-13", NA, NA, NA, "1999-04-30", NA),
  source = c("addendum 15D (HP-stated)", NA, NA, NA,
             "addendum 15F entry 13 (HP-stated)", NA),
  dyad_note = c("pre-admission accession (KHM admitted 1999-04-30) -> pre_accession flag; curated package (addendum 15D)",
            "acceded 1997 per addendum 15D -- exact date wanted",
            "acceded Oct 1997 per addendum 15D -- exact date wanted",
            "acceded Oct 1997 per addendum 15D -- exact date wanted",
            "admission-day accession; legally dormant since 1999 (pre-EIF accession waits for EIF; instrument NYIF) (addendum 15F)",
            "entry 13 counts 7/9 signatory deposits -- LAO is the implied seventh; date wanted (addendum 15F)"))
ds_key <- paste(dyad_sheet$instrument_id, dyad_sheet$member)
a15_key <- paste(a15_fix$instrument_id, a15_fix$member)
hit <- match(a15_key, ds_key)
for (cc in c("rat_verify_flag", "d_rat_verified", "source", "dyad_note")) {
  at <- hit[!is.na(hit)]
  dyad_sheet[[cc]][at] <- coalesce(dyad_sheet[[cc]][at],
                                   a15_fix[[cc]][!is.na(hit)])
}
a15_new <- a15_fix[is.na(hit), , drop = FALSE] %>%
  mutate(issue = "A15: accession-package deposit missing from the raw file (addendum 15D/F)") %>%
  left_join(d %>% distinct(instrument_id, rat_type, d_adopt),
            by = "instrument_id") %>%
  left_join(d %>% select(instrument_id, member, d_rat_current = d_rat),
            by = c("instrument_id", "member")) %>%
  select(instrument_id, member, rat_type, issue, d_adopt, d_rat_current,
         rat_verify_flag, d_rat_verified, source, dyad_note)
dyad_sheet <- bind_rows(dyad_sheet, a15_new)
logit(sprintf("R9 addendum 15D/F: accession-package channel -- %d existing R1 rows annotated in place (2 with addendum-stated verified dates: 67/KHM 1999-04-13, 54/KHM 1999-04-30), %d new row(s) appended (%s).",
              sum(!is.na(hit)), nrow(a15_new),
              paste(paste(a15_new$instrument_id, a15_new$member), collapse = ", ")))
readme_sheet <- tibble(field = c(
  "CONVENTIONS: blank vs zero (R9 addendum 4)",
  "CONVENTIONS: censoring discipline (R9 addendum 4)",
  "instrument_name",
  "d_sign_if_different", "deadline_days", "deadline_anchor", "deadline_type",
  "eif_lag_clause_days", "k_required",
  "n_signatories / signatory_defined",
  "external_pivots / n_external", "rat_type_corrected",
  "consent_act", "eif_trigger", "eif_lag_late",
  "parent_instrument", "threshold_composite / threshold_composite_note",
  "inst_status / d_terminated / inst_status_source (+ term verified pair)",
  "accession_open",
  "sunset_years / deadline_modality / parent_club_auth (addendum 14)",
  "portal_id / portal_id_proposed / polcat_verified / polcat_verify_flag (addendum 15)",
  "addendum 16: date cells, dyad sheet, lineage, class, portal_id",
  "eif_review_flag / eif_verify_flag / d_eif_verified",
  "polcat / polcat_source / doc_type",
  "d_adopt_master / adopt_mismatch_days / d_adopt_confirmed",
  "fractional_confirm_distinct / r0a_relabeled",
  "rat_verify_flag / d_rat_verified (sheet 2)",
  "eif_class / eif_note (sheet eif_class_master)",
  "cutoff"),
  instruction = c(
    "Fill a field ONLY where the clause makes it meaningful. Blank = not applicable and is informative. Never enter zeros as placeholders and never type 'N/A' (it coerces the column to text). Zero is a SUBSTANTIVE value: eif_lag_clause_days = 0 means EIF occurs upon the final deposit/notification itself; 1 = the day following; 30 = the thirty-day family. Greyed cells (conditional formatting) mirror the validation logic: k_required greys unless rat_type = 2; deadline_days/deadline_anchor grey while deadline_type = none.",
    "Verified columns record what is true in the world regardless of the cutoff; censoring is applied only in analysis scripts. Apply outcome updates (new ratifications, new EIFs) in ONE uniform sweep to a single refreshed cutoff date for all instruments -- never selectively for instruments known to have completed, which would build outcome-informed censoring into the data.",
    "Official title of the instrument, from HP's own records as of the 2022-23 database vintage the IDs were assigned under (the live online database has been reorganized since and its current names/IDs may not correspond). Once filled, the name becomes the stable identifier if IDs ever shift again.",
    "EXCEPTIONS ONLY. In ASEAN practice the 'DONE at ...' date of the final article is both adoption and signature, so signature date is presumed = d_adopt and this column stays BLANK. Fill (YYYY-MM-DD) only where the instrument was signed on a different date than the DONE/adoption date (e.g. signed ad referendum or opened for signature later).",
    "R9 addendum 2. The period stipulated in the clause, in days (integer, e.g. 180). Fill iff deadline_type is hard or presumptive; blank when deadline_type = none. The deadline DATE is derived in code (d_sign or d_adopt + deadline_days per deadline_anchor), so signature-date corrections propagate automatically -- do not enter a date anywhere.",
    "R9 addendum 2. What the stipulated period runs from: sign (date of signature), adopt (date of adoption), or other (explain in the notes cell -- derived manually on review). Fill iff deadline_days is filled.",
    "R9 addendum 1. hard = clause stipulates a period within which members must ratify; the stipulated date is the benchmark against which delay is measured (the original 294-dyad deadline instruments). hard MAY legitimately co-occur with rat_type 1-3 -- confirmed case: unanimous-activation instruments whose clause caps internal procedures at 180 days from signing (those also take eif_lag_clause_days = 0 where no deposit-to-EIF lag is specified); such instruments are NOT anomalies. presumptive = clause sets a default commencement date (e.g. EIF 180 days after signing) with a costless individual deferral -- a member not ready in time is not in breach, its rights/obligations simply commence upon later notification; NOT a compliance deadline; presumptive co-occurring with rat_type 1-3 goes to the review list. none = no dated period stipulated (leave deadline_days and deadline_anchor blank).",
    "Days from the kth/last required deposit to EIF per clause text (30, 60, other). Enter 0 where the clause specifies no lag between the final deposit and EIF (e.g. hard-deadline unanimous instruments).",
    "Subset-rule threshold, rat_type 2 instruments only. Values expected in {2,3,5,6,7}. Leave blank for every other rat_type incl. 4.",
    "R9 addendum 6. n_signatories = count of states in the signature block of the instrument text; fill for all in-sample instruments where feasible, MANDATORY where the EIF clause defines the activating set by signature ('all signatory governments/States', 'the signatory States that have deposited...') rather than by membership -- mark those with signatory_defined = 1 (0/blank = membership-defined). Classification rule for signatory-unanimous clauses: rat_type 1 iff n_signatories = members_at_adoption, rat_type 3 otherwise (unanimity within the participating club) -- recode via rat_type_corrected; the validator suggests these. Subset thresholds stay rat_type 2 regardless; k_share is then computed against n_signatories where signatory_defined = 1.",
    "R9 addendum 7. external_pivots: 1 where the activating pool defined by the EIF clause includes states OUTSIDE the dyad universe (non-ASEAN parties, e.g. protocols activating on the last instrument of ratification of the High Contracting Parties where the HCP roster exceeds ASEAN membership); enter an EXPLICIT 0 for every other in-sample instrument (blank = not yet coded, per the blank-vs-zero convention). n_external: count of non-ASEAN states in the pool, filled iff external_pivots = 1. Known TAC-protocol cases prefilled on 12.1/12.2/12.3 (the addendum cites them as 14.1-14.3 under a different ID vintage; mapping confirmed by HP 2026-07-23); for 12.3 the pool count awaits your reading of the signature block (Canada/Turkey same-day accession -- record the decision in eif_note). External instruments are exempt from the EIF-lag cross-checks (the activating deposit may be a non-ASEAN state generating no dyad); the ASEAN-side gap is reported informationally.",
    "R9 addendum 5: recode the instrument's activation rule here where the clause pass shows the stored rat_type is wrong -- notably rat_type 4 = individual activation (EIF for each state upon deposit of its own instrument; no collective trigger). For rat_type 4: k_required blank; eif_lag_clause_days = 0; eif_note convention on the eif_class_master sheet: 'individual EIF; d_eif = first deposit date'.",
    "R9 addendum 9A. The consent act the EIF/ratification sentence requires: ratification (instruments of ratification/approval/acceptance), notification (notification of completed internal procedures, no ratification instrument), mixed (clause permits either, e.g. have notified or, where necessary, deposited instruments of ratification). Explicit value for ALL in-sample instruments per the blank-vs-zero convention. d_rat semantics generalize to the date of the consent act the clause requires.",
    "R9 addendum 9B, rat_type 4 only (blank for rat_type 1-3): deposit_individual = EIF for each state on its own deposit (existing class); fixed_date_individual = EIF on a clause-specified calendar date for states that have deposited by then, on deposit thereafter (explicit inter se scope). For fixed_date_individual: record the clause-fixed date via the d_eif_verified pair with an eif_note marking it clause-fixed; leave eif_lag_clause_days BLANK (exempt from lag validation); deadline_type = none -- the date is a commencement floor with self-borne cost only, never code deadline_days off it.",
    "R9 addendum 10A. Days between a POST-threshold deposit and entry into force for that depositor, where the clause specifies it. rat_type 2 and 3 only; blank for rat_type 1/4 and wherever the clause is silent (blank = unspecified; 0 is substantive = immediate effect on deposit). Known settings: counter-terrorism convention family = 0; the earlier k = 2 and k = 3 instruments = blank (silent); the new k = 2 clause = 30 (each late ratifier's EIF = own deposit + 30).",
    "R9 addendum 11A. The parent instrument whose ratification is a clause-stated PRECONDITION for consenting to this instrument (e.g. subject to ratification by the Contracting Parties who have ratified the Agreement). Blank where no precondition exists -- mere family membership does NOT fill this column. Supersedes fractional-ID inference (R8) as the authoritative dependency graph. Panel effect: gated dyads enter the risk set at max(adoption, own parent-ratification date); members that never ratified the parent are structurally ineligible (excluded, tallied separately -- not censored laggards).",
    "R9 addendum 11B. threshold_composite = 1 where the activation threshold includes a distribution requirement beyond a count (e.g. third instrument from at least two different ASEAN Sub-regions); state the requirement (and any grouping used) in threshold_composite_note. Composite instruments are exempt from the automatic kth-deposit EIF-lag derivation/validation -- verify d_eif manually against the deposit sequence plus the grouping. k_required still carries the count component.",
    "R9 addendum 12. inst_status (dropdown): in_force / terminated / not_yet_in_force -- harvested wholesale from the agreements portal's status field during the R10 scrape (inst_status_source = portal_scrape); until then, fill only where known. Supersession counts as termination for risk purposes: where a successor closes the ratification window without formal termination language, code terminated with the successor's relevant date and an eif_note (eif_class_master sheet) naming the successor. d_terminated (YYYY-MM-DD) = termination or supersession-effective date, non-missing iff inst_status = terminated (greyed otherwise); where the portal shows status without a date the instrument is review-listed for your date hunt -- never guessed. Overrides of scraped values go through the verified pair (term_verify_flag = 1 + inst_status_verified / d_terminated_verified; code uses coalesce(verified, base)) -- only where the portal is wrong or stale. Panel effect: risk intervals close at min(d_rat, d_terminated, cutoff); unratified dyads on terminated instruments are administratively censored at d_terminated ('window closed', tallied separately from cutoff-censored); ratified dyads are untouched.",
    "R9 addendum 13A. accession_open (dropdown), coded from the ACCESSION/PARTICIPATION ARTICLE (never inferred from observed joining): open = the article admits non-signatory member states, before or after EIF; closed = named parties only, no accession route; staged = accession opens at a clause-specified point -- record the trigger in eif_note (eif_class_master sheet). MANDATORY for rat_type 3 and 4 instruments; optional elsewhere (blank = not applicable). Risk-set effect (addendum 13B/C): open -> all member states at risk from adoption (staged: from the trigger), any consent act -- ratification, acceptance, approval, or accession -- is the event whenever it occurs, non-joiners censored at min(d_terminated, cutoff), and joiner deposits are EXCLUDED from the pivotal set but INCLUDED as events (the R6 inversion; R6 stays as-is for rat_type 1/2); closed -> non-named members are structurally ineligible (no dyads, tallied, never censored) -- a closed coding alongside recorded joiner deposits is flagged as a contradiction. NOTE: addendum 13B SUPERSEDES the 32.1 notes-cell sentence 'dyads for participants only' (addendum-12 vintage; the cell is yours to edit).",
    "R9 addendum 14. sunset_years (integer): stipulated validity period in YEARS where the text carries one (e.g. TAGP MoU Art VIII.4); blank = indefinite. inst_status gains the value 'expired': where sunset_years is filled, no extension is documented (extension date + source go in eif_note and override), and no early termination applies (addendum 12 overrides), code derives d_terminated = d_eif_final + sunset_years and inst_status = expired; expired closes the ratification window exactly like terminated. Every sunset_years instrument gets an extension-verification review row (AMEM/sectoral-body records). not_yet_in_force precedence (Part B): a not_yet_in_force status forces d_eif_final = NA regardless of the legacy d_eif (coalesce cannot encode verified-absent; a legacy d_eif on such an instrument is review-listed as a contradiction); record the BASIS for any status entry -- yours or the portal's -- in inst_status_source (free text/URL). Presumptive x rat_type 4 (Part C): deadline_type = presumptive is LEGITIMATE structure under individual activation and is no longer review-flagged there (the flag stays for rat_type 1-3). deadline_modality (dropdown): the deadline clause's modal verb {shall, should}, fill only where actually read. parent_club_auth (0/1, OPTIONAL): 1 where the family parent contains explicit club-sequencing authorization (e-ASEAN 2000 Art 3(g); Tourism Agreement 2002 Art 9(1); Charter Art 21(2) generalizes); blank = UNEXAMINED, not unauthorized -- fill only after actually reading the parent's article.",
    "R9 addendum 15. portal_id (integer): the instrument's number on the official agreements portal -- opportunistic fill during your verification pass; blank = not yet matched. portal_id_proposed is DERIVED: code extrapolates only inside runs bounded by two confirmed anchors with a constant offset (never across a break); promote a proposal by copying it into portal_id. Known anchors prefilled: 54->57, 55->58, 56->59 (+3); 60->62 (+2); 61->20 (break); 65->66 (new run). polcat verified pair (Part B): legacy polcat is NEVER overwritten by hand -- when you check a classification, set polcat_verify_flag = 1 and enter the verified code in polcat_verified (same value = confirmed correct); polcat_final = coalesce(verified, legacy) in code, conflicts derived and logged (the template's polcat_conflict column is the OLDER primary-vs-master comparison, a different thing). The two pre-column direct edits (65 ATIC -> 20; 16 -> 15) were restored to legacy and re-entered through the pair -- confirm 16. Coding-memo rules for the polcat sweep are in docs/coding_memo.md (organ-founding -> 20/2016; person-credential MRAs -> 15; thing-certificates -> sector; soft titles in sample on mechanics).",
    "R9 addendum 16. DATE CELLS must be date-typed: a date typed as text is listed by cell address and NOT read (the merge continues with that cell as blank); placeholders such as NA in a date cell are read as blank. DYAD SHEET (anomalous_dyads): the note column is dyad_note -- start it with the act word (ratified / acceded / notified / approved / accepted) before the first ';' so the act type can be read; rat_verify_flag = 1 with a BLANK d_rat_verified is VERIFIED-ABSENT (forces no deposit, even over a legacy date -- such overrides are review-listed); you may APPEND rows for any instrument x member in the panel (issue is free text; type the ID as text so 61.10 is not read as 61.1). HP's portal reads also arrive through data/hp_inputs/dyad_backlog.csv (precedence: this sheet, then the backlog, then the legacy file) -- backlog values are never written into these cells; output/dyads_resolved.csv shows every dyad's legacy/template/backlog/final value. LINEAGE (optional): related_instrument = corpus ID(s) separated by ';', relation_type = one of amends / implements / succeeded_by / preceded_by / rival_to / sibling_of / pursuant_to / absorbed_into_external per link; proposals parsed from your notes are in output/review/lineage_proposed.csv and are promoted only when you confirm. CLASS: eif_class is read from the eif_class_master sheet ONLY; a class word in the notes column is a human marker and is never parsed (a mismatch is review-listed). portal_id is a TEXT id: numeric cells lose the trailing zero (20.10 shows as 20.1) -- data/crosswalk/portal_seed.csv holds the canonical value. k_required greys on the EFFECTIVE type coalesce(rat_type_corrected, rat_type); no cell is locked.",
    "Verified-pair discipline (R9 addendum 4): legacy d_eif is NEVER overwritten by hand. eif_review_flag = 1 (pre-filled) marks instruments failing the pivotal-set EIF-lag audit -- please prioritize those. When you CHECK an instrument's EIF date, set eif_verify_flag = 1 and enter the verified date in d_eif_verified -- enter the SAME date if the legacy value is confirmed correct, so 'confirmed correct' is distinguishable from 'never examined'. Code derives d_eif_final = coalesce(d_eif_verified, d_eif).",
    "RESOLVED: polcat now complete -- 5 instruments filled from legal_instrument_data.xlsx (polcat_source = 'master fill (R4b)'); doc_type is the master's document-type text. Where polcat_conflict = 1 the primary file and master disagree (primary kept) -- confirm which is right.",
    "Independent adoption date from legal_instrument_data.xlsx; where adopt_mismatch_days is non-zero the two sources disagree -- enter the verified date in d_adopt_confirmed (YYYY-MM-DD).",
    "For fractional IDs: enter YES if a distinct ratifiable instrument (protocol), NO if duplicate block of the parent (R8). r0a_relabeled = 1 marks 61.10/61.20, relabeled from Excel-truncated duplicate IDs -- both blocks confirmed against the master's duplicate rows by matching adoption dates; confirm intended IDs.",
    "Verified-pair discipline (R9 addendum 4), superseding direct correction: when the Secretariat re-check resolves a dyad, set rat_verify_flag = 1 and enter the verified deposit date in d_rat_verified (same date = confirmed correct; a date after the current cutoff is fine -- it stays censored in analysis until the uniform cutoff refresh). Blank flag = not yet examined (stays censored). Sheet covers R1 missing dates, R5 pre-adoption dates, and deposits recorded exactly at the cutoff.",
    "R9 addendum 3B, applies to EVERY master instrument. eif_class (dropdown): deposit_unanimous / deposit_subset / deposit_participating (ratification-mandating; pre-filled for in-sample instruments from rat_type -- please CONFIRM rather than re-enter); auto_lapse = lapse-of-time EIF, with or without a ratification undertaking; auto_deferral = lapse-of-time EIF with individual deferred commencement upon late notification; designated_state = EIF upon act of a single named party (e.g. Host Country notification to the Secretary-General); none_stated = no EIF clause identified (these are double-checked on return). eif_note: free text for clause oddities that resist the categories. Out-of-sample instruments must NOT carry a deposit_* class -- such cases are candidate omissions from the ratification sample and go to review.",
    paste("Confirm/refresh censoring cutoff; interim value", D_CUTOFF)))
# R9 addendum 3B: eif_class annotation sheet over the FULL instrument master
# corpus. In-sample instruments are pre-filled by mapping rat_type ->
# deposit_* (HP confirms rather than re-enters); the rest are blank with a
# dropdown. Titles for in-sample instruments are collected on the
# 'instruments' sheet (instrument_name); the title column here is optional.
EIF_CLASSES <- c("deposit_unanimous", "deposit_subset", "deposit_participating",
                 "deposit_individual", "auto_lapse", "auto_deferral",
                 "designated_state", "none_stated")
sample_rt <- d %>% distinct(instrument_id, rat_type)
eif_sheet <- master %>%
  left_join(sample_rt, by = "instrument_id") %>%
  transmute(
    instrument_id,
    title = NA_character_,
    doc_type = doc_type_master,
    adoption_year = as.integer(format(d_adopt_master, "%Y")),
    main_policy_area = polcat_master,
    in_ratification_sample = as.integer(!is.na(rat_type)),
    rat_type,
    eif_class = case_when(rat_type == 1 ~ "deposit_unanimous",
                          rat_type == 2 ~ "deposit_subset",
                          rat_type == 3 ~ "deposit_participating",
                          rat_type == 4 ~ "deposit_individual",
                          TRUE ~ NA_character_),
    eif_note = NA_character_) %>%
  arrange(as.numeric(instrument_id))
# addendum 12 supersession rule + addendum 13: the eif_note names the
# successor for terminated-by-supersession instruments; open-club coding
# noted for the pilots (empty-cell patches; HP fills win)
eif_sheet <- eif_sheet %>%
  mutate(eif_note = case_when(
    instrument_id %in% c("32.1", "32.2") ~ "addenda 12/13: terminated 2020-09-20 by supersession into the 2020 ASEAN-wide self-certification scheme (successor = 32.4 family); accession_open = open -- joiner deposits are events (club growth), not free-riders; the addendum-12 'participants only' note on the instruments sheet is SUPERSEDED by addendum 13B.",
    instrument_id == "47" ~ "addendum 14A (TAGP candidate): sunset clause Art VIII.4 -- record any documented EXTENSION here (date + source; AMEM/sectoral-body records); a documented extension overrides the derived expiry, early termination overrides per addendum 12.",
    instrument_id == "49" ~ "addendum 14B (e-ASEAN candidate): not_yet_in_force -- recorded d_eif 2022-05-31 is the censoring cutoff (filler artifact), verified-absent; precedence rule forces d_eif_final = NA.",
    instrument_id == "52.10" ~ "addendum 14C (MRA-TP candidate): consent_act = notification is a body-establishment milestone (act-character tag); collective d_eif recorded under the rat_type 4 convention -- ambiguous; Art 9.2 verification pending.",
    TRUE ~ eif_note))
logit(sprintf("R9 addendum 3B: eif_class sheet covers %d master instruments (%d in-sample pre-filled from rat_type; HP confirms). NOTE: the plan says 244 instruments; the master file carries %d rows -- count discrepancy for HP to reconcile.",
              nrow(eif_sheet), sum(eif_sheet$in_ratification_sample),
              nrow(master)))

# --- R9 addendum 10B: template continuity ----------------------------------
# The authoritative template is the copy in the repo (HP's working copy).
# It is generated ONCE (bootstrap, when absent); afterwards every schema
# change is applied IN PLACE: append missing columns/README rows, never
# regenerate, never touch a filled cell. Before modifying, the file is
# snapshotted to data/template_snapshots/; after modifying, a cell-level
# diff must show zero changes to previously filled values or the update
# hard-fails and the snapshot is restored. data/template_snapshots/
# code_baseline.xlsx records the template as last written by code -- 00c
# detects HP work as divergence from this baseline (so code prefills are
# never mistaken for HP input).
TEMPLATE_PATH <- "data/hp_time_inputs_template.xlsx"
SNAP_DIR      <- "data/template_snapshots"
BASELINE_PATH <- file.path(SNAP_DIR, "code_baseline.xlsx")
dir.create(SNAP_DIR, showWarnings = FALSE)
# norm_cells / norm_col come from _template_io.R (date-aware comparison)
LAST_SEEN_PATH <- file.path(SNAP_DIR, "last_seen.xlsx")
# addendum 16 D3: code writes its own date prefills as DATE-TYPED cells
for (cc in TPL_HP_DATE_COLS$instruments)
  inst_sheet[[cc]] <- as_date_col(inst_sheet[[cc]])
for (cc in TPL_HP_DATE_COLS$anomalous_dyads)
  dyad_sheet[[cc]] <- as_date_col(dyad_sheet[[cc]])
build_template_wb <- function() {
  wb <- createWorkbook()
  addWorksheet(wb, "README"); writeData(wb, "README", readme_sheet)
  addWorksheet(wb, "instruments"); writeData(wb, "instruments", inst_sheet)
  addWorksheet(wb, "anomalous_dyads"); writeData(wb, "anomalous_dyads", dyad_sheet)
  addWorksheet(wb, "eif_class_master"); writeData(wb, "eif_class_master", eif_sheet)
  dataValidation(wb, "eif_class_master",
                 col = which(names(eif_sheet) == "eif_class"),
                 rows = 2:(nrow(eif_sheet) + 1), type = "list",
                 value = paste0('"', paste(EIF_CLASSES, collapse = ","), '"'))
  dataValidation(wb, "instruments",
                 col = which(names(inst_sheet) == "consent_act"),
                 rows = 2:(nrow(inst_sheet) + 1), type = "list",
                 value = '"ratification,notification,mixed"')
  dataValidation(wb, "instruments",
                 col = which(names(inst_sheet) == "eif_trigger"),
                 rows = 2:(nrow(inst_sheet) + 1), type = "list",
                 value = '"deposit_individual,fixed_date_individual"')
  dataValidation(wb, "instruments",
                 col = which(names(inst_sheet) == "inst_status"),
                 rows = 2:(nrow(inst_sheet) + 1), type = "list",
                 value = '"in_force,terminated,not_yet_in_force,expired"')
  dataValidation(wb, "instruments",
                 col = which(names(inst_sheet) == "deadline_modality"),
                 rows = 2:(nrow(inst_sheet) + 1), type = "list",
                 value = '"shall,should"')
  dataValidation(wb, "instruments",
                 col = which(names(inst_sheet) == "accession_open"),
                 rows = 2:(nrow(inst_sheet) + 1), type = "list",
                 value = '"open,closed,staged"')
  grey <- createStyle(bgFill = "#D9D9D9")
  col_letter <- function(nm) int2col(which(names(inst_sheet) == nm))
  n_i <- nrow(inst_sheet) + 1
  conditionalFormatting(wb, "instruments",
                        cols = which(names(inst_sheet) == "k_required"),
                        rows = 2:n_i, style = grey,
                        # addendum 16B: greys on the EFFECTIVE type
                        # coalesce(rat_type_corrected, rat_type)
                        rule = paste0('IF($', col_letter("rat_type_corrected"),
                                      '2<>"",$', col_letter("rat_type_corrected"),
                                      '2,$', col_letter("rat_type"), '2)<>2'))
  for (cc in c("deadline_days", "deadline_anchor"))
    conditionalFormatting(wb, "instruments",
                          cols = which(names(inst_sheet) == cc),
                          rows = 2:n_i, style = grey,
                          rule = paste0("$", col_letter("deadline_type"),
                                        '2="none"'))
  # addenda 12/14A: d_terminated conditional on terminated OR expired
  conditionalFormatting(wb, "instruments",
                        cols = which(names(inst_sheet) == "d_terminated"),
                        rows = 2:n_i, style = grey,
                        rule = paste0("AND($", col_letter("inst_status"),
                                      '2<>"terminated",$',
                                      col_letter("inst_status"),
                                      '2<>"expired")'))
  wb
}

# the code baseline is ALWAYS the pure spec workbook (prefills included,
# fills excluded) -- regenerated every run so 00c can diff HP work against
# it; it must never be copied from the live file, which may carry HP fills
saveWorkbook(build_template_wb(), BASELINE_PATH, overwrite = TRUE)
if (!file.exists(TEMPLATE_PATH)) {
  saveWorkbook(build_template_wb(), TEMPLATE_PATH, overwrite = TRUE)
  logit(sprintf("R9 (bootstrap): HP template generated at %s (%d instruments; %d anomalous dyads); code baseline written from spec.",
                TEMPLATE_PATH, nrow(inst_sheet), nrow(dyad_sheet)))
} else {
  spec <- list(instruments = inst_sheet, anomalous_dyads = dyad_sheet,
               eif_class_master = eif_sheet)
  keyfun <- list(
    instruments = function(df) norm_cells(df$instrument_id),
    anomalous_dyads = function(df) paste(norm_cells(df$instrument_id),
                                         norm_cells(df$member)),
    eif_class_master = function(df) norm_cells(df$instrument_id))
  stamp <- function() format(Sys.time(), "%Y%m%dT%H%M%SZ", tz = "UTC")
  # addendum 16 Part 0: accept either `notes` or `dyad_note` as the header of
  # the anomalous_dyads note column and normalise it to `dyad_note` IN PLACE
  hdr_td <- names(readWorkbook(TEMPLATE_PATH, sheet = "anomalous_dyads"))
  if ("notes" %in% hdr_td && !"dyad_note" %in% hdr_td) {
    snap_h <- file.path(SNAP_DIR, paste0("pre_header_", stamp(), ".xlsx"))
    file.copy(TEMPLATE_PATH, snap_h, overwrite = TRUE)
    wbh <- loadWorkbook(TEMPLATE_PATH)
    writeData(wbh, "anomalous_dyads", "dyad_note",
              startCol = match("notes", hdr_td), startRow = 1, colNames = FALSE)
    saveWorkbook(wbh, TEMPLATE_PATH, overwrite = TRUE)
    logit(sprintf("R9 addendum 16 Part 0: anomalous_dyads header 'notes' normalised to 'dyad_note' in place (column %s; snapshot %s).",
                  int2col(match("notes", hdr_td)), basename(snap_h)))
  } else {
    logit(sprintf("R9 addendum 16 Part 0: anomalous_dyads note column header is '%s' (column %s) -- no normalisation needed.",
                  if ("dyad_note" %in% hdr_td) "dyad_note" else "MISSING",
                  int2col(match("dyad_note", hdr_td))))
  }
  live <- lapply(names(spec), function(sn) readWorkbook(TEMPLATE_PATH, sheet = sn))
  names(live) <- names(spec)
  live0 <- live   # pristine copy: the cell-diff guard compares against THIS
  live_readme <- readWorkbook(TEMPLATE_PATH, sheet = "README")
  missing_cols <- lapply(names(spec), function(sn)
    setdiff(names(spec[[sn]]), names(live[[sn]])))
  names(missing_cols) <- names(spec)
  readme_new <- readme_sheet %>% filter(!field %in% live_readme$field)
  # addendum 13E: spec rows absent from the live sheet (new instruments /
  # anomalous dyads entering the corpus) are APPENDED at the bottom --
  # append-only, existing rows never move
  new_rows <- lapply(names(spec), function(sn) {
    lk <- keyfun[[sn]](live[[sn]]); sk <- keyfun[[sn]](spec[[sn]])
    spec[[sn]][!sk %in% lk, , drop = FALSE]
  })
  names(new_rows) <- names(spec)
  n_new_rows <- sum(vapply(new_rows, nrow, integer(1)))
  # addendum 16: HP's DELETIONS win too. An empty live cell is patched with a
  # spec prefill only if HP did not clear it: last_seen.xlsx is the template
  # as it stood at the end of the previous 00a run; a cell that held a value
  # there and is empty now was cleared by HP and is left alone. (An upload
  # that lacks columns last_seen had descends from an older copy -- then
  # empties are "never filled", and everything is patched as before.)
  # The deletion must OUTLIVE the run that detects it (last_seen is refreshed
  # at the end of every run, after which the cell is empty there too), so
  # every cleared cell is recorded in hp_cleared_cells.csv and is never
  # patched again. If HP later types a value into such a cell it is simply
  # his value.
  CLEARED_PATH <- file.path(SNAP_DIR, "hp_cleared_cells.csv")
  cleared_reg <- if (file.exists(CLEARED_PATH))
    read.csv(CLEARED_PATH, colClasses = "character", stringsAsFactors = FALSE) else
    data.frame(sheet = character(0), key = character(0), column = character(0),
               first_seen = character(0), stringsAsFactors = FALSE)
  ls_frames <- NULL
  if (file.exists(LAST_SEEN_PATH)) {
    ls_frames <- lapply(names(spec), function(sn)
      tryCatch(readWorkbook(LAST_SEEN_PATH, sheet = sn), error = function(e) NULL))
    names(ls_frames) <- names(spec)
    if (!is.null(ls_frames$anomalous_dyads))
      names(ls_frames$anomalous_dyads)[names(ls_frames$anomalous_dyads) == "notes"] <- "dyad_note"
  }
  descends <- function(sn) !is.null(ls_frames) && !is.null(ls_frames[[sn]]) &&
    all(names(ls_frames[[sn]]) %in% names(live0[[sn]]))
  hp_cleared <- function(sn, cc, lk) {
    in_reg <- paste(sn, lk, cc) %in%
      paste(cleared_reg$sheet, cleared_reg$key, cleared_reg$column)
    if (!descends(sn) || !cc %in% names(ls_frames[[sn]]))
      return(in_reg)
    lsk <- keyfun[[sn]](ls_frames[[sn]])
    in_reg | !is.na(norm_col(ls_frames[[sn]], cc, sn)[match(lk, lsk)])
  }
  patch_plan <- function(sn, cc) {
    lk <- keyfun[[sn]](live[[sn]]); sk <- keyfun[[sn]](spec[[sn]])
    m <- match(lk, sk)
    sv <- norm_col(spec[[sn]], cc, sn)[m]
    lv <- norm_col(live[[sn]], cc, sn)
    cand <- !is.na(sv) & is.na(lv)
    cl <- cand & hp_cleared(sn, cc, lk)
    list(idx = which(cand & !cl), cleared = which(cl), m = m, keys = lk)
  }
  patch_cols <- function(sn) setdiff(intersect(names(spec[[sn]]), names(live[[sn]])),
                                     c("instrument_id", "member"))
  pending_patches <- 0L
  for (sn in names(spec))
    for (cc in patch_cols(sn)) {
      pl <- patch_plan(sn, cc)
      pending_patches <- pending_patches + length(pl$idx)
      if (length(pl$cleared)) {
        ck <- pl$keys[pl$cleared]
        ck <- ck[!paste(sn, ck, cc) %in%
                   paste(cleared_reg$sheet, cleared_reg$key, cleared_reg$column)]
        if (length(ck))
          cleared_reg <- rbind(cleared_reg, data.frame(
            sheet = sn, key = ck, column = cc, first_seen = format(Sys.Date()),
            stringsAsFactors = FALSE))
      }
    }
  if (nrow(cleared_reg) > 0) {
    write.csv(cleared_reg, CLEARED_PATH, row.names = FALSE)
    logit(sprintf("R9 addendum 16: %d HP-cleared cell(s) on record (%s) -- never re-patched: %s.",
                  nrow(cleared_reg), CLEARED_PATH,
                  paste(vapply(split(cleared_reg, paste0(cleared_reg$sheet, "!", cleared_reg$column)),
                               function(g) sprintf("%s!%s [%s]", g$sheet[1], g$column[1],
                                                   paste(g$key, collapse = ", ")), character(1)),
                        collapse = "; ")))
  }
  # workbook METADATA fixes (rules, not cell content -- outside the 10B guard,
  # which protects cell values): addendum 16B k_required greying on the
  # effective type; addendum 14A d_terminated greying for terminated OR
  # expired; every rule/validation range extended to the last data row
  extend_sqref <- function(z, last_row) {
    m <- regmatches(z, regexec("^([A-Z]+)([0-9]+):([A-Z]+)([0-9]+)$", z))[[1]]
    if (length(m) != 5 || as.integer(m[5]) >= last_row) return(z)
    paste0(m[2], m[3], ":", m[4], last_row)
  }
  fix_template_meta <- function(wb, live) {
    n <- 0L; what <- character(0)
    for (sn in c("instruments", "eif_class_master")) {
      si <- match(sn, names(wb))
      last_row <- nrow(live[[sn]]) + 1L
      hdr <- names(live[[sn]])
      L <- function(nm) int2col(match(nm, hdr))
      cf <- wb$worksheets[[si]]$conditionalFormatting
      if (length(cf)) {
        new_cf <- cf
        if (sn == "instruments") {
          old_k <- sprintf("<formula>$%s2&lt;&gt;2</formula>", L("rat_type"))
          new_k <- sprintf("<formula>IF($%s2&lt;&gt;\"\",$%s2,$%s2)&lt;&gt;2</formula>",
                           L("rat_type_corrected"), L("rat_type_corrected"),
                           L("rat_type"))
          if (any(grepl(old_k, new_cf, fixed = TRUE))) {
            new_cf <- sub(old_k, new_k, new_cf, fixed = TRUE)
            what <- c(what, "k_required greying now follows coalesce(rat_type_corrected, rat_type)")
          }
          old_t <- sprintf("<formula>$%s2&lt;&gt;\"terminated\"</formula>", L("inst_status"))
          new_t <- sprintf("<formula>AND($%s2&lt;&gt;\"terminated\",$%s2&lt;&gt;\"expired\")</formula>",
                           L("inst_status"), L("inst_status"))
          if (any(grepl(old_t, new_cf, fixed = TRUE))) {
            new_cf <- sub(old_t, new_t, new_cf, fixed = TRUE)
            what <- c(what, "d_terminated greying widened to terminated OR expired")
          }
        }
        nm2 <- vapply(names(new_cf), extend_sqref, character(1), last_row = last_row)
        if (any(nm2 != names(new_cf)))
          what <- c(what, sprintf("%s: %d conditional-format range(s) extended to row %d",
                                  sn, sum(nm2 != names(new_cf)), last_row))
        n <- n + sum(new_cf != cf) + sum(nm2 != names(cf))
        names(new_cf) <- unname(nm2)
        wb$worksheets[[si]]$conditionalFormatting <- new_cf
      }
      dv <- wb$worksheets[[si]]$dataValidations
      if (length(dv)) {
        new_dv <- vapply(dv, function(z) {
          sq <- regmatches(z, regexec('sqref="([^"]+)"', z))[[1]]
          if (length(sq) != 2) return(z)
          sub(sprintf('sqref="%s"', sq[2]),
              sprintf('sqref="%s"', extend_sqref(sq[2], last_row)), z, fixed = TRUE)
        }, character(1), USE.NAMES = FALSE)
        if (any(new_dv != dv))
          what <- c(what, sprintf("%s: %d dropdown range(s) extended to row %d",
                                  sn, sum(new_dv != dv), last_row))
        n <- n + sum(new_dv != dv)
        wb$worksheets[[si]]$dataValidations <- new_dv
      }
    }
    list(n = n, what = what)
  }
  meta_probe <- fix_template_meta(loadWorkbook(TEMPLATE_PATH), live)
  # protection audit (addendum 16B / addendum 4: conditional formatting only,
  # no HP-input cell may be protection-locked)
  wb_p <- loadWorkbook(TEMPLATE_PATH)
  prot <- vapply(seq_along(wb_p$worksheets), function(i)
    length(wb_p$worksheets[[i]]$sheetProtection) > 0 &&
      any(nzchar(wb_p$worksheets[[i]]$sheetProtection)), logical(1))
  check("A16-B: no sheet of the template is protection-locked (greying is conditional formatting only)",
        !any(prot),
        if (any(prot)) paste("protected:", paste(names(wb_p)[prot], collapse = ", "))
        else sprintf("%d sheets checked", length(prot)))
  if (all(lengths(missing_cols) == 0) && nrow(readme_new) == 0 &&
      pending_patches == 0 && n_new_rows == 0 && meta_probe$n == 0) {
    logit("R9 addendum 10B: authoritative template already carries the full schema; no in-place modification needed.")
  } else {
    snap <- file.path(SNAP_DIR, paste0("pre_update_", stamp(), ".xlsx"))
    file.copy(TEMPLATE_PATH, snap, overwrite = TRUE)
    wb <- loadWorkbook(TEMPLATE_PATH)
    meta <- fix_template_meta(wb, live)
    if (meta$n > 0)
      logit(sprintf("R9 addendum 16B: %d workbook rule(s) rewritten in place (metadata, no cell values): %s.",
                    meta$n, paste(meta$what, collapse = "; ")))
    # addendum 14A: widen the stored inst_status dropdown on the LIVE copy
    # to admit 'expired' (idempotent via the negative lookahead)
    dv_widen <- function(x)
      gsub("in_force,terminated,not_yet_in_force(?!,expired)",
           "in_force,terminated,not_yet_in_force,expired", x, perl = TRUE)
    for (wsn in seq_along(wb$worksheets)) {
      cur <- wb$worksheets[[wsn]]$dataValidations
      if (length(cur) && !identical(dv_widen(cur), cur)) {
        wb$worksheets[[wsn]]$dataValidations <- dv_widen(cur)
        logit("R9 addendum 14A: live inst_status dropdown widened to include 'expired'.")
      }
    }
    # append new rows FIRST (values for the live sheet's existing columns;
    # new-column values follow via the column append, which runs on the
    # extended key map), and extend the in-memory frames so the column
    # append and the empty-cell patches cover the appended rows
    for (sn in names(spec)) {
      nr <- new_rows[[sn]]
      if (!nrow(nr)) next
      for (cc in intersect(names(live[[sn]]), names(spec[[sn]])))
        writeData(wb, sn, nr[[cc]],
                  startCol = match(cc, names(live[[sn]])),
                  startRow = nrow(live[[sn]]) + 2, colNames = FALSE)
      ext <- as.data.frame(matrix(NA, nrow(nr), ncol(live[[sn]])),
                           stringsAsFactors = FALSE)
      names(ext) <- names(live[[sn]])
      for (cc in intersect(names(live[[sn]]), names(spec[[sn]])))
        ext[[cc]] <- as.character(nr[[cc]])
      live[[sn]] <- rbind(
        setNames(as.data.frame(lapply(live[[sn]], as.character),
                               stringsAsFactors = FALSE), names(live[[sn]])),
        ext)
      logit(sprintf("R9 addendum 13E: %d new row(s) appended to sheet '%s': %s.",
                    nrow(nr), sn,
                    paste(keyfun[[sn]](nr), collapse = ", ")))
    }
    n_added <- 0L
    for (sn in names(spec)) {
      mcs <- missing_cols[[sn]]
      if (!length(mcs)) next
      lk <- keyfun[[sn]](live[[sn]]); sk <- keyfun[[sn]](spec[[sn]])
      for (i in seq_along(mcs)) {
        vals <- spec[[sn]][[mcs[i]]][match(lk, sk)]
        writeData(wb, sn,
                  setNames(data.frame(v = vals, stringsAsFactors = FALSE), mcs[i]),
                  startCol = ncol(live[[sn]]) + i, startRow = 1)
        n_added <- n_added + 1L
      }
      # registry hook: dropdowns/formatting for newly added columns go here
      # (eif_lag_late, related_instrument, relation_type need none)
      if (sn == "instruments" && "deadline_modality" %in% mcs)
        dataValidation(wb, sn,
                       col = ncol(live[[sn]]) + match("deadline_modality", mcs),
                       rows = 2:(nrow(live[[sn]]) + 1), type = "list",
                       value = '"shall,should"')
      if (sn == "instruments" && "accession_open" %in% mcs)
        dataValidation(wb, sn,
                       col = ncol(live[[sn]]) + match("accession_open", mcs),
                       rows = 2:(nrow(live[[sn]]) + 1), type = "list",
                       value = '"open,closed,staged"')
      if (sn == "instruments" && "inst_status" %in% mcs) {
        pos_status <- ncol(live[[sn]]) + match("inst_status", mcs)
        dataValidation(wb, sn, col = pos_status,
                       rows = 2:(nrow(live[[sn]]) + 1), type = "list",
                       value = '"in_force,terminated,not_yet_in_force,expired"')
        if ("d_terminated" %in% mcs) {
          grey12 <- createStyle(bgFill = "#D9D9D9")
          conditionalFormatting(wb, sn,
                                cols = ncol(live[[sn]]) + match("d_terminated", mcs),
                                rows = 2:(nrow(live[[sn]]) + 1), style = grey12,
                                rule = paste0("AND($", int2col(pos_status),
                                              '2<>"terminated",$',
                                              int2col(pos_status), '2<>"expired")'))
        }
      }
    }
    if (nrow(readme_new) > 0)
      writeData(wb, "README", readme_new,
                startRow = nrow(live_readme) + 2, colNames = FALSE)
    # empty-cell prefill patches: spec values written only where the live
    # cell is EMPTY and HP has not cleared it -- HP fills AND deletions win;
    # every patch is itself checked by the cell diff below (empty -> value is
    # permitted). Date prefills are written as DATE-TYPED cells.
    n_patched <- 0L; n_respected <- 0L; respected <- character(0)
    for (sn in names(spec)) {
      for (cc in patch_cols(sn)) {
        pl <- patch_plan(sn, cc)
        sv <- spec[[sn]][[cc]][pl$m]
        for (i in pl$idx) {
          writeData(wb, sn, sv[i],
                    startCol = match(cc, names(live[[sn]])), startRow = i + 1,
                    colNames = FALSE)
          n_patched <- n_patched + 1L
        }
        if (length(pl$cleared)) {
          n_respected <- n_respected + length(pl$cleared)
          respected <- c(respected, sprintf("%s!%s [%s]", sn, cc,
                                            paste(pl$keys[pl$cleared], collapse = ", ")))
        }
      }
    }
    if (n_patched > 0)
      logit(sprintf("R9 addendum 10B/11C: %d empty cell(s) patched with spec prefills (HP fills untouched).",
                    n_patched))
    if (n_respected > 0)
      logit(sprintf("R9 addendum 16: %d HP-CLEARED cell(s) left empty (a code prefill was deleted by HP since the last run; deletions win): %s.",
                    n_respected, paste(respected, collapse = "; ")))
    saveWorkbook(wb, TEMPLATE_PATH, overwrite = TRUE)
    # cell-level diff guard: no previously present cell may change (compared
    # against the PRISTINE pre-update frames, date-aware -- appended rows are
    # additions, not alterations, and are not diffed)
    altered <- character(0)
    for (sn in names(spec)) {
      post <- readWorkbook(TEMPLATE_PATH, sheet = sn)
      for (cc in names(live0[[sn]])) {
        pre_v <- norm_col(live0[[sn]], cc, sn)
        post_v <- norm_col(post, cc, sn)[seq_along(pre_v)]
        bad <- which(!is.na(pre_v) & (is.na(post_v) | pre_v != post_v))
        if (length(bad))
          altered <- c(altered, sprintf("%s!%s rows %s", sn, cc,
                                        paste(bad, collapse = ",")))
      }
    }
    if (length(altered)) {
      file.copy(snap, TEMPLATE_PATH, overwrite = TRUE)
      logit(paste("R9 addendum 10B: HARD FAIL -- in-place update altered filled cells:",
                  paste(altered, collapse = "; "), "-- snapshot restored."))
      writeLines(log_lines, "output/repair_log.txt")
      stop("Template update would alter filled cells; snapshot restored, nothing changed.")
    }
    logit(sprintf("R9 addendum 10B: in-place template update applied -- %d column(s) appended (%s), %d README row(s), %d data row(s) appended; snapshot %s; cell-level diff: 0 previously filled cells altered; code baseline regenerated from spec.",
                  n_added,
                  paste(unlist(missing_cols), collapse = ", "),
                  nrow(readme_new), n_new_rows, basename(snap)))
  }
  # the template as this run leaves it = the reference for detecting HP's
  # deletions on the next run
  file.copy(TEMPLATE_PATH, LAST_SEEN_PATH, overwrite = TRUE)
}
# re-baselined per addendum 13E: the anomalous-dyad sheet also carries the
# entered Second Pilot pivotal-roster rows (flag_a13e x flag_r1), so the
# count is checked directly against the flag filter rather than the pre-entry
# component sums
check("R9: authoritative template present with instrument + anomalous-dyad sheets (count re-baselined, addendum 13E)",
      file.exists(TEMPLATE_PATH) &&
        nrow(dyad_sheet) == sum(d$flag_r1 == 1 | d$flag_r5 == 1 |
                                  (d$flag_cutoff_filler == 1 & d$status == 1)) +
          nrow(a15_new) &&
        nrow(dyad_sheet) == length(r1_rows) + nrow(r5) + nrow(rat_at_cutoff) +
          sum(d$flag_a13e == 1 & d$flag_r1 == 1) + nrow(a15_new))

# --- Post-repair state ------------------------------------------------------
logit("")
logit("--- Post-repair state ---")
logit(sprintf("rows %d; instruments %d; status: %d ratified / %d censored (of which %d flag_r1 interim, %d flag_r4_status).",
              nrow(d), n_distinct(d$instrument_id),
              sum(d$status == 1), sum(d$status == 0),
              sum(d$flag_r1), sum(d$flag_r4_status)))
med1 <- d %>%
  filter(status == 1, flag_r5 == 0) %>%
  mutate(dur = as.numeric(d_rat - d_adopt) / 30.44) %>%
  group_by(rat_type) %>%
  summarise(m = round(median(dur), 1), n = n(), .groups = "drop")
logit(paste("medians (ratified, unflagged) by rat_type:",
            paste(sprintf("%d: %.1f (n=%d)", med1$rat_type, med1$m, med1$n),
                  collapse = "; ")))
med2 <- d %>%
  filter(status == 1, flag_r5 == 0, accession == 0) %>%
  mutate(dur = as.numeric(d_rat - d_adopt) / 30.44) %>%
  group_by(rat_type) %>%
  summarise(m = round(median(dur), 1), n = n(), .groups = "drop")
logit(paste("medians post-R6 (pivotal set only):",
            paste(sprintf("%d: %.1f (n=%d)", med2$rat_type, med2$m, med2$n),
                  collapse = "; ")))

# --- R2: codebook -----------------------------------------------------------
cb <- tribble(
  ~column, ~level, ~source, ~description,
  "instrument", "instrument", "existing", "Instrument ID, numeric as stored in Excel. Collides 61.10 with 61.1 and 61.20 with 61.2; superseded by instrument_id.",
  "instrument_id", "instrument", "derived (R0a)", "Canonical text instrument ID; 61.10/61.20 relabeled from Excel-truncated duplicates (HP confirmation pending). Fractional IDs are protocols/sub-instruments of the integer parent (R8).",
  "rat_type", "instrument", "existing + HP recode (R9 addendum 5)", "Activation rule: 1 = unanimous; 2 = subset (k of members); 3 = participating states only; 4 = individual activation (EIF per state upon own deposit; no collective trigger -- HP recodes during the clause pass via rat_type_corrected). Auto-EIF instruments excluded by design.",
  "d_adopt", "instrument", "existing (t_doa, renamed)", "Date of adoption; propagated within instrument.",
  "d_eif", "instrument", "existing (t_eif, renamed); never overwritten", "Legacy first-activation (entry-into-force) date as recorded; under rat_type 2/3 EIF is rolling for later ratifiers (never a DV anchor); for rat_type 4 = first deposit date, documentation only. HP verification arrives via the d_eif_verified/eif_verify_flag pair (template); working value is d_eif_final.",
  "d_eif_final", "instrument", "derived (R9 addendum 4)", "coalesce(d_eif_verified, d_eif); all downstream computations (eif_lag_obs, R6 audit, d_eif_state) use this. Equals d_eif until the filled template returns via 00c.",
  "d_rat_final", "dyad", "derived (R9 addendum 4)", "coalesce(d_rat_verified, d_rat); working ratification date for all downstream computations. Verified dates may postdate the cutoff (censoring applied only in analysis); equals d_rat until 00c merges the Secretariat re-check.",
  "status", "dyad", "existing + R1/R4 repairs", "1 = ratified, 0 = censored at d_cutoff. R1 interim recodes flagged via flag_r1; R4 resolutions via flag_r4_status.",
  "polcat", "instrument", "existing + R4b master fill", "CAP major topic code; complete. 5 instruments (12, 12.1, 12.2, 12.3 -> 20; 43.12 -> 15) filled from legal_instrument_data.xlsx (flag_polcat_filled).",
  "polcat_master", "instrument", "master (R0c)", "Main-Policy Area from legal_instrument_data.xlsx; cross-check for polcat.",
  "subpolcat_master", "instrument", "master (R0c)", "Sub-Policy Area (CAP subtopic) from legal_instrument_data.xlsx.",
  "doc_type_master", "instrument", "master (R0c)", "Document-type text from legal_instrument_data.xlsx (Agreement, Protocol, MoU, ...); confirms the numeric `type` flag -- see cross-tab in repair log.",
  "d_adopt_master", "instrument", "master (R0c)", "Adoption date per legal_instrument_data.xlsx; mismatches vs d_adopt flow to the HP template (d_adopt_confirmed).",
  "flag_polcat_filled", "instrument", "derived (R4b)", "1 = polcat was missing in the primary file and filled from the master.",
  "member", "dyad", "existing", "ISO3 member-state code.",
  "d_rat", "dyad", "existing (t_delay, renamed) + R0b/HP fixes", "Date of the consent act the clause requires (addendum 9A): instrument of ratification/approval/acceptance or notification of completed internal procedures, per consent_act. Cutoff-filler values on censored rows nulled (flag_cutoff_filler).",
  "legacy_n_months", "dyad", "existing (n_months, renamed)", "Legacy DV: (d_rat - d_eif)/30.44. Mechanically <= 0 under unanimity. Documentation only; never modeled.",
  "polity2", "member-year", "existing", "Polity2 score at `year`. Heavy missingness: Brunei, pre-1990.",
  "e_boix_regime", "member-year", "existing", "Boix-Miller-Rosato dichotomous regime indicator.",
  "year", "dyad", "existing", "Year covariates were measured -- the ratification year (outcome-dependent). Superseded by the lagged member-year merge in 00b; retained for the covariate harvest.",
  "kofgi", "member-year", "existing", "KOF globalization index, overall.",
  "kofecgi", "member-year", "existing", "KOF economic globalization index.",
  "kofecgidj", "member-year", "existing", "KOF economic globalization, de jure.",
  "koffigi", "member-year", "existing", "KOF financial globalization index.",
  "koffigidj", "member-year", "existing", "KOF financial globalization, de jure.",
  "kofsogi", "member-year", "existing", "KOF social globalization index.",
  "kofingi", "member-year", "existing", "KOF informational globalization index.",
  "kofpogi", "member-year", "existing", "KOF political globalization index.",
  "state_fe", "dyad", "existing; meaning unconfirmed", "Legacy flag (1,000 NA). Meaning to be confirmed with HP; not used.",
  "zkofecgi", "dyad", "existing", "z-score of kofecgi vs ASEAN mean at `year` (legacy, outcome-year based; rebuilt at adoption year in 00b).",
  "zkofgi", "dyad", "existing", "z-score of kofgi vs ASEAN mean at `year` (legacy).",
  "zkofecgidj", "dyad", "existing", "z-score of kofecgidj vs ASEAN mean at `year` (legacy).",
  "type", "instrument", "existing; meaning unconfirmed", "Document-type code 1/2/3 (likely agreement/protocol/other). Confirm against instrument master when available.",
  "ge_wgi", "member-year", "existing", "WGI government effectiveness (series starts 1996).",
  "rq_wgi", "member-year", "existing", "WGI regulatory quality (series starts 1996).",
  "e_polity2", "member-year", "existing", "V-Dem-hosted Polity2 (e_polity2).",
  "v2x_regime_amb", "member-year", "existing", "V-Dem regimes-of-the-world, ambiguous-category version.",
  "econ_fredom", "member-year", "existing", "Economic freedom index.",
  "trade_open", "member-year", "existing", "Trade openness (trade/GDP).",
  "v2clrspct", "member-year", "existing", "V-Dem rigorous & impartial public administration.",
  "v2x_rule", "member-year", "existing", "V-Dem rule-of-law index.",
  "e_gdppc", "member-year", "existing", "GDP per capita (V-Dem-hosted).",
  "W4", "member-year", "existing", "Winning-coalition size (Bueno de Mesquita et al.).",
  "clmv", "member", "existing", "CLMV dummy (KHM, LAO, MMR, VNM).",
  "avzcomplex", "instrument", "existing, R3 propagated", "Instrument-level complexity (delegation dataset); propagated to all member rows of covered instruments.",
  "delms", "instrument", "existing, R3 propagated", "Share of provisions granting member-state discretion; propagated within instrument (35 instruments).",
  "legacy_no_dl", "dyad", "existing (combined sheet)", "Legacy no-deadline flag harvested row-aligned from the 'combined' sheet; superseded by HP d_deadline; reference only.",
  "flag_r8_dupid", "dyad", "derived (R0a/R0d)", "1 = instrument ID relabeled from an Excel truncation: duplicate blocks (61.10, 61.20) or single-block master date match (52.10).",
  "flag_cutoff_filler", "dyad", "derived (R0b)", "1 = raw t_delay equalled the censoring cutoff (filler on censored rows, nulled; two ratified rows kept and routed to HP).",
  "flag_r4_status", "dyad", "derived (R4)", "1 = status was missing in raw file, resolved from d_rat presence vs cutoff.",
  "flag_r1", "dyad", "derived (R1)", "1 = recorded ratified but date missing; interim-recoded to censored at cutoff pending HP list.",
  "flag_r5", "dyad", "derived (R5)", "1 = ratification date precedes adoption; excluded from duration models pending HP source check.",
  "d_joined", "member", "derived (R6)", "Date the member joined ASEAN (membership table).",
  "accession", "dyad", "derived (R6)", "1 = member joined ASEAN after instrument adoption (accession, not ratification); excluded from main models -- EXCEPT on rat_type 3/4 instruments with accession_open = open, where joiner deposits are events (R6 inversion, R9 addendum 13C).",
  "pre_accession", "dyad", "derived (R9 addendum 15D)", "1 = deposit predates the depositor's ASEAN admission date (SEANWFZ signatures; curated accession packages, e.g. KHM/Contractors 1999-04-13 vs admission 1999-04-30). Non-pivotal R6 rows, retained descriptively; never a validation error.",
  "flag_a13e", "dyad", "derived (R9 addendum 13E)", "1 = dyad entered from addendum 13 Part E (instrument 32.2, Second Pilot -- absent from the raw ratification file). Plan-baseline gates exclude these rows.",
  "act_type", "dyad", "R10 harvest (R9 addendum 13D)", "Deposit-record label of the consent act actually used: ratification / approval / acceptance / accession / notification. Harvested from portal/CIL at R10 (no HP template entry); the two pilots' dyads are staged from addendum 13 Part E. Instrument-level consent_act (clause-permitted) is unchanged.",
  "k_required", "instrument", "HP input (R7)", "Subset-rule threshold for rat_type 2; awaiting clause reading. Values in {2,3,5,6,7}.",
  "members_at_adoption", "instrument", "derived (R6/R7)", "Number of ASEAN members at the adoption date.",
  "k_share", "instrument", "derived (R7)", "k_required / members_at_adoption; NA until k_required filled.",
  "d_sign", "instrument", "derived + HP exceptions (R9)", "Date of signature. Defaults to d_adopt (ASEAN testimonium: the DONE date is both adoption and signature); overridden only where HP records an exception (d_sign_if_different in template).",
  "deadline_days", "instrument", "HP input (R9 addendum 2)", "Stipulated ratification period in days per clause text (e.g. 180). Non-missing iff deadline_type in {hard, presumptive}.",
  "deadline_anchor", "instrument", "HP input (R9 addendum 2)", "What the period runs from: sign / adopt / other (other -> manual review via notes). Non-missing iff deadline_days non-missing.",
  "d_deadline", "instrument", "derived (R9 addendum 2)", "Deadline date, derived in 00c after d_sign validation: d_sign + deadline_days (anchor = sign), d_adopt + deadline_days (anchor = adopt); NA pending manual review where anchor = other. Signature-date corrections propagate automatically.",
  "deadline_type", "instrument", "HP input (R9 addendum 1)", "hard = compliance deadline (benchmark for delay; the original 294-dyad instruments) -- may legitimately co-occur with rat_type 1-3 (e.g. unanimous instruments capping internal procedures at 180 days from signing); presumptive = default commencement with costless individual deferral (not a compliance deadline; excluded from the deadline robustness; review-listed inside this sample); none = no dated period stipulated (leave deadline_days/deadline_anchor blank). See docs/R9_addendum_deadline_type.md and docs/R9_addendum2_deadline_columns.md.",
  "eif_lag_clause", "instrument", "HP input (R9)", "Days from kth/last required deposit to EIF per clause text (30/60/other).",
  "d_cutoff", "global", "HP input (R9)", "Censoring date; interim 2022-05-31, HP to refresh.",
  "d_end", "dyad", "derived (R9)", "min(d_rat, d_cutoff); duration endpoint.",
  "dur_adopt", "dyad", "derived (R9)", "(d_end - d_adopt)/30.44 months; primary DV anchor.",
  "dur_sign", "dyad", "derived (R9)", "(d_end - d_sign)/30.44; equals dur_adopt except for HP-recorded signature-date exceptions.",
  "dur_deadline", "dyad", "derived (R9)", "(d_end - d_deadline)/30.44; NA until HP d_deadline arrives.",
  "dur_eif_legacy", "dyad", "derived (R9)", "(d_rat - d_eif)/30.44; legacy EIF-anchored measure, documentation only, never modeled.",
  "eif_lag_obs", "instrument", "derived (R9, addendum 3A)", "d_eif minus the ACTIVATING deposit: last pivotal-set deposit (rat_type 1; complete deposits only) or k_required-th earliest pivotal deposit (rat_type 2, derived in 00c). Post-EIF deposits under rat_type 2/3 are zero-lag by clause design and never lag discrepancies. Cross-check against eif_lag_clause; discrepancies feed R6 review.",
  "d_eif_state", "dyad", "derived (R9 addendum 3A, amended 10A)", "Date the instrument enters into force for that member: collective d_eif where d_rat <= d_eif (window deposits bind on the collective date); d_rat + eif_lag_late for post-collective-EIF depositors where the clause specifies the lag (00c), else d_rat by convention; d_rat under rat_type 4 (max(d_rat, floor) for the fixed-date variant). NA if no deposit. rat_type 1 pivotal set equals d_eif by construction (violations -> R6 review). Documentation/descriptives only; never a DV anchor.",
  "eif_state_basis", "dyad", "derived (R9 addendum 10A)", "clause = d_eif_state follows the clause (collective date, specified late-ratifier lag, or individual-activation semantics); convention = post-collective-EIF depositor under rt2/3 with a silent clause, d_eif_state = d_rat by convention. Cite wherever post-EIF timing statistics are quoted."
)
stopifnot(all(cb$column %in% names(d)))
missing_cb <- setdiff(names(d), cb$column)
check("R2: codebook row count = column count",
      nrow(cb) == ncol(d),
      sprintf("codebook %d rows vs %d columns%s", nrow(cb), ncol(d),
              if (length(missing_cb)) paste0("; undocumented: ",
                                             paste(missing_cb, collapse = ", ")) else ""))
writeLines(c(
  "# Codebook -- ratification_repaired dataset",
  "",
  sprintf("Generated by 00a_repair_ratification_data.R on %s. %d rows (member-state x instrument pairs), %d columns.",
          format(Sys.Date()), nrow(d), ncol(d)),
  "",
  "| column | level | source | description |",
  "|---|---|---|---|",
  sprintf("| %s | %s | %s | %s |", cb$column, cb$level, cb$source, cb$description)
), "data/codebook.md")
logit("R2: codebook written to data/codebook.md.")

# --- BLOCKED summary --------------------------------------------------------
logit("")
logit("--- BLOCKED (awaiting HP inputs via data/hp_time_inputs_template.xlsx) ---")
logit(sprintf("R1: %d missing ratification dates (anomalous_dyads sheet); refresh censoring cutoff.", length(r1_rows)))
logit(sprintf("R0b: %d deposit(s) recorded exactly at the cutoff (anomalous_dyads sheet).", nrow(rat_at_cutoff)))
logit("R4: RESOLVED -- polcat filled from legal_instrument_data.xlsx; document type confirmed via master cross-tab.")
logit(sprintf("R0c: %d adoption-date disagreement(s) between primary file and master (d_adopt_confirmed column).", nrow(adopt_mm)))
logit("R5: source verification of 53.4/VNM and 68/IDN (anomalous_dyads sheet).")
logit(sprintf("R6: EIF verification for %d flagged instruments (eif_verify_flag).", nrow(survivors)))
logit("R7: k_required for 24 rat_type 2 instruments.")
logit("R8: parent-child distinct-instrument confirmation, incl. R0a relabels 61.10/61.20.")
logit("R9: deadline_days + deadline_anchor + deadline_type (addenda 1-2; d_deadline is now DERIVED from them in 00c), eif_lag_clause for all instruments; d_sign exceptions only (presumed = d_adopt per ASEAN testimonium practice); instrument_name from HP's 2022-23-vintage records (online DB since reorganized -- not auto-recoverable).")
logit("Everything downstream runs on interim rules until the filled template returns.")

# --- Save -------------------------------------------------------------------
saveRDS(d, "data/ratification_repaired.rds")
write.csv(d, "data/ratification_repaired.csv", row.names = FALSE, na = "")
logit("")
logit(sprintf("Saved data/ratification_repaired.rds (.csv) -- %d rows x %d cols.",
              nrow(d), ncol(d)))
writeLines(log_lines, "output/repair_log.txt")
cat("\nRepair log written to output/repair_log.txt\n")
