# =============================================================================
# 00c_merge_hp_inputs.R
# Ingest the FILLED HP template and assemble the complete dataset.
#
# Run this after HP returns data/hp_time_inputs_template.xlsx with inputs
# filled in (the script is safe to run on a blank template: it reports what
# is still missing and applies nothing). It merges the HP inputs into the
# repaired dyad file, re-derives every downstream column, and runs the
# R9 consistency validation from the plan. HARD consistency failures
# (ordering rules, deadline_type vocabulary/iff) block the save -- the
# final dataset is only written when they all pass, because 00b consumes
# it automatically. Completeness items (k, names, deadline_type coverage)
# are logged as OUTSTANDING and never block, so the template can return
# in instalments. Review items are persisted to output/hp_review_list.csv.
# After a clean run, re-run 00b_construct_panel.R and the analysis
# scripts 01-04 to rebuild everything on the completed data.
#
# HP inputs applied (instruments sheet):
#   instrument_name        -> carried into the dataset
#   d_sign_if_different    -> overrides d_sign (default d_adopt); flag_sign_diff
#   deadline_days/anchor   -> R9 addendum 2: d_deadline is DERIVED here as
#                             d_sign + days (anchor = sign) or d_adopt + days
#                             (anchor = adopt), only after d_sign passes its
#                             consistency check so signature corrections
#                             propagate; anchor = other -> manual review
#   deadline_type          -> hard / presumptive / none (R9 addendum 1); the
#                             deadline-subset robustness uses hard only
#   eif_lag_clause_days    -> eif_lag_clause; cross-checked vs eif_lag_obs
#   k_required             -> k_required (rat_type 2); k_share recomputed
#   n_signatories/signatory_defined -> addendum 6: signature-block count and
#                             signature-defined-activating-set marker; the
#                             pivotal set for eif_lag_obs and the EIF checks
#                             becomes the signatory list (activating deposit =
#                             n_signatories-th); k_share denominator switches
#                             to n_signatories where signatory-defined
#   external_pivots/n_external -> addendum 7: pool includes non-ASEAN states;
#                             activating_set_n = full pool, asean_share
#                             derived; exempt from EIF-lag cross-checks
#                             (ASEAN-side gap reported informationally);
#                             phantom accession dyads on pool-defined
#                             instruments -> review
#   rat_type_corrected     -> addendum 5: activation-rule recodes (rat_type 4
#                             = individual activation); original in rat_type_orig
#   eif_verify_flag/d_eif_verified -> addendum 4 verified pair: legacy d_eif
#                             preserved as d_eif_orig; working d_eif =
#                             d_eif_final = coalesce(verified, legacy)
#   d_adopt_confirmed      -> overrides d_adopt where file vs master disagreed
#   fractional_confirm_distinct -> logged; 'NO' rows listed for manual removal
# HP inputs applied (anomalous_dyads sheet):
#   rat_verify_flag/d_rat_verified -> addendum 4 verified pair superseding
#                             direct correction: d_rat_orig preserved; working
#                             d_rat = d_rat_final; flag 1 + blank date =
#                             examined, still no deposit (stays censored);
#                             verified dates beyond the cutoff recorded but
#                             censored until a uniform cutoff refresh
#
# Output: data/ratification_final.rds / .csv, output/hp_merge_log.txt
# =============================================================================

suppressMessages({
  library(readxl)
  library(dplyr)
  library(lubridate)
})
source("_template_io.R")   # typed template reads + date-aware normalisation

TEMPLATE <- "data/hp_time_inputs_template.xlsx"
EIF_TOL  <- 60
EIF_CLASSES <- c("deposit_unanimous", "deposit_subset", "deposit_participating",
                 "deposit_individual", "auto_lapse", "auto_deferral",
                 "designated_state", "none_stated")
DEPOSIT_MAP <- c(`1` = "deposit_unanimous", `2` = "deposit_subset",
                 `3` = "deposit_participating", `4` = "deposit_individual")

log_lines <- character(0)
logit <- function(...) {
  msg <- paste0(...)
  log_lines <<- c(log_lines, msg)
  cat(msg, "\n")
}
# hard = consistency rule: any failure blocks the save of the final dataset
# (00b auto-consumes it, so an inconsistent merge must never be written).
# soft (hard = FALSE) = completeness item: logged as OUTSTANDING, never blocks
# (the template may come back in instalments).
hard_fails <- character(0)
gate_log <- list()
vcheck <- function(label, pass, detail = "", hard = FALSE) {
  status <- if (pass) "PASS" else if (hard) "FAIL" else "OUTSTANDING"
  logit(sprintf("[%s] %s%s", status, label,
                if (nzchar(detail)) paste0(" -- ", detail) else ""))
  if (!pass && hard) hard_fails <<- c(hard_fails, label)
  # every check is kept for the instalment report (addendum 16K-1)
  gate_log[[length(gate_log) + 1]] <<- data.frame(
    check = label, kind = if (hard) "hard gate" else "soft check", status = status,
    detail = detail, stringsAsFactors = FALSE)
  invisible(pass)
}
# template dates may come back as Excel date cells (Date/POSIXct), Excel
# serial numbers, or text YYYY-MM-DD. NB: never call as.Date(<numeric>,
# format=) -- as.Date.numeric swallows `format` and applies the 1970 epoch.
as_date_flex <- function(x) {
  if (inherits(x, "Date")) return(x)
  if (inherits(x, "POSIXt")) return(as.Date(x))
  if (is.numeric(x)) return(as.Date(x, origin = "1899-12-30"))
  xt <- trimws(as.character(x))
  suppressWarnings(dplyr::coalesce(
    as.Date(xt, format = "%Y-%m-%d"),
    as.Date(as.numeric(xt), origin = "1899-12-30")))
}

logit("==============================================================")
logit("HP input merge log -- 00c_merge_hp_inputs.R")
logit("==============================================================")

d <- readRDS("data/ratification_repaired.rds")
# R9 addendum 16 (Part D validator 3): everything is read as TEXT and
# converted explicitly; HP-input DATE cells are read by CELL TYPE through
# read_date_col() -- a text-typed date is listed by address and not read.
ti <- read_excel(TEMPLATE, sheet = "instruments", col_types = "text")
td <- read_excel(TEMPLATE, sheet = "anomalous_dyads", col_types = "text")
ti_cells <- read_sheet_cells(TEMPLATE, "instruments")
td_cells <- read_sheet_cells(TEMPLATE, "anomalous_dyads")
# addendum 16 Part 0: either `notes` or `dyad_note` is accepted as the header
# of the dyad note column (00a normalises the live header in place)
names(td)[names(td) == "notes"] <- "dyad_note"
names(td_cells)[names(td_cells) == "notes"] <- "dyad_note"
stopifnot(nrow(ti) == nrow(ti_cells), nrow(td) == nrow(td_cells))
date_issues <- NULL
rd <- function(cells, col, sheet, key) {
  r <- read_date_col(cells, col, sheet, key)
  date_issues <<- rbind(date_issues, r$issues)
  r$value
}
in_sample_ids <- unique(d$instrument_id)
# R9 addendum 3B sheet: in-sample rows arrive PRE-FILLED (rat_type mapping),
# so HP work on this sheet is detected via the out-of-sample rows
has_eif_sheet <- "eif_class_master" %in% excel_sheets(TEMPLATE)
te <- NULL
if (has_eif_sheet)
  te <- read_excel(TEMPLATE, sheet = "eif_class_master", col_types = "text") %>%
    mutate(instrument_id = as.character(instrument_id),
           eif_class = if_else(!is.na(eif_class) & trimws(as.character(eif_class)) != "",
                               tolower(trimws(eif_class)), NA_character_),
           eif_note = if_else(!is.na(eif_note) & trimws(as.character(eif_note)) != "",
                              trimws(eif_note), NA_character_))
stopifnot(all(c("instrument_id", "instrument_name", "d_sign_if_different",
                "deadline_days", "deadline_anchor", "deadline_type",
                "eif_lag_clause_days", "k_required", "n_signatories",
                "signatory_defined", "external_pivots", "n_external",
                "rat_type_corrected", "consent_act", "eif_trigger",
                "eif_lag_late", "parent_instrument", "threshold_composite",
                "threshold_composite_note",
                "accession_open",
                "sunset_years", "deadline_modality", "parent_club_auth",
                "portal_id", "portal_id_proposed", "polcat_verified",
                "polcat_verify_flag",
                "inst_status", "d_terminated", "inst_status_source",
                "term_verify_flag", "inst_status_verified",
                "d_terminated_verified",
                "eif_review_flag", "eif_verify_flag", "d_eif_verified",
                "d_adopt_confirmed",
                "related_instrument", "relation_type") %in% names(ti)))
stopifnot(all(c("rat_verify_flag", "d_rat_verified", "dyad_note") %in% names(td)))

filled <- function(x) !is.na(x) & trimws(as.character(x)) != ""
# R9 addendum 10B: HP work = divergence from the code-emitted baseline
# snapshot, so code prefills (12.x pool facts, instrument-23 note, eif_class
# rat_type mapping, ...) are never mistaken for HP input.
BASELINE_PATH <- "data/template_snapshots/code_baseline.xlsx"
bl_ti <- bl_td <- bl_te <- NULL
if (file.exists(BASELINE_PATH)) {
  bl_ti <- openxlsx::readWorkbook(BASELINE_PATH, sheet = "instruments")
  bl_td <- openxlsx::readWorkbook(BASELINE_PATH, sheet = "anomalous_dyads")
  bl_te <- tryCatch(openxlsx::readWorkbook(BASELINE_PATH, sheet = "eif_class_master"),
                    error = function(e) NULL)
} else {
  logit("WARNING: code baseline missing (data/template_snapshots/code_baseline.xlsx); falling back to any-filled-cell detection -- re-run 00a to establish the baseline.")
}
hp_n <- function(live_df, base_df, col, live_key, base_key,
                 sheet = "instruments") {
  lv <- norm_col(live_df, col, sheet)
  # placeholder strings in date cells ("NA") are not HP input
  if (col %in% TPL_DATE_COLS[[sheet]]) lv[tolower(lv) %in% DATE_PLACEHOLDERS] <- NA
  if (is.null(base_df) || !col %in% names(base_df)) return(sum(!is.na(lv)))
  bv <- norm_col(base_df, col, sheet)[match(live_key, base_key)]
  sum(!is.na(lv) & (is.na(bv) | lv != bv))
}
ti_key <- norm_cells(ti$instrument_id)
bl_ti_key <- if (!is.null(bl_ti)) norm_cells(bl_ti$instrument_id) else NULL
td_key <- paste(norm_cells(td$instrument_id), norm_cells(td$member))
bl_td_key <- if (!is.null(bl_td))
  paste(norm_cells(bl_td$instrument_id), norm_cells(bl_td$member)) else NULL
hti <- function(col) hp_n(ti, bl_ti, col, ti_key, bl_ti_key)
n_in <- c(name = hti("instrument_name"),
          sign = hti("d_sign_if_different"),
          dl_days = hti("deadline_days"),
          dl_anchor = hti("deadline_anchor"),
          dl_type = hti("deadline_type"),
          eiflag = hti("eif_lag_clause_days"),
          k = hti("k_required"),
          n_sig = hti("n_signatories"),
          ext = hti("external_pivots"),
          lag_late = hti("eif_lag_late"),
          parent = hti("parent_instrument"),
          composite = hti("threshold_composite"),
          acc_open = hti("accession_open"),
          sunset = hti("sunset_years"),
          portal = hti("portal_id"),
          polcatver = hti("polcat_verify_flag"),
          modality = hti("deadline_modality"),
          club_auth = hti("parent_club_auth"),
          status = hti("inst_status"),
          d_term = hti("d_terminated"),
          termver = hti("term_verify_flag"),
          eifver = hti("eif_verify_flag"),
          rt_corr = hti("rat_type_corrected"),
          consent = hti("consent_act"),
          eif_trig = hti("eif_trigger"),
          adoptc = hti("d_adopt_confirmed"),
          lineage = hti("related_instrument"),
          ratver = hp_n(td, bl_td, "rat_verify_flag", td_key, bl_td_key,
                        "anomalous_dyads"),
          dyad_note = hp_n(td, bl_td, "dyad_note", td_key, bl_td_key,
                           "anomalous_dyads"),
          eif_class_hp = if (is.null(te)) 0L else
            hp_n(te, bl_te, "eif_class",
                 norm_cells(te$instrument_id),
                 if (!is.null(bl_te)) norm_cells(bl_te$instrument_id) else NULL,
                 "eif_class_master"),
          eif_note_hp = if (is.null(te)) 0L else
            hp_n(te, bl_te, "eif_note",
                 norm_cells(te$instrument_id),
                 if (!is.null(bl_te)) norm_cells(bl_te$instrument_id) else NULL,
                 "eif_class_master"))
logit(paste("HP inputs beyond the code baseline:",
            paste(sprintf("%s=%d", names(n_in), n_in), collapse = ", ")))
if (sum(n_in) == 0)
  logit("No HP input beyond the code baseline -- nothing to merge; the checks below report the outstanding items.")

# --- instrument-level merges ------------------------------------------------
# portal numbers are TEXT ids ("20.10" is not "20.1"); HP's cells are numeric,
# so the trailing zero is already lost there -- normalise the float artefacts
# only (20.100000000000001 -> "20.1"); data/crosswalk/portal_seed.csv carries
# the canonical text id (checked below, never overwritten)
norm_portal <- function(x) {
  n <- suppressWarnings(as.numeric(x))
  out <- ifelse(is.na(n), NA_character_,
                sub("\\.?0+$", "", formatC(round(n, 2), format = "f", digits = 2)))
  out
}
ti_dates <- list(
  sign     = rd(ti_cells, "d_sign_if_different", "instruments", ti$instrument_id),
  term     = rd(ti_cells, "d_terminated", "instruments", ti$instrument_id),
  term_ver = rd(ti_cells, "d_terminated_verified", "instruments", ti$instrument_id),
  eif_ver  = rd(ti_cells, "d_eif_verified", "instruments", ti$instrument_id),
  adopt    = rd(ti_cells, "d_adopt_confirmed", "instruments", ti$instrument_id))
ti2 <- ti %>%
  transmute(instrument_id = as.character(instrument_id),
            # names pasted from the portal carry non-breaking spaces: the
            # working value uses plain spaces (the template cell is untouched)
            instrument_name = if_else(filled(instrument_name),
                                      trimws(gsub("[ \u00a0]+", " ", instrument_name)),
                                      NA_character_),
            hp_d_sign     = ti_dates$sign,
            hp_dl_days    = suppressWarnings(as.integer(deadline_days)),
            hp_dl_anchor  = if_else(filled(deadline_anchor),
                                    tolower(trimws(deadline_anchor)), NA_character_),
            hp_dl_type    = if_else(filled(deadline_type),
                                    tolower(trimws(deadline_type)), NA_character_),
            hp_eif_lag    = suppressWarnings(as.integer(eif_lag_clause_days)),
            hp_k          = suppressWarnings(as.integer(k_required)),
            hp_n_sig      = suppressWarnings(as.integer(n_signatories)),
            hp_sig_def    = suppressWarnings(as.integer(signatory_defined)),
            hp_ext        = suppressWarnings(as.integer(external_pivots)),
            hp_n_ext      = suppressWarnings(as.integer(n_external)),
            hp_rt_corr    = suppressWarnings(as.integer(rat_type_corrected)),
            hp_lag_late   = suppressWarnings(as.integer(eif_lag_late)),
            hp_parent     = if_else(filled(parent_instrument),
                                    trimws(as.character(parent_instrument)),
                                    NA_character_),
            hp_composite  = suppressWarnings(as.integer(threshold_composite)),
            hp_comp_note  = if_else(filled(threshold_composite_note),
                                    trimws(threshold_composite_note), NA_character_),
            hp_acc_open   = if_else(filled(accession_open),
                                    tolower(trimws(accession_open)),
                                    NA_character_),
            hp_sunset     = suppressWarnings(as.integer(sunset_years)),
            hp_portal     = norm_portal(portal_id),
            hp_related    = if_else(filled(related_instrument),
                                    trimws(as.character(related_instrument)),
                                    NA_character_),
            hp_relation   = if_else(filled(relation_type),
                                    tolower(trimws(relation_type)),
                                    NA_character_),
            hp_polcat_ver = suppressWarnings(as.integer(polcat_verified)),
            hp_polcat_vflag = suppressWarnings(as.integer(polcat_verify_flag)),
            hp_modality   = if_else(filled(deadline_modality),
                                    tolower(trimws(deadline_modality)),
                                    NA_character_),
            hp_club_auth  = suppressWarnings(as.integer(parent_club_auth)),
            hp_status     = if_else(filled(inst_status),
                                    tolower(trimws(inst_status)), NA_character_),
            hp_d_term     = ti_dates$term,
            hp_status_src = if_else(filled(inst_status_source),
                                    trimws(inst_status_source), NA_character_),
            hp_term_vflag = suppressWarnings(as.integer(term_verify_flag)),
            hp_status_ver = if_else(filled(inst_status_verified),
                                    tolower(trimws(inst_status_verified)),
                                    NA_character_),
            hp_d_term_ver = ti_dates$term_ver,
            hp_consent    = if_else(filled(consent_act),
                                    tolower(trimws(consent_act)), NA_character_),
            hp_eif_trig   = if_else(filled(eif_trigger),
                                    tolower(trimws(eif_trigger)), NA_character_),
            hp_eif_vflag  = suppressWarnings(as.integer(eif_verify_flag)),
            hp_d_eif_ver  = ti_dates$eif_ver,
            hp_d_adopt    = ti_dates$adopt)
bad_rt <- ti2 %>% filter(!is.na(hp_rt_corr), !hp_rt_corr %in% 1:4)
vcheck("rat_type_corrected values in {1,2,3,4} (addendum 5)",
       nrow(bad_rt) == 0,
       if (nrow(bad_rt)) paste("violations:",
         paste(sprintf("%s=%d", bad_rt$instrument_id, bad_rt$hp_rt_corr),
               collapse = ", ")) else "", hard = TRUE)
# addendum 4 verified pair for EIF, as amended by 14B usage: a verified DATE
# requires the checked flag (hard); the checked flag WITHOUT a date is legal
# and means "examined, no date change" -- legacy value confirmed, or
# verified-absent where inst_status = not_yet_in_force (coalesce keeps the
# legacy value; the 14B precedence rule then forces NA on NYIF instruments).
eif_pair_viol <- ti2 %>%
  filter(!is.na(hp_d_eif_ver), !hp_eif_vflag %in% 1)
vcheck("addendum 4 (as amended by 14B): d_eif_verified requires eif_verify_flag = 1 (flag-only = examined, no change)",
       nrow(eif_pair_viol) == 0,
       if (nrow(eif_pair_viol)) paste("violations:",
         paste(eif_pair_viol$instrument_id, collapse = ", ")) else "",
       hard = TRUE)
polcat_pair_viol <- ti2 %>%
  filter(!is.na(hp_polcat_ver), !hp_polcat_vflag %in% 1)
vcheck("addendum 15B: polcat_verified requires polcat_verify_flag = 1 (flag-only = examined, no change)",
       nrow(polcat_pair_viol) == 0,
       if (nrow(polcat_pair_viol)) paste("violations:",
         paste(polcat_pair_viol$instrument_id, collapse = ", ")) else "",
       hard = TRUE)
eif_flag_only <- ti2 %>% filter(hp_eif_vflag %in% 1, is.na(hp_d_eif_ver))
if (nrow(eif_flag_only) > 0)
  logit(sprintf("Addendum 4/14B: %d flag-only EIF verification(s) -- read as examined-with-no-date-change (legacy confirmed, or verified-absent under not_yet_in_force): %s.",
                nrow(eif_flag_only),
                paste(eif_flag_only$instrument_id, collapse = ", ")))
# addendum 12 verified pair, one-directional like the amended EIF pair: an
# override value (status or date) requires the checked flag (hard);
# term_verify_flag = 1 with no overrides = "checked, base status/date
# confirmed" (legal). A raw entry in d_terminated_verified that is not a
# plausible date (e.g. a stray 1 meant for the flag column) is its own hard
# violation with a did-you-mean hint.
term_pair_viol <- ti2 %>%
  filter((!is.na(hp_status_ver) | !is.na(hp_d_term_ver)),
         !hp_term_vflag %in% 1)
vcheck("addendum 12 (as amended by 14): status/termination overrides require term_verify_flag = 1 (flag-only = base confirmed)",
       nrow(term_pair_viol) == 0,
       if (nrow(term_pair_viol)) paste("violations:",
         paste(sprintf("%s (did you mean term_verify_flag = 1?)",
                       term_pair_viol$instrument_id), collapse = ", ")) else "",
       hard = TRUE)
# date-plausibility guard on ALL verified date columns: anything parsing
# before ASEAN's founding is a non-date entry (Excel serials near zero,
# stray flags in date columns), never a real verification
implausible <- ti2 %>%
  filter((!is.na(hp_d_eif_ver) & hp_d_eif_ver < as.Date("1967-08-08")) |
           (!is.na(hp_d_term_ver) & hp_d_term_ver < as.Date("1967-08-08")))
vcheck("verified dates are plausible (post-1967; a stray '1' in a date column parses to 1899 -- move it to the flag column)",
       nrow(implausible) == 0,
       if (nrow(implausible)) paste("violations:",
         paste(implausible$instrument_id, collapse = ", ")) else "",
       hard = TRUE)
d <- d %>%
  select(-any_of("instrument_name")) %>%
  left_join(ti2, by = "instrument_id") %>%
  mutate(
    flag_adopt_hp = as.integer(!is.na(hp_d_adopt) & hp_d_adopt != d_adopt),
    d_adopt_orig = d_adopt,
    d_adopt = coalesce(hp_d_adopt, d_adopt),
    # addendum 5: rat_type recodes from the clause pass (original retained)
    rat_type_orig = rat_type,
    rat_type = coalesce(hp_rt_corr, rat_type),
    consent_act = hp_consent,
    eif_trigger = hp_eif_trig,
    eif_lag_late = hp_lag_late,
    parent_instrument = hp_parent,
    threshold_composite = hp_composite,
    threshold_composite_note = hp_comp_note,
    accession_open = hp_acc_open,   # addendum 13A
    sunset_years = hp_sunset,       # addendum 14A
    portal_id = hp_portal,          # addendum 15A (text id, addendum 16A)
    related_instrument = hp_related, # addendum 16E (optional HP lineage)
    relation_type = hp_relation,
    # addendum 15B: legacy polcat is never overwritten by hand; working value
    # = coalesce(verified, legacy); conflict DERIVED, never hand-entered
    polcat_verify_flag = coalesce(hp_polcat_vflag, 0L),
    polcat_verified = hp_polcat_ver,
    polcat_orig = polcat,
    polcat_final = coalesce(polcat_verified, polcat),
    polcat = polcat_final,
    polcat_conflict = as.integer(!is.na(polcat_verified) &
                                   !is.na(polcat_orig) &
                                   polcat_verified != polcat_orig),
    deadline_modality = hp_modality, # addendum 14D
    parent_club_auth = hp_club_auth, # addendum 14D
    # addendum 12: working values = coalesce(HP-verified override, base);
    # the base column is the portal-scrape/prefill channel (R10)
    inst_status_base = hp_status,
    inst_status = coalesce(hp_status_ver, hp_status),
    inst_status_source = hp_status_src,
    term_verify_flag = coalesce(hp_term_vflag, 0L),
    d_terminated_base = hp_d_term,
    d_terminated = coalesce(hp_d_term_ver, hp_d_term),
    # addendum 4 verified pair: legacy d_eif is NEVER overwritten by hand;
    # d_eif_orig preserves it, d_eif_final = coalesce(verified, legacy), and
    # the working d_eif is set to d_eif_final so every downstream consumer
    # (00b, 01-05) picks up verified dates
    eif_verify_flag = coalesce(hp_eif_vflag, 0L),
    d_eif_verified = hp_d_eif_ver,
    d_eif_orig = d_eif,
    d_eif_final = coalesce(d_eif_verified, d_eif),
    d_eif = d_eif_final,
    flag_sign_diff = as.integer(!is.na(hp_d_sign)),
    d_sign = coalesce(hp_d_sign, d_adopt),
    deadline_days = hp_dl_days,
    deadline_anchor = hp_dl_anchor,
    deadline_type = hp_dl_type,
    eif_lag_clause = hp_eif_lag,
    # k_required is defined ONLY for subset-rule (rat_type 2) instruments:
    # unanimity has k = all members by construction, participating-only has
    # no threshold. A k typed on any other row is ignored and sent to review.
    k_stray = as.integer(!is.na(hp_k) & rat_type != 2),
    k_required = if_else(rat_type == 2, hp_k, NA_integer_),
    # addendum 6: signatory denominator; addendum 7: external pool
    n_signatories = hp_n_sig,
    signatory_defined = coalesce(hp_sig_def, 0L),
    external_pivots = hp_ext,       # no default: blank = not yet coded
    n_external = hp_n_ext,
    activating_set_n = as.numeric(case_when(
      # external pools: full size needs the signature-block count (which
      # includes externals) or members + n_external; while pending -> NA,
      # never a silently understated members-only count
      external_pivots %in% 1 & signatory_defined == 1 ~
        as.numeric(n_signatories),
      external_pivots %in% 1 & !is.na(n_external) ~
        as.numeric(members_at_adoption + n_external),
      external_pivots %in% 1 ~ NA_real_,
      signatory_defined == 1 & !is.na(n_signatories) ~ as.numeric(n_signatories),
      TRUE ~ as.numeric(members_at_adoption))),
    asean_share = case_when(
      external_pivots %in% 1 & !is.na(activating_set_n) & !is.na(n_external) ~
        (activating_set_n - n_external) / activating_set_n,
      external_pivots %in% 1 ~ NA_real_,
      TRUE ~ 1),
    k_share = k_required / activating_set_n
  ) %>%
  select(-hp_d_sign, -hp_dl_days, -hp_dl_anchor, -hp_dl_type, -hp_eif_lag,
         -hp_k, -hp_n_sig, -hp_sig_def, -hp_ext, -hp_n_ext, -hp_rt_corr,
         -hp_lag_late, -hp_parent, -hp_composite, -hp_comp_note,
         -hp_acc_open, -hp_sunset, -hp_modality, -hp_club_auth,
         -hp_portal, -hp_polcat_ver, -hp_polcat_vflag, -hp_related,
         -hp_relation,
         -hp_status, -hp_d_term, -hp_status_src, -hp_term_vflag,
         -hp_status_ver, -hp_d_term_ver,
         -hp_consent, -hp_eif_trig, -hp_eif_vflag, -hp_d_eif_ver, -hp_d_adopt)
if (any(d$rat_type != d$rat_type_orig))
  logit(sprintf("Addendum 5: rat_type recoded for %d instrument(s): %s.",
                n_distinct(d$instrument_id[d$rat_type != d$rat_type_orig]),
                paste(unique(sprintf("%s (%d -> %d)",
                  d$instrument_id[d$rat_type != d$rat_type_orig],
                  d$rat_type_orig[d$rat_type != d$rat_type_orig],
                  d$rat_type[d$rat_type != d$rat_type_orig])), collapse = ", ")))

# --- R9 addendum 14B: not_yet_in_force precedence ----------------------------
# coalesce cannot encode verified-absent: a not_yet_in_force status forces
# d_eif_final = NA regardless of the legacy d_eif. Risk sets stay OPEN --
# non-depositors censor at the global cutoff (never administratively) and
# recorded deposits are full events (ratification is the DV; EIF never
# occurring demotes nothing). Legacy d_eif on such an instrument is a
# contradiction -> review (e-ASEAN seed: the stored EIF is the cutoff
# filler).
nyif_contra <- d %>%
  filter(inst_status %in% "not_yet_in_force", !is.na(d_eif_final)) %>%
  distinct(instrument_id, d_eif_orig, d_eif_verified)
d <- d %>%
  mutate(
    flag_nyif_eif = as.integer(inst_status %in% "not_yet_in_force" &
                                 !is.na(d_eif_final)),
    d_eif_final = if_else(inst_status %in% "not_yet_in_force",
                          as.Date(NA), d_eif_final),
    d_eif = d_eif_final)
nyif_nosource <- d %>%
  filter(inst_status %in% "not_yet_in_force", is.na(inst_status_source)) %>%
  distinct(instrument_id)
nyif_ids <- unique(d$instrument_id[d$inst_status %in% "not_yet_in_force"])
if (length(nyif_ids) > 0)
  logit(sprintf("Addendum 14B: %d not_yet_in_force instrument(s) (%s) -- d_eif_final forced NA (verified-absent); window OPEN, non-depositors censor at the global cutoff; %d carried a legacy/verified EIF (contradiction -> review).",
                length(nyif_ids), paste(nyif_ids, collapse = ", "),
                nrow(nyif_contra)))

# --- R9 addendum 14A: sunset clauses -> derived expiry -----------------------
# sunset_years + known EIF + no documented override (extension -> HP codes
# in_force with the extension in eif_note; early termination -> addendum-12
# terminated coding) derives d_terminated = d_eif_final + sunset_years and
# inst_status = expired. expired closes the window exactly like terminated
# downstream (censor_class, 00b). Underivable expiries and every sunset
# instrument's extension check go to review.
d <- d %>%
  mutate(
    flag_expired_derived = as.integer(!is.na(sunset_years) &
                                        is.na(inst_status) &
                                        !is.na(d_eif_final)),
    inst_status = if_else(flag_expired_derived == 1, "expired", inst_status),
    d_terminated = if_else(inst_status %in% "expired" & is.na(d_terminated) &
                             !is.na(d_eif_final) & !is.na(sunset_years),
                           d_eif_final %m+% years(sunset_years),
                           d_terminated))
sunset_inst <- d %>%
  filter(!is.na(sunset_years)) %>%
  distinct(instrument_id, sunset_years, inst_status, d_terminated, d_eif_final)
if (nrow(sunset_inst) > 0) {
  for (i in seq_len(nrow(sunset_inst)))
    logit(sprintf("Addendum 14A: instrument %s sunset_years = %d -> %s%s.",
                  sunset_inst$instrument_id[i], sunset_inst$sunset_years[i],
                  sunset_inst$inst_status[i],
                  if (!is.na(sunset_inst$d_terminated[i]))
                    sprintf(" (window closes %s)", sunset_inst$d_terminated[i])
                  else " (expiry underivable -- EIF or date missing; review)"))
}
expired_undated <- d %>%
  filter(inst_status %in% "expired", is.na(d_terminated)) %>%
  distinct(instrument_id, sunset_years)
eif_cov <- d %>%
  distinct(instrument_id, eif_verify_flag, d_eif_verified, d_eif_orig) %>%
  summarise(
    changed   = sum(eif_verify_flag == 1 & d_eif_verified != d_eif_orig, na.rm = TRUE),
    confirmed = sum(eif_verify_flag == 1 & d_eif_verified == d_eif_orig, na.rm = TRUE),
    unchecked = sum(eif_verify_flag != 1))
logit(sprintf("EIF verification coverage (addendum 4): %d checked-changed / %d checked-confirmed / %d unchecked.",
              eif_cov$changed, eif_cov$confirmed, eif_cov$unchecked))
n_inst_with <- function(flag) n_distinct(d$instrument_id[flag == 1])
logit(sprintf("Instrument merges: %d adoption-date overrides, %d EIF verifications, %d signature exceptions, %d deadline periods, %d k values, %d names.",
              n_inst_with(d$flag_adopt_hp), n_inst_with(d$eif_verify_flag),
              n_inst_with(d$flag_sign_diff),
              n_distinct(d$instrument_id[!is.na(d$deadline_days)]),
              n_distinct(d$instrument_id[!is.na(d$k_required)]), n_in["name"]))

# --- R9 addendum 2: derive d_deadline (only after d_sign validates) ---------
# d_sign consistency must hold BEFORE the deadline dates are derived from it,
# so signature-date corrections propagate and a bad d_sign never silently
# produces deadline dates. A failure here stops the script (nothing saved).
sign_ok <- all(d$d_sign <= d$d_adopt, na.rm = TRUE)
vcheck("pre-derivation: d_sign <= d_adopt (required before deadline derivation)",
       sign_ok, hard = TRUE)
if (!sign_ok) {
  writeLines(log_lines, "output/hp_merge_log.txt")
  stop("d_sign validation failed; d_deadline not derived, nothing saved.")
}
d <- d %>%
  mutate(
    d_deadline = case_when(
      !is.na(deadline_days) & deadline_anchor %in% "sign"  ~ d_sign + deadline_days,
      !is.na(deadline_days) & deadline_anchor %in% "adopt" ~ d_adopt + deadline_days,
      TRUE ~ as.Date(NA)   # anchor 'other' (manual review) or no deadline
    ),
    has_deadline = as.integer(!is.na(d_deadline)),
    hard_deadline = as.integer(!is.na(deadline_type) & deadline_type == "hard" &
                                 !is.na(d_deadline))
  )
anchor_other <- d %>%
  filter(!is.na(deadline_days), deadline_anchor %in% "other") %>%
  distinct(instrument_id, deadline_days, deadline_type)
if (nrow(anchor_other) > 0)
  logit(sprintf("REVIEW (R9 addendum 2): deadline_anchor = 'other' for %d instrument(s) -- d_deadline left NA pending manual derivation from the notes cell: %s",
                nrow(anchor_other),
                paste(anchor_other$instrument_id, collapse = ", ")))
logit(sprintf("d_deadline derived for %d instrument(s) (anchor sign/adopt); %d awaiting manual review (anchor other).",
              n_distinct(d$instrument_id[!is.na(d$d_deadline)]),
              nrow(anchor_other)))

# fractional-ID verdicts: 'NO' means duplicate block of the parent -> manual
frac_no <- ti %>%
  filter(filled(fractional_confirm_distinct),
         toupper(trimws(fractional_confirm_distinct)) == "NO")
if (nrow(frac_no) > 0)
  logit(sprintf("ATTENTION (R8): HP marked %s as NOT distinct instruments -- these need manual removal/merge before modeling; not automated.",
                paste(frac_no$instrument_id, collapse = ", ")))

# --- HP's replies given outside the template --------------------------------
# data/hp_inputs/hp_replies.csv records, verbatim and dated, answers HP gave
# in conversation. A reply changes no value by itself: it is read where the
# code needs to know that HP has confirmed something or parked it.
REPLIES_PATH <- "data/hp_inputs/hp_replies.csv"
REPLY_COLS <- c("date", "item", "instrument_id", "member", "reply", "effect")
hp_replies <- as_tibble(setNames(replicate(length(REPLY_COLS), character(0), simplify = FALSE), REPLY_COLS))
if (file.exists(REPLIES_PATH) && file.size(REPLIES_PATH) > 0) {          # an empty file is an absent file
  rr <- tryCatch(read.csv(REPLIES_PATH, colClasses = "character", na.strings = "", encoding = "UTF-8",
                          stringsAsFactors = FALSE), error = function(e) NULL)
  if (!is.null(rr) && nrow(rr)) {
    for (cc in REPLY_COLS) if (!cc %in% names(rr)) rr[[cc]] <- NA_character_
    hp_replies <- as_tibble(rr[REPLY_COLS])
  }
}
# Of several replies on one item the LATEST counts: by its date (YYYY-MM-DD; a
# reply without a readable date counts as the earliest), then by its place in
# the file. Items are sample_<id>, lineage_note_<id> or portal_state; a row
# with another item is reported, since nothing would read it
hp_replies <- hp_replies %>%
  mutate(reply_day = as.Date(date, format = "%Y-%m-%d"), reply_row = row_number()) %>%
  arrange(!is.na(reply_day), reply_day, reply_row)
reply_undated <- hp_replies$item[is.na(hp_replies$reply_day)]
hp_replies <- hp_replies %>% select(-reply_day, -reply_row)
reply_unknown <- hp_replies$item[!grepl("^(sample|lineage_note)_[0-9]+(\\.[0-9]+)?$|^portal_state$", coalesce(hp_replies$item, ""))]
reply_noid <- hp_replies$item[grepl("^lineage_note_", coalesce(hp_replies$item, "")) & is.na(hp_replies$instrument_id)]
reply_multi <- names(which(table(hp_replies$item) > 1))
hp_reply <- function(it) {
  r <- hp_replies %>% filter(item %in% it)
  if (nrow(r)) r[nrow(r), ] else NULL
}
logit(sprintf("HP replies on file (%s): %d%s.%s%s%s%s", REPLIES_PATH, nrow(hp_replies),
              if (nrow(hp_replies)) paste0(" -- ", paste(sprintf("%s (%s)", hp_replies$item, hp_replies$date), collapse = "; ")) else "",
              if (length(reply_multi)) sprintf(" More than one reply on %s: the latest by date is the one used.", paste(reply_multi, collapse = ", ")) else "",
              if (length(reply_unknown)) sprintf(" NOT READ, item not recognised: %s (items are sample_<id>, lineage_note_<id>, portal_state).", paste(unique(reply_unknown), collapse = ", ")) else "",
              if (length(reply_undated)) sprintf(" Without a date written YYYY-MM-DD (counted as the earliest): %s.", paste(unique(reply_undated), collapse = ", ")) else "",
              if (length(reply_noid)) sprintf(" A lineage reply without an instrument_id is not attached to any row: %s.", paste(unique(reply_noid), collapse = ", ")) else ""))

# --- R9 addendum 16B: class and sample composition ---------------------------
# eif_class is read from the eif_class_master sheet ONLY (a class word HP
# writes in the instruments notes column is a human marker, never parsed).
# The estimation sample is the deposit_* classes: an instrument whose master
# class is auto_lapse / auto_deferral / designated_state / none_stated has no
# ratification trigger and leaves the risk set -- its dyads stay in the data,
# flagged and tallied separately. A blank master class keeps the instrument
# in the sample provisionally (OUTSTANDING).
if (!is.null(te)) {
  d <- d %>%
    select(-any_of(c("eif_class", "eif_note"))) %>%
    left_join(te %>% select(instrument_id, eif_class, eif_note),
              by = "instrument_id")
} else {
  d$eif_class <- NA_character_; d$eif_note <- NA_character_
}
d <- d %>%
  mutate(in_estimation_sample = as.integer(is.na(eif_class) |
                                             eif_class %in% DEPOSIT_MAP),
         class_excluded = if_else(in_estimation_sample == 0, eif_class,
                                  NA_character_),
         # deferral extension (decision pending with HP; pipeline switch
         # include_deferral_extension, default OFF): the auto_deferral
         # instruments can re-enter as rat_type 4 with eif_trigger =
         # fixed_date_individual -- collective date = d_sign + deadline_days,
         # a member's own notification/deposit is its event, nobody pivotal.
         # The coding is carried for every auto_deferral instrument; only
         # load_main_panel(include_deferral_extension = TRUE) admits them.
         deferral_ext = as.integer(class_excluded %in% "auto_deferral"),
         d_eif_ext = if_else(deferral_ext == 1, d_deadline, as.Date(NA)))
moved <- d %>% filter(in_estimation_sample == 0) %>%
  distinct(instrument_id, class_excluded, rat_type) %>%
  arrange(class_excluded, suppressWarnings(as.numeric(instrument_id)))
A16_TWELVE <- c("61.10", "61.12", "61.13", "61.14", "61.16", "61.17",
                "61", "61.20", "61.22", "61.23", "61.25", "61.26")
logit(sprintf("Addendum 16B: %d instrument(s) leave the estimation sample by master class -- %s.",
              nrow(moved),
              paste(vapply(split(moved, moved$class_excluded), function(g)
                sprintf("%s: %s", g$class_excluded[1],
                        paste(g$instrument_id, collapse = ", ")), character(1)),
                collapse = " | ")))
extra_out <- setdiff(moved$instrument_id, A16_TWELVE)
missing_out <- setdiff(A16_TWELVE, moved$instrument_id)
r43 <- hp_reply("sample_43")
if (length(extra_out) || length(missing_out))
  logit(sprintf("Addendum 16B DEPARTURE from the twelve named instruments: %s%s.",
                if (length(extra_out)) sprintf("also excluded by the same class rule (not named in the addendum): %s%s",
                                               paste(extra_out, collapse = ", "),
                                               if (!is.null(r43) && "43" %in% extra_out)
                                                 sprintf(" -- 43 confirmed by HP on %s (\"%s\")", r43$date, r43$reply) else "") else "",
                if (length(missing_out)) sprintf(" named but NOT excluded (master class is still deposit_*/blank): %s",
                                                 paste(missing_out, collapse = ", ")) else ""))

if (!is.null(r43) && !"43" %in% moved$instrument_id)
  logit(sprintf("NOTE: HP's reply of %s keeps 43 out of the sample, but its master class now admits it. The master class governs; check the cell.", r43$date))

# --- R9 addendum 16C: the dyad layer -----------------------------------------
# Sources for a dyad's deposit date, in precedence order:
#   1. TEMPLATE entry -- an anomalous_dyads row where HP has set
#      rat_verify_flag or entered d_rat_verified (HP may append rows for any
#      instrument x member in the panel; `issue` is free text there);
#   2. BACKLOG -- data/hp_inputs/dyad_backlog.csv, HP's portal reads from the
#      clause pass (hold = 1 rows are NOT applied; absent = 1 is
#      verified-absent);
#   3. (later) an accepted R10 scrape;
#   4. the legacy file.
# Verified-absent precedence (addendum 14B, at dyad level): rat_verify_flag = 1
# with a blank d_rat_verified forces d_rat_final = NA -- it never coalesces
# to the legacy date or the cutoff placeholder. Where the overridden legacy
# value is a real date the override is applied AND the dyad is review-listed.
# Backlog values are never written into HP-input cells.
ACT_TYPES <- c("ratification", "approval", "acceptance", "accession",
               "notification")
td_id_kind <- vapply(td_cells$instrument_id, cell_kind, character(1))
td_id <- trimws(as.character(td$instrument_id))
td_id[td_id_kind == "number"] <- norm_portal(td_id[td_id_kind == "number"])
td2 <- tibble(
  sheet_row = seq_len(nrow(td)) + 1L,
  instrument_id = td_id,
  member = toupper(trimws(as.character(td$member))),
  issue = norm_cells(td$issue),
  hp_rat_vflag = suppressWarnings(as.integer(td$rat_verify_flag)),
  hp_d_rat_ver = rd(td_cells, "d_rat_verified", "anomalous_dyads",
                    paste(td_id, toupper(trimws(as.character(td$member))))),
  dyad_note = norm_cells(td$dyad_note),
  hp_source = norm_cells(td$source),
  id_numeric = td_id_kind == "number") %>%
  filter(!is.na(instrument_id) | !is.na(member))
panel_keys <- paste(d$instrument_id, d$member)
td2$key <- paste(td2$instrument_id, td2$member)
td_unknown <- td2 %>% filter(!key %in% panel_keys)
td_dup <- td2 %>% filter(duplicated(key))
td2 <- td2 %>% filter(key %in% panel_keys, !duplicated(key))
hp_added <- td2 %>% filter(!key %in% bl_td_key)
td_num_ambig <- td2 %>%
  filter(id_numeric, paste0(instrument_id, "0") %in% d$instrument_id)
vcheck("addendum 16C: every anomalous_dyads row names an instrument x member in the panel (unknown rows are skipped and listed)",
       TRUE, sprintf("%d row(s) read, %d HP-added, %d unknown, %d duplicate key(s)",
                     nrow(td2), nrow(hp_added), nrow(td_unknown), nrow(td_dup)))
tmpl <- td2 %>% filter(hp_rat_vflag %in% 1 | !is.na(hp_d_rat_ver))
rat_pair_viol <- td2 %>% filter(!is.na(hp_d_rat_ver), !hp_rat_vflag %in% 1)
vcheck("d_rat_verified requires rat_verify_flag = 1 (addendum 4)",
       nrow(rat_pair_viol) == 0,
       if (nrow(rat_pair_viol)) paste("violations:",
         paste(sprintf("%s/%s", rat_pair_viol$instrument_id,
                       rat_pair_viol$member), collapse = ", ")) else "",
       hard = TRUE)
rat_implausible <- td2 %>%
  filter(!is.na(hp_d_rat_ver), hp_d_rat_ver < as.Date("1967-08-08"))
vcheck("verified deposit dates are plausible (post-1967)",
       nrow(rat_implausible) == 0,
       if (nrow(rat_implausible)) paste("violations:",
         paste(rat_implausible$key, collapse = ", ")) else "", hard = TRUE)

# backlog of HP's portal reads (second verified source)
BACKLOG_PATH <- "data/hp_inputs/dyad_backlog.csv"
bk <- NULL
if (file.exists(BACKLOG_PATH)) {
  bk <- read.csv(BACKLOG_PATH, colClasses = "character", na.strings = "",
                 encoding = "UTF-8", stringsAsFactors = FALSE) %>%
    as_tibble() %>%
    mutate(member = toupper(trimws(member)),
           bk_d_rat = as.Date(d_rat, format = "%Y-%m-%d"),
           bk_absent = as.integer(absent), bk_hold = as.integer(hold),
           bk_act = tolower(trimws(act_type)),
           key = paste(instrument_id, member))
  bk_bad <- bk %>%
    filter(!key %in% panel_keys | duplicated(key) |
             !bk_absent %in% 0:1 | !bk_hold %in% 0:1 |
             (bk_absent == 1 & !is.na(bk_d_rat)) |
             (bk_absent == 0 & is.na(bk_d_rat)) |
             (!is.na(d_rat) & is.na(bk_d_rat)) |
             (!is.na(bk_act) & !bk_act %in% ACT_TYPES))
  vcheck("addendum 16C: backlog file is internally consistent (keys in the panel and unique; absent/hold in {0,1}; a date iff not absent; act_type vocabulary)",
         nrow(bk_bad) == 0,
         if (nrow(bk_bad)) paste("violations:", paste(bk_bad$key, collapse = ", "))
         else sprintf("%d records on %d instruments (%d absent, %d on hold)",
                      nrow(bk), n_distinct(bk$instrument_id),
                      sum(bk$bk_absent), sum(bk$bk_hold)),
         hard = TRUE)
} else {
  logit("Addendum 16C: no backlog file at data/hp_inputs/dyad_backlog.csv -- template and legacy only.")
}
bk_join <- if (is.null(bk)) tibble(instrument_id = character(0), member = character(0),
                                   bk_d_rat = as.Date(character(0)), bk_absent = integer(0),
                                   bk_hold = integer(0), bk_act = character(0),
                                   bk_basis = character(0), bk_note = character(0)) else
  bk %>% transmute(instrument_id, member, bk_d_rat, bk_absent, bk_hold, bk_act,
                   bk_basis = basis, bk_note = note)
# act type, interim: the text of dyad_note before the first ";"
parse_act <- function(note) {
  seg <- tolower(trimws(sub(";.*$", "", ifelse(is.na(note), "", note))))
  case_when(seg == "" ~ NA_character_,
            grepl("\\bratif", seg) ~ "ratification",
            grepl("\\b(acced|accession)", seg) ~ "accession",
            grepl("\\bnotif", seg) ~ "notification",
            grepl("\\bapprov", seg) ~ "approval",
            grepl("\\baccept", seg) ~ "acceptance",
            TRUE ~ NA_character_)
}
td2$act_note <- parse_act(td2$dyad_note)
note_unparsed <- td2 %>% filter(!is.na(dyad_note), is.na(act_note)) %>%
  select(sheet_row, instrument_id, member, dyad_note)
res <- d %>%
  transmute(instrument_id, member, d_rat_legacy = d_rat,
            legacy_placeholder = !is.na(d_rat) & d_rat == d_cutoff,
            act_type_staged = act_type) %>%
  left_join(td2 %>% transmute(instrument_id, member, on_sheet = TRUE,
                              tmpl_flag = hp_rat_vflag,
                              tmpl_d_rat = hp_d_rat_ver, act_note,
                              tmpl_note = dyad_note, tmpl_source = hp_source),
            by = c("instrument_id", "member")) %>%
  left_join(bk_join %>% mutate(bk_row = TRUE),
            by = c("instrument_id", "member")) %>%
  mutate(
    on_sheet = coalesce(on_sheet, FALSE), bk_row = coalesce(bk_row, FALSE),
    tmpl_entry = on_sheet & (tmpl_flag %in% 1 | !is.na(tmpl_d_rat)),
    bk_apply = bk_row & bk_hold %in% 0,
    d_rat_source = case_when(tmpl_entry ~ "template", bk_apply ~ "backlog",
                             TRUE ~ "legacy"),
    d_rat_final = case_when(tmpl_entry ~ tmpl_d_rat, bk_apply ~ bk_d_rat,
                            TRUE ~ d_rat_legacy),
    verified_absent = (tmpl_entry & is.na(tmpl_d_rat)) |
      (!tmpl_entry & bk_apply & bk_absent %in% 1),
    # act actually used: HP's note, else the backlog label (where the backlog
    # row is the applied source or agrees with the final date), else the
    # label staged earlier (pilots, addendum 13D)
    bk_act_ok = bk_row & !is.na(bk_act) &
      (bk_apply | (!is.na(bk_d_rat) & !is.na(d_rat_final) & bk_d_rat == d_rat_final)),
    act_type = case_when(is.na(d_rat_final) ~ NA_character_,
                         !is.na(act_note) ~ act_note,
                         bk_act_ok ~ bk_act,
                         TRUE ~ act_type_staged),
    act_type_source = case_when(is.na(act_type) ~ NA_character_,
                                !is.na(act_note) ~ "template note",
                                bk_act_ok ~ "backlog",
                                TRUE ~ "staged (addendum 13D)"))
absent_over_date <- res %>%
  filter(verified_absent, !is.na(d_rat_legacy), !legacy_placeholder)
tmpl_vs_bk <- res %>%
  filter(tmpl_entry, bk_row,
         (is.na(tmpl_d_rat) != (bk_absent %in% 1)) |
           (!is.na(tmpl_d_rat) & !is.na(bk_d_rat) & tmpl_d_rat != bk_d_rat)) %>%
  mutate(tmpl_txt = ifelse(is.na(tmpl_d_rat), "verified-absent", as.character(tmpl_d_rat)),
         bk_txt = ifelse(bk_absent %in% 1, "no record", as.character(bk_d_rat)))
bk_applied <- res %>% filter(d_rat_source == "backlog")
bk_changed <- bk_applied %>%
  filter(xor(is.na(d_rat_legacy), is.na(d_rat_final)) |
           (!is.na(d_rat_legacy) & !is.na(d_rat_final) &
              d_rat_legacy != d_rat_final)) %>%
  mutate(change = case_when(
    is.na(d_rat_legacy) ~ "date where the legacy file had none",
    is.na(d_rat_final) ~ "verified-absent over a legacy date",
    TRUE ~ "different date"))
bk_confirmed <- bk_applied %>% anti_join(bk_changed, by = c("instrument_id", "member"))
bk_holds <- res %>% filter(bk_row, bk_hold %in% 1)
bk_shadowed <- res %>% filter(bk_row, bk_hold %in% 0, tmpl_entry)
d <- d %>%
  select(-any_of(c("act_type", "d_rat_final", "d_rat_source", "verified_absent",
                   "on_sheet", "bk_row", "bk_d_rat", "bk_absent", "bk_hold",
                   "act_type_source", "d_rat_orig", "d_rat_verified",
                   "rat_verify_flag"))) %>%
  left_join(res %>% select(instrument_id, member, d_rat_legacy, d_rat_final,
                           d_rat_source, verified_absent, tmpl_flag, tmpl_d_rat,
                           on_sheet, bk_row, bk_d_rat, bk_absent, bk_hold,
                           act_type, act_type_source),
            by = c("instrument_id", "member")) %>%
  mutate(
    rat_verify_flag = coalesce(tmpl_flag, 0L),
    d_rat_verified = tmpl_d_rat,
    d_rat_orig = d_rat_legacy,
    status_legacy = status,
    d_rat = d_rat_final,
    hp_rat_fix = as.integer(d_rat_source != "legacy"),
    # censoring discipline (addendum 4 / 16J): final dates record what is
    # true in the world; a deposit after the cutoff is a censored dyad in
    # analysis until the single cutoff refresh
    status = as.integer(!is.na(d_rat) & d_rat <= d_cutoff),
    flag_r1 = if_else(d_rat_source != "legacy", 0L, flag_r1),
    flag_r5 = as.integer(!is.na(d_rat) & d_rat < d_adopt)) %>%
  select(-d_rat_legacy, -tmpl_flag, -tmpl_d_rat)
untouched_shift <- d %>%
  filter(d_rat_source == "legacy", status != status_legacy)
vcheck("addendum 16C: status is unchanged on every dyad no verified source touched",
       nrow(untouched_shift) == 0,
       if (nrow(untouched_shift)) paste("shifted:",
         paste(sprintf("%s/%s", untouched_shift$instrument_id,
                       untouched_shift$member), collapse = ", ")) else "",
       hard = TRUE)
logit(sprintf("Addendum 16C dyad layer: d_rat_final from template %d / backlog %d / legacy %d dyad(s); %d verified-absent (of which %d override a real legacy date -> review).",
              sum(d$d_rat_source == "template"), sum(d$d_rat_source == "backlog"),
              sum(d$d_rat_source == "legacy"), sum(d$verified_absent),
              nrow(absent_over_date)))
if (!is.null(bk))
  logit(sprintf("Addendum 16C backlog: %d record(s) -- %d applied (%d confirm the legacy value, %d change it), %d shadowed by a template entry (%d disagree with it), %d on hold (not applied).",
                nrow(bk), nrow(bk_applied), nrow(bk_confirmed), nrow(bk_changed),
                nrow(bk_shadowed), nrow(tmpl_vs_bk), nrow(bk_holds)))
rat_cov <- d %>%
  filter(on_sheet) %>%
  summarise(
    dated   = sum(rat_verify_flag == 1 & !is.na(d_rat_verified)),
    absent  = sum(rat_verify_flag == 1 & is.na(d_rat_verified)),
    unchecked = sum(rat_verify_flag != 1))
logit(sprintf("Ratification verification coverage (anomalous_dyads sheet): %d verified with a date / %d verified-absent / %d not yet examined.",
              rat_cov$dated, rat_cov$absent, rat_cov$unchecked))
n_beyond <- sum(!is.na(d$d_rat) & d$d_rat > d$d_cutoff)
logit(sprintf("CUTOFF MASKING (addendum 16J), deposits: cutoff %s; %d final deposit date(s) postdate it (%s) -- kept in the data, censored in analysis until the single cutoff refresh.",
              d$d_cutoff[1], n_beyond,
              if (n_beyond) paste(sprintf("%s: %d", names(table(d$d_rat_source[!is.na(d$d_rat) & d$d_rat > d$d_cutoff])),
                                          as.integer(table(d$d_rat_source[!is.na(d$d_rat) & d$d_rat > d$d_cutoff]))),
                                  collapse = ", ") else "none"))
if (nrow(note_unparsed) > 0)
  logit(sprintf("Addendum 16C (informational): %d dyad_note(s) carry no act word before the first ';' -- listed in output/review/dyad_note_unparsed.csv.",
                nrow(note_unparsed)))
logit(sprintf("Addendum 16C act_type coverage: %d of %d dated dyad(s) -- %s.",
              sum(!is.na(d$act_type)), sum(!is.na(d$d_rat)),
              paste(sprintf("%s %d", names(table(d$act_type)),
                            as.integer(table(d$act_type))), collapse = ", ")))
# Part D: the anomaly registry (read here because its `other_act` resolution
# changes what counts as an event on a dyad)
REGISTRY_PATH <- "data/anomaly_registry.csv"
RES_CODES <- c("source_error", "wrong_eif", "practice_differs", "other_act",
               "unresolved")
reg <- tibble(instrument_id = character(0), member = character(0),
              type = character(0), resolution = character(0),
              note = character(0), with_without = integer(0))
if (file.exists(REGISTRY_PATH)) {
  reg <- read.csv(REGISTRY_PATH, colClasses = "character", na.strings = "",
                  encoding = "UTF-8", stringsAsFactors = FALSE) %>%
    as_tibble() %>%
    mutate(member = toupper(trimws(member)),
           with_without = suppressWarnings(as.integer(with_without)))
  reg_bad <- reg %>%
    filter(!resolution %in% RES_CODES | !with_without %in% 0:1 |
             !instrument_id %in% in_sample_ids |
             (!is.na(member) & !paste(instrument_id, member) %in% panel_keys))
  vcheck("addendum 16D: anomaly registry is well-formed (resolution codes, with_without in {0,1}, entries name corpus instruments / dyads)",
         nrow(reg_bad) == 0,
         if (nrow(reg_bad)) paste("violations:", paste(sprintf("%s/%s", reg_bad$instrument_id,
                                                              coalesce(reg_bad$member, "-")), collapse = ", "))
         else sprintf("%d entries: %s; %d with with_without = 1", nrow(reg),
                      paste(sprintf("%s %d", names(table(reg$resolution)),
                                    as.integer(table(reg$resolution))), collapse = ", "),
                      sum(reg$with_without == 1)),
         hard = TRUE)
} else {
  logit("Addendum 16D: no anomaly registry at data/anomaly_registry.csv.")
}
ww_inst <- reg$instrument_id[reg$with_without %in% 1 & is.na(reg$member)]
ww_dyad <- paste(reg$instrument_id, reg$member)[reg$with_without %in% 1 & !is.na(reg$member)]
d <- d %>%
  mutate(anomaly_ww = as.integer(instrument_id %in% ww_inst |
                                   paste(instrument_id, member) %in% ww_dyad))
logit(sprintf("Addendum 16D: with_without = 1 covers %d dyad(s) (%d instrument-level entr%s: %s; %d dyad-level) -- excluded in 04's anomaly robustness column, kept everywhere else.",
              sum(d$anomaly_ww), length(ww_inst), if (length(ww_inst) == 1) "y" else "ies",
              paste(ww_inst, collapse = ", "), length(ww_dyad)))
reg_lookup <- function(inst_id, mem = NA_character_) {
  hit <- reg$instrument_id == inst_id &
    ((is.na(reg$member) & is.na(mem)) | (!is.na(reg$member) & !is.na(mem) & reg$member == mem))
  if (any(hit)) reg$resolution[which(hit)[1]] else NA_character_
}

# `other_act` at dyad level: the recorded date belongs to a DIFFERENT legal
# act (63.1/VNM: Viet Nam's protocol of accession to the parent agreement "as
# amended", dated the signing day). It is not a consent act on this
# instrument -- the date stays on record (d_rat_final, act_type), but the dyad
# carries NO event and can never appear as a zero-duration ratification.
other_act_keys <- paste(reg$instrument_id, reg$member)[reg$resolution %in% "other_act" & !is.na(reg$member)]
d <- d %>%
  mutate(flag_other_act = as.integer(paste(instrument_id, member) %in% other_act_keys),
         status = if_else(flag_other_act == 1, 0L, status))
if (any(d$flag_other_act == 1))
  logit(sprintf("Addendum 16C/D: %d dyad(s) carry a date that belongs to another legal act (registry: other_act) -- date kept on record, NO event on this instrument: %s.",
                sum(d$flag_other_act),
                paste(sprintf("%s/%s (%s)", d$instrument_id[d$flag_other_act == 1],
                              d$member[d$flag_other_act == 1], d$d_rat[d$flag_other_act == 1]),
                      collapse = ", ")))
# accession-typed acts and the pool: a dyad whose act is an ACCESSION is
# outside the pivotal set under R6 even if the member had joined ASEAN before
# the adoption date (the open-club exception of addendum 13 is unchanged)
d <- d %>%
  mutate(accession_membership = accession,
         accession_act = as.integer(act_type %in% "accession"),
         accession = as.integer(accession_membership == 1 | accession_act == 1))
acc_act_new <- d %>% filter(accession_act == 1, accession_membership == 0)
logit(sprintf("Addendum 16C: %d accession-typed act(s), of which %d by a member already in ASEAN at adoption -- outside the pivotal set under R6: %s.",
              sum(d$accession_act), nrow(acc_act_new),
              if (nrow(acc_act_new)) paste(sprintf("%s/%s (%s)", acc_act_new$instrument_id,
                                                   acc_act_new$member, acc_act_new$d_rat),
                                           collapse = ", ") else "none"))
# deposit batches: the same member depositing on the same final date on two
# or more instruments (no HP entry); joint_instrument = the documented subset
# where one document covers several instruments
d <- d %>%
  group_by(member, d_rat) %>%
  mutate(batch_size = if_else(is.na(d_rat), NA_integer_, n()),
         deposit_batch_id = if_else(!is.na(d_rat) & n() >= 2,
                                    paste0(member, "_", format(d_rat, "%Y%m%d")),
                                    NA_character_)) %>%
  ungroup()
JOINT_PATH <- "data/hp_inputs/joint_instruments.csv"
d$joint_instrument <- 0L
if (file.exists(JOINT_PATH)) {
  ji <- read.csv(JOINT_PATH, colClasses = "character", stringsAsFactors = FALSE)
  for (i in seq_len(nrow(ji))) {
    ids <- trimws(strsplit(ji$instruments[i], ";")[[1]])
    hit <- d$member == ji$member[i] & d$instrument_id %in% ids &
      !is.na(d$d_rat) & d$d_rat == as.Date(ji$d_rat[i])
    d$joint_instrument[hit] <- 1L
    if (sum(hit) != length(ids))
      logit(sprintf("REVIEW (addendum 16C): joint-instrument seed %s %s covers %s but only %d dyad(s) carry that date.",
                    ji$member[i], ji$d_rat[i], ji$instruments[i], sum(hit)))
  }
}
batch_tab <- d %>% filter(!is.na(deposit_batch_id)) %>%
  distinct(deposit_batch_id, batch_size) %>% count(batch_size, name = "batches")
logit(sprintf("Addendum 16C deposit batches: %d batch(es) covering %d dyad(s); size distribution %s; %d dyad(s) in documented joint instruments.",
              n_distinct(na.omit(d$deposit_batch_id)), sum(!is.na(d$deposit_batch_id)),
              paste(sprintf("%dx%d", batch_tab$batches, batch_tab$batch_size), collapse = ", "),
              sum(d$joint_instrument)))

# addendum 15B: polcat conflicts (legacy vs verified) -- count and list in
# the repair/merge log, never hand-entered
pc_conf <- d %>%
  filter(polcat_conflict == 1) %>%
  distinct(instrument_id, polcat_orig, polcat_verified)
logit(sprintf("Addendum 15B: polcat verified-pair coverage %d checked; %d conflict(s)%s.",
              n_distinct(d$instrument_id[d$polcat_verify_flag == 1]),
              nrow(pc_conf),
              if (nrow(pc_conf)) paste0(": ",
                paste(sprintf("%s (%d -> %d)", pc_conf$instrument_id,
                              pc_conf$polcat_orig, pc_conf$polcat_verified),
                      collapse = ", ")) else ""))
# addendum 15D: pre_accession re-derived after the verified-date merges (the
# accession-package entries arrive through the anomalous-dyads channel)
d <- d %>%
  mutate(pre_accession = as.integer(!is.na(d_rat) & !is.na(d_joined) &
                                      d_rat < d_joined))
if (any(d$pre_accession == 1))
  logit(sprintf("Addendum 15D: %d pre-admission deposit(s) flagged pre_accession post-merge: %s.",
                sum(d$pre_accession),
                paste(sprintf("%s/%s", d$instrument_id[d$pre_accession == 1],
                              d$member[d$pre_accession == 1]), collapse = ", ")))

# --- R9 addendum 11A: parent-conditioned eligibility ------------------------
# d_parent_rat = the member's ratification date on the gating parent;
# ineligible = gated instrument & member never ratified the parent
# (structurally not at risk -- excluded from the risk set in 00b, tallied
# separately from censored dyads).
parent_tbl <- d %>%
  select(parent_instrument2 = instrument_id, member,
         d_parent_rat = d_rat, parent_status = status)
d <- d %>%
  left_join(parent_tbl,
            by = c("parent_instrument" = "parent_instrument2", "member")) %>%
  mutate(ineligible = as.integer(!is.na(parent_instrument) &
                                   !(parent_status %in% 1)))
n_gated <- n_distinct(d$instrument_id[!is.na(d$parent_instrument)])
if (n_gated > 0)
  logit(sprintf("Addendum 11A: %d gated instrument(s); %d structurally ineligible dyad(s) (never ratified the parent) -- excluded from the risk set in 00b, tallied separately.",
                n_gated, sum(d$ineligible)))

# --- R9 addendum 13B/C: open-club risk sets + the R6 inversion ---------------
# SUPERSEDES the addendum-12 participants-only exclusion for 32.1: the pilot
# is accession_open = open, so ALL member states are at risk from adoption;
# never-joiners are censored (window-closed at d_terminated per addendum 12),
# NOT excluded. ineligible = 3 is retained for CLOSED clubs (named parties
# only, addendum 11 semantics) -- identifying non-named members requires a
# per-instrument roster, which the template does not yet carry, so closed
# instruments without one are review-listed and their non-depositor dyads
# conservatively kept (censored) until the roster arrives.
d <- d %>%
  mutate(ineligible = if_else(ineligible == 3L, 0L, ineligible))  # lift a12 rule
closed_ids <- unique(d$instrument_id[d$accession_open %in% "closed"])
if (length(closed_ids) > 0)
  logit(sprintf("Addendum 13B: %d closed-club instrument(s) coded (%s) -- named-party rosters not yet on the template; non-depositor dyads kept censored and the instruments review-listed for roster entry.",
                length(closed_ids), paste(closed_ids, collapse = ", ")))
# Pivotal rosters for the pilots (addendum 13 Part E; CIL confirmation on
# the review list). joiner = deposit by a member outside the pivotal roster
# on an open rat_type 3/4 instrument -- excluded from pivotal-set
# derivations and the free-riding exhibit, INCLUDED as an event in the risk
# set (the R6 inversion; the membership-based R6 flag is unchanged for
# rat_type 1/2). Where no roster is known, post-EIF deposits proxy
# joinership (+7-day grace, as in the addendum-6 checks).
roster_tbl <- tibble(
  instrument_id = rep(c("32.1", "32.2"), each = 3),
  member = c("BRN", "MYS", "SGP", "IDN", "PHL", "LAO"),
  pivotal_roster = 1L)
d <- d %>%
  select(-any_of("pivotal_roster")) %>%
  left_join(roster_tbl, by = c("instrument_id", "member")) %>%
  mutate(joiner = as.integer(
    accession_open %in% "open" & rat_type %in% 3:4 & !is.na(d_rat) &
      if_else(instrument_id %in% roster_tbl$instrument_id,
              is.na(pivotal_roster),
              !is.na(d_eif) & d_rat > d_eif + 7)))
if (any(d$joiner == 1))
  logit(sprintf("Addendum 13C (R6 inversion): %d joiner deposit(s) on open rat_type 3/4 instruments -- events in the risk set, excluded from pivotal-set derivations: %s.",
                sum(d$joiner),
                paste(sprintf("%s/%s (%s)",
                              d$instrument_id[d$joiner == 1],
                              d$member[d$joiner == 1],
                              coalesce(d$act_type[d$joiner == 1], "act pending R10")),
                      collapse = ", ")))
# Part C audit: the repo's R6 flag is membership-based (member joined ASEAN
# after adoption) -- report how many rat_type 3/4 dyads it excludes, so the
# 'reinstatement' claim is verifiable against this pipeline's history.
r6_rt34 <- d %>% filter(accession == 1, rat_type %in% 3:4)
logit(sprintf("Addendum 13C audit: %d rat_type 3/4 dyad(s) carry the membership-based R6 accession flag%s -- no joiner deposit was ever event-excluded by R6 in this pipeline; the pilots' joiners sat on the review list as 'candidate accession cases' and are resolved by Part E as genuine club accessions.",
              nrow(r6_rt34),
              if (nrow(r6_rt34)) paste0(" (",
                paste(sprintf("%s/%s", r6_rt34$instrument_id, r6_rt34$member),
                      collapse = ", "), "); carve-out keeps them in the model sample")
              else ""))

# --- re-derive downstream columns ------------------------------------------
# addendum 12: risk intervals close at min(d_rat, d_terminated, cutoff).
# Termination binds UNRATIFIED dyads only (window closed -- ratification
# legally impossible thereafter); ratified dyads are untouched, deposits
# predating termination are completed events regardless of later status
# (a deposit AFTER termination is a review-listed error, event kept as
# recorded pending resolution -- world-truth discipline, addendum 4).
# addendum 16J: the cutoff masks BOTH final columns in analysis -- a deposit
# after the cutoff is a censored dyad (d_rat_window = NA), and an EIF after
# the cutoff means the instrument counts as not yet in force within the
# window (d_eif_window = NA, in_force_at_cutoff = 0). The final columns keep
# the world-truth dates.
d <- d %>%
  mutate(
    d_rat_window = if_else(!is.na(d_rat) & d_rat <= d_cutoff & flag_other_act == 0,
                           d_rat, as.Date(NA)),
    d_eif_window = if_else(!is.na(d_eif) & d_eif <= d_cutoff, d_eif, as.Date(NA)),
    in_force_at_cutoff = as.integer(!is.na(d_eif_window)),
    d_end = if_else(is.na(d_rat_window),
                    pmin(d_cutoff, coalesce(d_terminated, d_cutoff)),
                    d_rat_window),
    censor_class = case_when(
      status == 1 ~ NA_character_,
      !is.na(d_terminated) & d_terminated <= d_cutoff ~ "window_closed",
      TRUE ~ "cutoff"),
    dur_adopt = as.numeric(d_end - d_adopt) / 30.44,
    dur_sign = as.numeric(d_end - d_sign) / 30.44,
    dur_deadline = as.numeric(d_end - d_deadline) / 30.44,
    dur_eif_legacy = as.numeric(d_rat - d_eif) / 30.44
  )
eif_masked <- d %>% filter(!is.na(d_eif), d_eif > d_cutoff) %>%
  distinct(instrument_id, d_eif)
logit(sprintf("CUTOFF MASKING (addendum 16J), EIF: %d instrument(s) have d_eif_final after the cutoff %s%s -- kept in the data, counted as not yet in force within the analysis window.",
              nrow(eif_masked), d$d_cutoff[1],
              if (nrow(eif_masked)) paste0(" (", paste(sprintf("%s %s", eif_masked$instrument_id,
                                                              eif_masked$d_eif), collapse = "; "), ")") else ""))
# addendum 12: reclassification report, instrument by instrument (the
# censored-pair tallies shift legitimately; 00b re-baselines its gate on
# the cutoff + window_closed partition)
recl <- d %>%
  filter(censor_class %in% "window_closed", ineligible == 0) %>%
  count(instrument_id, d_terminated)
term_inst <- d %>% distinct(instrument_id, inst_status, d_terminated) %>%
  filter(inst_status %in% c("terminated", "expired"))
if (nrow(term_inst) > 0) {
  for (i in seq_len(nrow(recl)))
    logit(sprintf("Addendum 12: instrument %s -- %d unratified dyad(s) reclassified cutoff-censored -> window-closed (administratively censored at termination %s).",
                  recl$instrument_id[i], recl$n[i], recl$d_terminated[i]))
  logit(sprintf("Addenda 12/14A: %d terminated/expired instrument(s); %d dyad(s) reclassified cutoff-censored -> window-closed%s.",
                nrow(term_inst), sum(recl$n),
                if (any(is.na(term_inst$d_terminated)))
                  sprintf(" (%d terminated instrument(s) await d_terminated -- censoring inert for them until the date arrives; review list)",
                          sum(is.na(term_inst$d_terminated))) else ""))
}
# eif_lag_obs: unanimous = last pivotal deposit; subset rule = kth pivotal
# deposit once k_required is known
eif_obs <- d %>%
  filter(accession == 0, rat_type %in% c(1, 2)) %>%
  group_by(instrument_id) %>%
  summarise(
    eif_lag_obs = {
      rt <- first(rat_type); k <- first(k_required)
      sig <- first(signatory_defined) == 1
      ns <- first(n_signatories)
      dep <- sort(d_rat[!is.na(d_rat)])
      # addendum 6: for signatory-defined clauses the activating set is the
      # signatory list; the activating deposit is the n_signatories-th
      if (isTRUE(first(threshold_composite) == 1)) NA_real_   # addendum 11B
      else if (rt == 1 && sig && !is.na(ns) && length(dep) >= ns)
        as.numeric(first(d_eif) - dep[ns])
      else if (rt == 1 && !sig && length(dep) == n())
        as.numeric(first(d_eif) - max(dep))
      else if (rt == 2 && !is.na(k) && length(dep) >= k)
        as.numeric(first(d_eif) - dep[k])
      else NA_real_
    }, .groups = "drop")
d <- d %>% select(-any_of("eif_lag_obs")) %>% left_join(eif_obs, by = "instrument_id")

# d_eif_state re-derived after HP date corrections (R9 addendum 3A)
d <- d %>%
  mutate(d_eif_state = case_when(
    is.na(d_rat) ~ as.Date(NA),
    # addendum 9B: fixed-date variant of individual activation -- states
    # depositing before the clause-fixed floor are bound only at the floor
    rat_type == 4 & eif_trigger %in% "fixed_date_individual" & !is.na(d_eif) ~
      pmax(d_rat, d_eif),
    rat_type == 4 ~ d_rat,               # deposit_individual (addendum 5)
    is.na(d_eif) ~ as.Date(NA),
    d_rat <= d_eif ~ d_eif,
    # addendum 10A: post-collective-EIF depositor binds at d_rat +
    # eif_lag_late where the clause specifies it, else d_rat by convention
    !is.na(eif_lag_late) ~ d_rat + eif_lag_late,
    TRUE ~ d_rat
  ),
  eif_state_basis = case_when(
    is.na(d_eif_state) ~ NA_character_,
    rat_type %in% c(2, 3) & !is.na(d_eif) & d_rat > d_eif &
      is.na(eif_lag_late) ~ "convention",
    TRUE ~ "clause"
  ))

# --- R9 consistency validation (plan section 1) -----------------------------
logit("")
logit("--- R9 consistency validation ---")
inst <- d %>% distinct(instrument_id, .keep_all = TRUE)
# completeness (OUTSTANDING) checks run on the ESTIMATION sample: the
# class-excluded instruments carry no ratification trigger to code
inst_est <- inst %>% filter(in_estimation_sample == 1)
vcheck("d_sign <= d_adopt for all instruments",
       all(inst$d_sign <= inst$d_adopt, na.rm = TRUE), hard = TRUE)
vcheck("d_deadline >= d_sign where present",
       all(inst$d_deadline >= inst$d_sign, na.rm = TRUE),
       sprintf("%d deadlines recorded", sum(!is.na(inst$d_deadline))),
       hard = TRUE)
# R9 addendum: deadline_type validation
bad_vocab <- inst %>%
  filter(!is.na(deadline_type),
         !deadline_type %in% c("hard", "presumptive", "none"))
vcheck("deadline_type vocabulary is {hard, presumptive, none}",
       nrow(bad_vocab) == 0,
       if (nrow(bad_vocab)) paste("unrecognized:",
         paste(sprintf("%s='%s'", bad_vocab$instrument_id,
                       bad_vocab$deadline_type), collapse = ", ")) else "",
       hard = TRUE)
# R9 addendum 2: the iff rules now bind the INPUT columns (deadline_days,
# deadline_anchor), not the derived date
iff_viol <- inst %>%
  filter((!is.na(deadline_days) &
            (is.na(deadline_type) |
               !deadline_type %in% c("hard", "presumptive"))) |
           (!is.na(deadline_type) &
              deadline_type %in% c("hard", "presumptive") & is.na(deadline_days)))
vcheck("deadline_days non-missing iff deadline_type in {hard, presumptive}",
       nrow(iff_viol) == 0,
       if (nrow(iff_viol)) paste("violations:",
         paste(iff_viol$instrument_id, collapse = ", "))
       else sprintf("%d typed deadlines consistent",
                    sum(inst$deadline_type %in% c("hard", "presumptive"))),
       hard = TRUE)
anchor_iff <- inst %>%
  filter(xor(!is.na(deadline_days), !is.na(deadline_anchor)))
vcheck("deadline_anchor non-missing iff deadline_days non-missing",
       nrow(anchor_iff) == 0,
       if (nrow(anchor_iff)) paste("violations:",
         paste(anchor_iff$instrument_id, collapse = ", ")) else "",
       hard = TRUE)
anchor_vocab <- inst %>%
  filter(!is.na(deadline_anchor),
         !deadline_anchor %in% c("sign", "adopt", "other"))
vcheck("deadline_anchor vocabulary is {sign, adopt, other}",
       nrow(anchor_vocab) == 0,
       if (nrow(anchor_vocab)) paste("unrecognized:",
         paste(sprintf("%s='%s'", anchor_vocab$instrument_id,
                       anchor_vocab$deadline_anchor), collapse = ", ")) else "",
       hard = TRUE)
days_bad <- inst %>% filter(!is.na(deadline_days), deadline_days < 1)
vcheck("deadline_days >= 1 where present",
       nrow(days_bad) == 0,
       if (nrow(days_bad)) paste("violations:",
         paste(sprintf("%s (%d)", days_bad$instrument_id, days_bad$deadline_days),
               collapse = ", "))
       else sprintf("%d periods recorded", sum(!is.na(inst$deadline_days))),
       hard = TRUE)
vcheck("deadline_type coverage, estimation sample (blank = not yet coded, distinct from 'none')",
       all(!is.na(inst_est$deadline_type)),
       sprintf("%d of %d coded", sum(!is.na(inst_est$deadline_type)), nrow(inst_est)))
# presumptive x rat_type 1-3 co-occurrence: review list, NOT a gate failure
# (deferral clauses belong to lapse-of-time EIF instruments outside this
# sample; every instrument here is rat_type 1-3 by construction)
# addendum 14C amends addendum 1: presumptive is LEGITIMATE structure under
# rat_type 4 (per-state deferral is that class's design) -- the review flag
# now covers rat_type 1-3 only
presum <- inst_est %>%
  filter(deadline_type %in% "presumptive", rat_type %in% 1:3)
presum_rt4 <- inst %>%
  filter(deadline_type %in% "presumptive", rat_type == 4)
if (nrow(presum_rt4) > 0)
  logit(sprintf("Addendum 14C: %d presumptive-deadline rat_type 4 instrument(s) (%s) -- legitimate per the amended addendum-1 rule; NOT review-flagged.",
                nrow(presum_rt4), paste(presum_rt4$instrument_id, collapse = ", ")))
if (nrow(presum) > 0) {
  logit(sprintf("REVIEW (R9 addendum 1, as amended by 14C): %d presumptive-deadline instrument(s) on rat_type 1-3 -- flagged for HP review, excluded from the deadline robustness, reported in 04's footnote table: %s",
                nrow(presum), paste(presum$instrument_id, collapse = ", ")))
} else {
  logit("R9 addendum 1 (as amended by 14C): no presumptive-deadline instruments on rat_type 1-3.")
}
lag_chk <- inst %>%
  filter(!external_pivots %in% 1,   # addendum 7 exemption
         !is.na(eif_lag_clause), !is.na(eif_lag_obs)) %>%
  mutate(dev = abs(eif_lag_obs - eif_lag_clause)) %>%
  filter(dev > EIF_TOL)
vcheck("eif_lag_obs within tolerance of eif_lag_clause (pivotal set)",
       nrow(lag_chk) == 0,
       if (nrow(lag_chk)) paste("exceptions:",
                                paste(lag_chk$instrument_id, collapse = ", "))
       else sprintf("%d comparable instruments",
                    sum(!is.na(inst$eif_lag_clause) & !is.na(inst$eif_lag_obs))))
# R9 addendum 3A validations
# (addendum 16B: estimation sample only -- a class-excluded instrument has no
# pivotal set, so deposits after its lapse-of-time EIF are not violations)
eifstate_dy <- d %>%
  filter(in_estimation_sample == 1, rat_type == 1, accession == 0,
         signatory_defined != 1,
         !external_pivots %in% 1,   # addendum 7 exemption
         !is.na(d_eif_state), d_eif_state != d_eif)
eifstate_viol <- eifstate_dy %>% distinct(instrument_id)
vcheck("R9-3A: d_eif_state == d_eif on the rat_type 1 pivotal set (membership-defined; violations -> R6 review)",
       TRUE, sprintf("%d instrument(s) violate", nrow(eifstate_viol)))
# rat_type 2: exactly k_required deposits at/before d_eif - eif_lag_clause,
# within recording tolerance -> k must fall between the strict and loose
# boundary counts. Addendum 15C amends addendum 3: the EARLY-side tolerance
# widens from 7 to 14 days where eif_lag_clause >= 30 (CIL's execution-vs-
# receipt caveat bites harder on thirty-day clauses); the tolerance is
# ONE-DIRECTIONAL -- slippage makes deposits look early, never late, so the
# late side stays at 7 -- and a pivotal (first-k) deposit recorded after
# d_eif_final itself is never tolerated (separate check -> review).
k_at_eif <- d %>%
  filter(rat_type == 2, accession == 0, !external_pivots %in% 1,
         !threshold_composite %in% 1) %>%
  group_by(instrument_id) %>%
  summarise(k = first(k_required), lag = first(eif_lag_clause),
            boundary = first(d_eif) - first(coalesce(eif_lag_clause, NA_integer_)),
            tol_early = if_else(first(coalesce(eif_lag_clause, 0L)) >= 30, 14, 7),
            n_strict = sum(!is.na(d_rat) & d_rat <= boundary - tol_early),
            n_loose  = sum(!is.na(d_rat) & d_rat <= boundary + 7),
            kth_dep  = sort(d_rat[!is.na(d_rat)])[first(k_required)],
            d_eif1   = first(d_eif),
            .groups = "drop") %>%
  filter(!is.na(k), !is.na(lag)) %>%
  mutate(ok = k >= n_strict & k <= n_loose)
k_eif_viol <- k_at_eif %>% filter(!ok)
vcheck("R9-3A (tolerance per addendum 15C): exactly k_required deposits at/before d_eif - eif_lag_clause (early side -14d where lag >= 30, else -7d; late side +7d), rat_type 2",
       TRUE,
       sprintf("%d comparable; %d violation(s) -> review list",
               nrow(k_at_eif), nrow(k_eif_viol)))
k_late_dep <- k_at_eif %>%
  filter(!is.na(kth_dep), !is.na(d_eif1), kth_dep > d_eif1)
vcheck("addendum 15C: no pivotal (first-k) deposit postdates d_eif_final (never tolerated -> review)",
       TRUE, sprintf("%d violation(s)", nrow(k_late_dep)))
# R9 addendum 5: rat_type 4 conditionals. Exempt from the collective-lag
# validation above (no activating deposit exists); instead every deposit is
# self-activating: d_eif_state == d_rat.
rt4_lag_bad <- inst %>%
  filter(rat_type == 4,
         (!eif_trigger %in% "fixed_date_individual" &
            !is.na(eif_lag_clause) & eif_lag_clause != 0) |
           (eif_trigger %in% "fixed_date_individual" & !is.na(eif_lag_clause)))
vcheck("addendum 5/9B: eif_lag_clause = 0 for deposit_individual, BLANK for fixed_date_individual",
       nrow(rt4_lag_bad) == 0,
       if (nrow(rt4_lag_bad)) paste("violations:",
         paste(sprintf("%s (lag=%d)", rt4_lag_bad$instrument_id,
                       rt4_lag_bad$eif_lag_clause), collapse = ", "))
       else sprintf("%d rat_type 4 instrument(s)",
                    sum(inst$rat_type == 4)), hard = TRUE)
rt4_state_viol <- d %>%
  filter(rat_type == 4, !is.na(d_eif_state),
         (eif_trigger %in% "fixed_date_individual" &
            d_eif_state != pmax(d_rat, d_eif)) |
           (!eif_trigger %in% "fixed_date_individual" & d_eif_state != d_rat)) %>%
  distinct(instrument_id)
vcheck("addendum 5/9B: d_eif_state == d_rat (deposit) / max(d_rat, floor) (fixed-date) for rat_type 4 (violations -> review)",
       TRUE, sprintf("%d instrument(s) violate", nrow(rt4_state_viol)))
# addendum 10A: eif_lag_late only on rat_type 2/3 (violations -> review)
lag_late_stray <- inst %>%
  filter(!is.na(eif_lag_late), !rat_type %in% c(2, 3))
vcheck("addendum 10A: eif_lag_late only where rat_type in {2, 3} (violations -> review)",
       TRUE, sprintf("%d violation(s); %d value(s) coded",
                     nrow(lag_late_stray), sum(!is.na(inst$eif_lag_late))))
lag_late_neg <- inst %>% filter(!is.na(eif_lag_late), eif_lag_late < 0)
vcheck("addendum 10A: eif_lag_late >= 0 where present (0 = immediate)",
       nrow(lag_late_neg) == 0,
       if (nrow(lag_late_neg)) paste("violations:",
         paste(lag_late_neg$instrument_id, collapse = ", ")) else "",
       hard = TRUE)
# addendum 11A: parent_instrument
parent_bad_ref <- inst %>%
  filter(!is.na(parent_instrument),
         !parent_instrument %in% in_sample_ids)
vcheck("addendum 11A: parent_instrument references an in-corpus ID",
       nrow(parent_bad_ref) == 0,
       if (nrow(parent_bad_ref)) paste("violations:",
         paste(sprintf("%s -> %s", parent_bad_ref$instrument_id,
                       parent_bad_ref$parent_instrument), collapse = ", ")) else "",
       hard = TRUE)
# cycle check: walk the dependency graph from every gated instrument
pmap <- setNames(inst$parent_instrument, inst$instrument_id)
has_cycle <- function(id) {
  seen <- character(0)
  while (!is.na(id) && !is.null(id)) {
    if (id %in% seen) return(TRUE)
    seen <- c(seen, id)
    id <- unname(pmap[id])
    if (is.null(id)) id <- NA_character_
  }
  FALSE
}
cyc <- names(pmap)[!is.na(pmap)]
cyc <- cyc[vapply(cyc, has_cycle, logical(1))]
vcheck("addendum 11A: no cycles in the parent dependency graph",
       length(cyc) == 0,
       if (length(cyc)) paste("cycle through:", paste(cyc, collapse = ", "))
       else sprintf("%d gated instrument(s)", sum(!is.na(inst$parent_instrument))),
       hard = TRUE)
consent_before_parent <- d %>%
  filter(!is.na(parent_instrument), !is.na(d_rat), !is.na(d_parent_rat),
         d_rat < d_parent_rat) %>%
  select(instrument_id, member, d_rat, d_parent_rat)
vcheck("addendum 11A: consent on a gated instrument >= own parent-ratification date (violations -> review)",
       TRUE, sprintf("%d violation(s)", nrow(consent_before_parent)))
# addendum 11B: threshold_composite
comp_bad <- inst %>%
  filter(!is.na(threshold_composite), !threshold_composite %in% c(0, 1))
vcheck("addendum 11B: threshold_composite in {0, 1}",
       nrow(comp_bad) == 0,
       if (nrow(comp_bad)) paste("violations:",
         paste(comp_bad$instrument_id, collapse = ", ")) else "", hard = TRUE)
vcheck("addendum 11B: threshold_composite_note present where composite = 1",
       all(!is.na(inst$threshold_composite_note[inst$threshold_composite %in% 1])),
       sprintf("%d of %d noted",
               sum(!is.na(inst$threshold_composite_note[inst$threshold_composite %in% 1])),
               sum(inst$threshold_composite %in% 1)))
if (any(inst$threshold_composite %in% 1))
  logit(sprintf("addendum 11B: %d composite-threshold instrument(s) exempt from the kth-deposit eif_lag_obs derivation and boundary check; d_eif verified manually. Machine-readable sub-region grouping not yet coded -- the informational recompute is skipped (add the grouping to enable it).",
                sum(inst$threshold_composite %in% 1)))
# addendum 12: instrument status & termination censoring
bad_status <- inst %>%
  filter(!is.na(inst_status),
         !inst_status %in% c("in_force", "terminated", "not_yet_in_force",
                             "expired"))
vcheck("addenda 12/14A: inst_status vocabulary is {in_force, terminated, not_yet_in_force, expired}",
       nrow(bad_status) == 0,
       if (nrow(bad_status)) paste("unrecognized:",
         paste(sprintf("%s='%s'", bad_status$instrument_id,
                       bad_status$inst_status), collapse = ", ")) else "",
       hard = TRUE)
term_date_stray <- inst %>%
  filter(!is.na(d_terminated),
         !inst_status %in% c("terminated", "expired"))
vcheck("addenda 12/14A: d_terminated only where inst_status is terminated or expired",
       nrow(term_date_stray) == 0,
       if (nrow(term_date_stray)) paste("violations:",
         paste(term_date_stray$instrument_id, collapse = ", ")) else "",
       hard = TRUE)
# status-without-date is NOT a hard failure: the addendum routes it to the
# review list for HP's date hunt rather than guessing (censoring stays
# inert for the instrument until the date arrives)
term_date_missing <- inst %>%
  filter(inst_status %in% "terminated", is.na(d_terminated))
vcheck("addendum 12: d_terminated present for every terminated instrument (missing -> review, HP date hunt)",
       TRUE, sprintf("%d of %d terminated instrument(s) dated",
                     sum(inst$inst_status %in% "terminated" &
                           !is.na(inst$d_terminated)),
                     sum(inst$inst_status %in% "terminated")))
dep_after_term <- d %>%
  filter(!is.na(d_rat), !is.na(d_terminated), d_rat > d_terminated) %>%
  select(instrument_id, member, d_rat, d_terminated)
vcheck("addendum 12: no deposit postdates termination (violations -> review as data or supersession-date error)",
       TRUE, sprintf("%d violation(s)", nrow(dep_after_term)))
term_before_eif <- inst %>%
  filter(!is.na(d_terminated), !is.na(d_eif), d_terminated < d_eif) %>%
  select(instrument_id, d_terminated, d_eif)
vcheck("addendum 12: d_terminated >= d_eif_final where both exist (violations -> review; genuine cases are candidate not_yet_in_force-then-abandoned, case-by-case)",
       TRUE, sprintf("%d violation(s)", nrow(term_before_eif)))
# addendum 13A: accession_open
bad_acc_open <- inst %>%
  filter(!is.na(accession_open),
         !accession_open %in% c("open", "closed", "staged"))
vcheck("addendum 13A: accession_open vocabulary is {open, closed, staged}",
       nrow(bad_acc_open) == 0,
       if (nrow(bad_acc_open)) paste("unrecognized:",
         paste(sprintf("%s='%s'", bad_acc_open$instrument_id,
                       bad_acc_open$accession_open), collapse = ", ")) else "",
       hard = TRUE)
vcheck("addendum 13A: accession_open coded for every rat_type 3/4 instrument in the estimation sample (mandatory)",
       all(!is.na(inst_est$accession_open[inst_est$rat_type %in% 3:4])),
       sprintf("%d of %d coded",
               sum(!is.na(inst_est$accession_open[inst_est$rat_type %in% 3:4])),
               sum(inst_est$rat_type %in% 3:4)))
# closed coding vs recorded joiner deposits: contradiction -> review
# (joinership proxied by deposits beyond n_signatories or post-EIF deposits;
# clause coding itself is never inferred from observed joining)
closed_contra <- d %>%
  filter(accession_open %in% "closed", !is.na(d_rat)) %>%
  group_by(instrument_id) %>%
  summarise(ns = first(n_signatories), n_dep = n(),
            n_posteif = sum(!is.na(d_eif) & d_rat > d_eif + 7),
            .groups = "drop") %>%
  filter((!is.na(ns) & n_dep > ns) | n_posteif > 0)
vcheck("addendum 13A: no joiner-style deposits on closed-coded instruments (contradictions -> review)",
       TRUE, sprintf("%d contradiction(s)", nrow(closed_contra)))
staged_inst <- inst %>% filter(accession_open %in% "staged")
vcheck("addendum 13B: staged accession triggers coded in eif_note (risk entry stays at adoption until the trigger date is hand-coded; -> review)",
       TRUE, sprintf("%d staged instrument(s)", nrow(staged_inst)))
# addendum 14A/B/D validators
sunset_bad <- inst %>% filter(!is.na(sunset_years), sunset_years < 1)
vcheck("addendum 14A: sunset_years >= 1 where present",
       nrow(sunset_bad) == 0,
       if (nrow(sunset_bad)) paste("violations:",
         paste(sunset_bad$instrument_id, collapse = ", ")) else "",
       hard = TRUE)
vcheck("addendum 14A: derived/entered expiry dated for every expired instrument (underivable -> review)",
       TRUE, sprintf("%d expired instrument(s) without a derivable window close",
                     nrow(expired_undated)))
vcheck("addendum 14B: no legacy/verified d_eif on a not_yet_in_force instrument (contradictions -> review)",
       TRUE, sprintf("%d contradiction(s)", nrow(nyif_contra)))
modality_bad <- inst %>%
  filter(!is.na(deadline_modality),
         !deadline_modality %in% c("shall", "should"))
vcheck("addendum 14D: deadline_modality vocabulary is {shall, should}",
       nrow(modality_bad) == 0,
       if (nrow(modality_bad)) paste("unrecognized:",
         paste(sprintf("%s='%s'", modality_bad$instrument_id,
                       modality_bad$deadline_modality), collapse = ", ")) else "",
       hard = TRUE)
club_bad <- inst %>%
  filter(!is.na(parent_club_auth), !parent_club_auth %in% c(0, 1))
vcheck("addendum 14D: parent_club_auth in {0, 1} (blank = unexamined, not unauthorized)",
       nrow(club_bad) == 0,
       if (nrow(club_bad)) paste("violations:",
         paste(club_bad$instrument_id, collapse = ", ")) else "",
       hard = TRUE)
# addendum 9A: consent_act
bad_consent <- inst %>%
  filter(!is.na(consent_act),
         !consent_act %in% c("ratification", "notification", "mixed"))
vcheck("addendum 9A: consent_act vocabulary is {ratification, notification, mixed}",
       nrow(bad_consent) == 0,
       if (nrow(bad_consent)) paste("unrecognized:",
         paste(sprintf("%s='%s'", bad_consent$instrument_id,
                       bad_consent$consent_act), collapse = ", ")) else "",
       hard = TRUE)
vcheck("addendum 9A: consent_act explicitly coded for every estimation-sample instrument",
       all(!is.na(inst_est$consent_act)),
       sprintf("%d of %d coded", sum(!is.na(inst_est$consent_act)), nrow(inst_est)))
# addendum 9B: eif_trigger
bad_trig <- inst %>%
  filter(!is.na(eif_trigger),
         !eif_trigger %in% c("deposit_individual", "fixed_date_individual"))
vcheck("addendum 9B: eif_trigger vocabulary is {deposit_individual, fixed_date_individual}",
       nrow(bad_trig) == 0,
       if (nrow(bad_trig)) paste("unrecognized:",
         paste(sprintf("%s='%s'", bad_trig$instrument_id, bad_trig$eif_trigger),
               collapse = ", ")) else "", hard = TRUE)
trig_stray <- inst %>% filter(!is.na(eif_trigger), rat_type != 4)
vcheck("addendum 9B: eif_trigger only on rat_type 4 instruments",
       nrow(trig_stray) == 0,
       if (nrow(trig_stray)) paste("violations:",
         paste(trig_stray$instrument_id, collapse = ", ")) else "",
       hard = TRUE)
vcheck("addendum 9B: eif_trigger coded for every rat_type 4 instrument in the estimation sample",
       all(!is.na(inst_est$eif_trigger[inst_est$rat_type == 4])),
       sprintf("%d of %d coded",
               sum(!is.na(inst_est$eif_trigger[inst_est$rat_type == 4])),
               sum(inst_est$rat_type == 4)))
fixed_dl_bad <- inst %>%
  filter(eif_trigger %in% "fixed_date_individual",
         deadline_type %in% c("hard", "presumptive"))
vcheck("addendum 9B: fixed_date_individual carries deadline_type = none (commencement floor, not an obligation)",
       nrow(fixed_dl_bad) == 0,
       if (nrow(fixed_dl_bad)) paste("violations:",
         paste(fixed_dl_bad$instrument_id, collapse = ", ")) else "",
       hard = TRUE)
# launch cohort per fixed-date instrument: deposits at/before the floor
launch <- d %>%
  filter(rat_type == 4, eif_trigger %in% "fixed_date_individual",
         !is.na(d_eif)) %>%
  group_by(instrument_id) %>%
  summarise(floor_date = first(d_eif),
            launch_cohort = sum(!is.na(d_rat) & d_rat <= first(d_eif)),
            later = sum(!is.na(d_rat) & d_rat > first(d_eif)), .groups = "drop")
for (i in seq_len(nrow(launch)))
  logit(sprintf("addendum 9B: instrument %s launch cohort = %d member(s) deposited at/before the clause-fixed floor %s (%d thereafter).",
                launch$instrument_id[i], launch$launch_cohort[i],
                launch$floor_date[i], launch$later[i]))
# --- R9 addendum 6: signatory-denominator validations -----------------------
sig_bad_flag <- inst %>%
  filter(!is.na(signatory_defined), !signatory_defined %in% c(0, 1))
vcheck("addendum 6: signatory_defined in {0, 1}",
       nrow(sig_bad_flag) == 0,
       if (nrow(sig_bad_flag)) paste("violations:",
         paste(sig_bad_flag$instrument_id, collapse = ", ")) else "",
       hard = TRUE)
sig_ns_bad <- inst %>% filter(!is.na(n_signatories), n_signatories < 1)
vcheck("addendum 6: n_signatories >= 1 where present",
       nrow(sig_ns_bad) == 0,
       if (nrow(sig_ns_bad)) paste("violations:",
         paste(sig_ns_bad$instrument_id, collapse = ", ")) else "",
       hard = TRUE)
vcheck("addendum 6: n_signatories present for every signatory-defined instrument (mandatory)",
       all(!is.na(inst$n_signatories[inst$signatory_defined == 1])),
       sprintf("%d of %d filled",
               sum(!is.na(inst$n_signatories[inst$signatory_defined == 1])),
               sum(inst$signatory_defined == 1)))
sig_gt_m <- inst %>%
  filter(!is.na(n_signatories),
         n_signatories - coalesce(n_external, 0L) > members_at_adoption)
vcheck("addendum 6 (as amended by 7): ASEAN-side signatories (n_signatories - n_external) <= members_at_adoption (violations -> review)",
       TRUE, sprintf("%d violation(s)", nrow(sig_gt_m)))
# classification-rule suggestions (recodes flow through rat_type_corrected;
# never auto-fixed)
# addendum 16C: the pool is RECONCILED where n_signatories equals the members
# at adoption minus those whose act is an accession (63.1: Viet Nam's record
# is its accession protocol to the parent) -- informational line, no recode
# suggestion
acc_act_pre <- d %>%
  filter(accession_membership == 0, accession_act == 1) %>%
  group_by(instrument_id) %>%
  summarise(n_acc_act = n(), acc_act_members = paste(member, collapse = "/"),
            .groups = "drop")
sig_rt1_all <- inst %>%
  filter(signatory_defined == 1, rat_type == 1, !is.na(n_signatories),
         n_signatories < members_at_adoption) %>%
  left_join(acc_act_pre, by = "instrument_id") %>%
  mutate(n_acc_act = coalesce(n_acc_act, 0L),
         reconciled = n_acc_act > 0 & n_signatories == members_at_adoption - n_acc_act)
sig_rt1_recon <- sig_rt1_all %>% filter(reconciled)
sig_rt1_wrong <- sig_rt1_all %>% filter(!reconciled)
if (nrow(sig_rt1_recon) > 0)
  logit(sprintf("Addendum 16C (informational, in place of the 'should be rat_type 3' suggestion): pool reconciled on %s.",
                paste(sprintf("%s -- n_signatories %d = %d members at adoption minus %d accession-act member(s) (%s)",
                              sig_rt1_recon$instrument_id, sig_rt1_recon$n_signatories,
                              sig_rt1_recon$members_at_adoption, sig_rt1_recon$n_acc_act,
                              sig_rt1_recon$acc_act_members), collapse = "; ")))
sig_rt3_wrong <- inst %>%
  filter(signatory_defined == 1, rat_type == 3, !is.na(n_signatories),
         n_signatories == members_at_adoption)
vcheck("addendum 6: signatory-unanimous classification (rat_type 1 iff n_signatories = members_at_adoption; suggestions -> review)",
       TRUE, sprintf("%d rt1->rt3 and %d rt3->rt1 candidate recode(s)",
                     nrow(sig_rt1_wrong), nrow(sig_rt3_wrong)))
# signatory-defined pivotal set: deposits at/before d_eif (+7 days) should
# number n_signatories; post-EIF depositor dyads are candidate accession
# cases / data errors (identity of non-signatories is not observable from a
# count, so dyads are named via their deposit timing)
sig_count_viol <- d %>%
  filter(rat_type == 1, signatory_defined == 1, accession == 0,
         !external_pivots %in% 1,   # addendum 7 exemption
         !is.na(n_signatories)) %>%
  group_by(instrument_id) %>%
  summarise(ns = first(n_signatories),
            n_at_eif = sum(!is.na(d_rat) & d_rat <= first(d_eif) + 7),
            .groups = "drop") %>%
  filter(!is.na(ns), n_at_eif != ns)
vcheck("addendum 6: deposits at/before d_eif (+7 days) = n_signatories on signatory-defined rat_type 1 (violations -> review)",
       TRUE, sprintf("%d comparable violation(s)", nrow(sig_count_viol)))
sig_posteif_dyads <- d %>%
  filter(signatory_defined == 1, accession == 0, rat_type %in% c(1, 3),
         # addendum 13C: on open clubs, post-EIF deposits by non-roster
         # members are EXPECTED club growth (joiners = events), not
         # candidate errors; the closed-contradiction validator covers the
         # inverse case
         !accession_open %in% "open",
         !is.na(d_rat), !is.na(d_eif), d_rat > d_eif + 7) %>%
  select(instrument_id, member, d_rat, d_eif)
if (nrow(sig_posteif_dyads) > 0)
  logit(sprintf("addendum 6: %d post-EIF deposit dyad(s) on signatory-defined instruments -- candidate accession cases or data errors -> review list.",
                nrow(sig_posteif_dyads)))
if (any(inst$signatory_defined == 1 & inst$rat_type == 3 &
          !is.na(inst$n_signatories) &
          inst$n_signatories < inst$members_at_adoption))
  logit("addendum 6: rat_type 3 signatory-defined instruments with n_signatories < members_at_adoption -- non-signatory dyads carry the existing non-participant handling (censored, never at risk of ratifying).")
# --- R9 addendum 7: externally-pivotal instruments --------------------------
ext_bad_flag <- inst %>%
  filter(!is.na(external_pivots), !external_pivots %in% c(0, 1))
vcheck("addendum 7: external_pivots in {0, 1}",
       nrow(ext_bad_flag) == 0,
       if (nrow(ext_bad_flag)) paste("violations:",
         paste(ext_bad_flag$instrument_id, collapse = ", ")) else "",
       hard = TRUE)
# iff split by direction: a count on a non-external instrument is an
# inconsistency (hard); a missing count on an external instrument is pending
# collection (OUTSTANDING) -- e.g. 12.3, whose pool count the addendum itself
# marks as pending signature-block verification
ext_iff_hard <- inst %>%
  filter(!is.na(n_external), !external_pivots %in% 1)
vcheck("addendum 7: n_external only where external_pivots = 1",
       nrow(ext_iff_hard) == 0,
       if (nrow(ext_iff_hard)) paste("violations:",
         paste(ext_iff_hard$instrument_id, collapse = ", ")) else "",
       hard = TRUE)
vcheck("addendum 7: n_external present for every external_pivots = 1 instrument",
       all(!is.na(inst$n_external[inst$external_pivots %in% 1])),
       sprintf("%d of %d filled",
               sum(!is.na(inst$n_external[inst$external_pivots %in% 1])),
               sum(inst$external_pivots %in% 1)))
ext_n_bad <- inst %>% filter(!is.na(n_external), n_external < 1)
vcheck("addendum 7: n_external >= 1 where present",
       nrow(ext_n_bad) == 0,
       if (nrow(ext_n_bad)) paste("violations:",
         paste(ext_n_bad$instrument_id, collapse = ", ")) else "",
       hard = TRUE)
vcheck("addendum 7: external_pivots explicitly coded (0/1) for every estimation-sample instrument",
       all(!is.na(inst_est$external_pivots)),
       sprintf("%d of %d coded", sum(!is.na(inst_est$external_pivots)), nrow(inst_est)))
# informational ASEAN-side gap (exempt instruments): the activating deposit
# may belong to a non-ASEAN state, so this is reported, never flagged
ext_gap <- d %>%
  filter(external_pivots %in% 1, accession == 0, !is.na(d_eif)) %>%
  group_by(instrument_id) %>%
  summarise(last_asean = suppressWarnings(max(d_rat, na.rm = TRUE)),
            gap_days = as.numeric(first(d_eif) - last_asean), .groups = "drop") %>%
  filter(is.finite(gap_days))
for (i in seq_len(nrow(ext_gap)))
  logit(sprintf("addendum 7 (informational): instrument %s ASEAN-side gap: d_eif minus last ASEAN pivotal deposit = %+d days (activating deposit may be a non-ASEAN state; not a discrepancy).",
                ext_gap$instrument_id[i], ext_gap$gap_days[i]))
# phantom-entry check on pool-defined instruments: accession dyads exceed the
# pool slots available to future ASEAN members (asean_pool - members_at_adoption)
# (addendum 16C: membership-based accessions only -- an accession-typed act by
# a member already in ASEAN at adoption is not a future-member slot)
phantom <- d %>%
  filter(signatory_defined == 1 | external_pivots %in% 1, accession_membership == 1) %>%
  group_by(instrument_id) %>%
  mutate(asean_pool = first(activating_set_n) - coalesce(first(n_external), 0L),
         slots = pmax(0L, asean_pool - first(members_at_adoption)),
         n_acc = n()) %>%
  ungroup() %>%
  filter(n_acc > slots) %>%
  select(instrument_id, member, status, d_rat, flag_r1, slots, n_acc, act_type,
         d_rat_source, verified_absent)
vcheck("addendum 7: no phantom dyads on pool-defined instruments (violations -> review)",
       TRUE, sprintf("%d phantom dyad(s), of which %d carry ratification records",
                     nrow(phantom),
                     sum(phantom$flag_r1 == 1 | !is.na(phantom$d_rat))))
# R9 addendum 4: eif_lag_clause non-missing iff eif_class is a deposit_*
# class. Filled-on-non-deposit is a hard inconsistency; missing-on-deposit
# is completeness (OUTSTANDING).
if (!is.null(te)) {
  inst_ec <- inst %>%
    left_join(te %>% select(instrument_id, te_class = eif_class),
              by = "instrument_id")
  lag_on_nondeposit <- inst_ec %>%
    filter(!is.na(eif_lag_clause), !is.na(te_class),
           !te_class %in% DEPOSIT_MAP)
  vcheck("addendum 4: eif_lag_clause only on deposit_* instruments",
         nrow(lag_on_nondeposit) == 0,
         if (nrow(lag_on_nondeposit)) paste("violations:",
           paste(lag_on_nondeposit$instrument_id, collapse = ", ")) else "",
         hard = TRUE)
  vcheck("addendum 4: eif_lag_clause coverage among deposit_* instruments",
         all(!is.na(inst_ec$eif_lag_clause[inst_ec$te_class %in% DEPOSIT_MAP])),
         sprintf("%d of %d filled",
                 sum(!is.na(inst_ec$eif_lag_clause[inst_ec$te_class %in% DEPOSIT_MAP])),
                 sum(inst_ec$te_class %in% DEPOSIT_MAP)))
}
r5_left <- d %>% filter(flag_r5 == 1)
vcheck("d_rat >= d_sign for all dyads (R5 test)",
       nrow(d %>% filter(!is.na(d_rat), d_rat < d_sign)) == nrow(r5_left),
       sprintf("%d unresolved pre-adoption dyads remain excluded", nrow(r5_left)),
       hard = TRUE)
vcheck("k_required present for every (effective) rat_type 2 instrument (R7)",
       all(!is.na(inst_est$k_required[inst_est$rat_type == 2])),
       sprintf("%d of %d filled",
               sum(!is.na(inst_est$k_required[inst_est$rat_type == 2])),
               sum(inst_est$rat_type == 2)))
k_stray_inst <- inst %>% filter(k_stray == 1)
if (nrow(k_stray_inst) > 0)
  logit(sprintf("REVIEW (R7): k_required entered for %d non-subset instrument(s) -- ignored (k is defined only for rat_type 2): %s",
                nrow(k_stray_inst),
                paste(sprintf("%s (rat_type %d)", k_stray_inst$instrument_id,
                              k_stray_inst$rat_type), collapse = ", ")))
k_bad <- inst %>%
  filter(!is.na(k_required),
         k_required < 2 | k_required > members_at_adoption)
vcheck("k_required within [2, members_at_adoption] where present",
       nrow(k_bad) == 0,
       if (nrow(k_bad)) paste("violations:",
         paste(sprintf("%s (k=%d, m=%d)", k_bad$instrument_id, k_bad$k_required,
                       k_bad$members_at_adoption), collapse = ", "))
       else sprintf("%d k values in range", sum(!is.na(inst$k_required))),
       hard = TRUE)
k_unexp <- inst %>%
  filter(!is.na(k_required), !k_required %in% c(2, 3, 5, 6, 7))
if (nrow(k_unexp) > 0)
  logit(sprintf("REVIEW (R7): k value(s) outside the expected clause-text set {2,3,5,6,7} -- kept, please confirm: %s",
                paste(sprintf("%s (k=%d)", k_unexp$instrument_id,
                              k_unexp$k_required), collapse = ", ")))
vcheck("no rows with status = 1 and missing d_rat (R1)",
       sum(d$status == 1 & is.na(d$d_rat)) == 0,
       sprintf("%d flag_r1 dyads still censored-at-cutoff", sum(d$flag_r1)),
       hard = TRUE)
vcheck("instrument_name coverage",
       all(!is.na(inst$instrument_name)),
       sprintf("%d of %d named", sum(!is.na(inst$instrument_name)), nrow(inst)))

# --- R9 addendum 3B: eif_class over the full master corpus ------------------
eif_mismatch <- eif_stray <- eif_nonestated <- tibble(instrument_id = character(0))
eifB_supplied <- !is.null(te) && n_in[["eif_class_hp"]] > 0
if (is.null(te)) {
  logit("R9-3B: template predates addendum 3 (no eif_class_master sheet) -- Part B skipped; regenerate via 00a.")
} else {
  bad_ec <- te %>% filter(!is.na(eif_class), !eif_class %in% EIF_CLASSES)
  vcheck("R9-3B: eif_class vocabulary", nrow(bad_ec) == 0,
         if (nrow(bad_ec)) paste("unrecognized:",
           paste(sprintf("%s='%s'", bad_ec$instrument_id, bad_ec$eif_class),
                 collapse = ", ")) else "", hard = TRUE)
  # in-sample consistency + stray deposit_* are meaningful on current values
  # whether or not HP has touched the sheet yet
  # (class-excluded instruments are not mismatches: their legacy rat_type is
  # simply no longer the operative coding -- addendum 16B)
  eif_mismatch <- te %>%
    select(instrument_id, eif_class) %>%   # te has its own rat_type column; use d's
    filter(instrument_id %in% in_sample_ids, eif_class %in% DEPOSIT_MAP) %>%
    left_join(d %>% distinct(instrument_id, rat_type), by = "instrument_id") %>%
    filter(eif_class != DEPOSIT_MAP[as.character(rat_type)])
  vcheck("R9-3B: in-sample eif_class consistent with rat_type (mismatch -> review)",
         TRUE, sprintf("%d mismatch(es)", nrow(eif_mismatch)))
  eif_stray <- te %>%
    filter(!instrument_id %in% in_sample_ids,
           eif_class %in% DEPOSIT_MAP)
  vcheck("R9-3B: no deposit_* class outside the ratification sample (candidate omissions -> review)",
         TRUE, sprintf("%d candidate omission(s)", nrow(eif_stray)))
  if (!eifB_supplied) {
    logit("R9-3B: only the in-sample prefill is present (no out-of-sample classifications yet) -- eif_class not merged; awaiting HP.")
  } else {
    vcheck("R9-3B: eif_class coverage over the master corpus",
           all(!is.na(te$eif_class)),
           sprintf("%d of %d classified", sum(!is.na(te$eif_class)), nrow(te)))
    eif_nonestated <- te %>% filter(eif_class %in% "none_stated")
    if (nrow(eif_nonestated) > 0)
      logit(sprintf("R9-3B: %d instrument(s) classified none_stated -- listed for HP double-check: %s",
                    nrow(eif_nonestated),
                    paste(eif_nonestated$instrument_id, collapse = ", ")))
    saveRDS(te %>% select(instrument_id, eif_class, eif_note),
            "data/eif_class_master.rds")
    logit(sprintf("R9-3B: master eif_class saved to data/eif_class_master.rds (%d classified of %d) -- consumed by 01's scope table. (The class is joined to the dyad data earlier, addendum 16B.)",
                  sum(!is.na(te$eif_class)), nrow(te)))
  }
}

# =============================================================================
# R9 addendum 16, Parts A / B / D / E: registry, validators, crosswalk,
# note pointers, lineage. Everything here is read-only against the template.
# =============================================================================
dir.create("output/review", showWarnings = FALSE, recursive = TRUE)
dir.create("data/crosswalk", showWarnings = FALSE, recursive = TRUE)
id_num <- function(x) suppressWarnings(as.numeric(x))

# --- Part D validator 1: legacy_eif_equals_deadline (informational) -----------
leg_eq_dl <- inst %>%
  filter(deadline_type %in% "hard", !is.na(d_deadline), !is.na(d_eif_orig),
         d_eif_orig == d_deadline) %>%
  select(instrument_id, d_sign, deadline_days, d_deadline, d_eif_orig, d_eif_final)
A16_DL_EXPECTED <- c("61.2", "61.3", "61.4", "61.5", "61.7", "61.8", "61.9", "63.1")
logit(sprintf("Addendum 16D validator 1 (legacy_eif_equals_deadline, informational): on %d hard-deadline instrument(s) the legacy d_eif equals d_sign + deadline_days, i.e. the legacy file recorded the clause DEADLINE as the EIF date: %s. Expected 'not later than <date>' family %s; expected-but-absent: %s; additional (the 180-day cap family found earlier): %s.",
              nrow(leg_eq_dl), paste(leg_eq_dl$instrument_id, collapse = ", "),
              paste(A16_DL_EXPECTED, collapse = ", "),
              if (length(setdiff(A16_DL_EXPECTED, leg_eq_dl$instrument_id)))
                paste(setdiff(A16_DL_EXPECTED, leg_eq_dl$instrument_id), collapse = ", ") else "none",
              if (length(setdiff(leg_eq_dl$instrument_id, A16_DL_EXPECTED)))
                paste(setdiff(leg_eq_dl$instrument_id, A16_DL_EXPECTED), collapse = ", ") else "none"))

# --- Part D validator 2: day-month swap test ----------------------------------
swap_dm <- function(x) {
  dd <- as.integer(format(x, "%d")); mm <- as.integer(format(x, "%m"))
  out <- suppressWarnings(as.Date(sprintf("%s-%02d-%02d", format(x, "%Y"), dd, mm),
                                  format = "%Y-%m-%d"))
  out[is.na(x) | dd > 12 | dd == mm] <- as.Date(NA)
  out
}
# expected order: early <= late. Would swapping day and month in either date
# restore it?
swap_note <- function(early, late, early_lab, late_lab) {
  se <- swap_dm(early); sl <- swap_dm(late)
  ifelse(!is.na(se) & !is.na(late) & se <= late,
         sprintf(" [day-month swap test: reading %s as %s resolves it]", early_lab, se),
         ifelse(!is.na(sl) & !is.na(early) & early <= sl,
                sprintf(" [day-month swap test: reading %s as %s resolves it]", late_lab, sl),
                " [day-month swap test: no swap resolves it]"))
}
adopt_swaps <- inst %>%
  filter(!is.na(d_adopt_orig), d_adopt != d_adopt_orig) %>%
  mutate(is_swap = !is.na(swap_dm(d_adopt_orig)) & swap_dm(d_adopt_orig) == d_adopt) %>%
  select(instrument_id, d_adopt_orig, d_adopt, is_swap)
logit(sprintf("Addendum 16D validator 2 (day-month swap): %d adoption date(s) corrected through d_adopt_confirmed, of which %d are exact day-month swaps of the legacy date: %s.",
              nrow(adopt_swaps), sum(adopt_swaps$is_swap),
              paste(sprintf("%s (%s -> %s%s)", adopt_swaps$instrument_id, adopt_swaps$d_adopt_orig,
                            adopt_swaps$d_adopt, ifelse(adopt_swaps$is_swap, ", swap", "")),
                    collapse = "; ")))
master_swap <- inst %>%
  filter(!is.na(d_adopt_master), d_adopt != d_adopt_master) %>%
  mutate(swap_resolves = (!is.na(swap_dm(d_adopt)) & swap_dm(d_adopt) == d_adopt_master) |
           (!is.na(swap_dm(d_adopt_master)) & swap_dm(d_adopt_master) == d_adopt)) %>%
  select(instrument_id, d_adopt, d_adopt_master, swap_resolves)

# --- Part D validator 3: date-typed cells --------------------------------------
if (is.null(date_issues))
  date_issues <- data.frame(sheet = character(0), column = character(0),
                            cell = character(0), key = character(0),
                            raw = character(0), kind = character(0))
date_errors <- date_issues[date_issues$kind != "placeholder", , drop = FALSE]
date_placeholders <- date_issues[date_issues$kind == "placeholder", , drop = FALSE]
write.csv(date_issues, "output/review/date_cell_issues.csv", row.names = FALSE)
compress_cells <- function(x) {
  if (!length(x)) return("")
  col <- sub("[0-9]+$", "", x); row <- as.integer(sub("^[A-Z]+", "", x))
  paste(vapply(split(row, col), function(r) {
    r <- sort(r); brk <- c(0, which(diff(r) != 1), length(r))
    paste(vapply(seq_len(length(brk) - 1), function(i) {
      a <- r[brk[i] + 1]; b <- r[brk[i + 1]]
      if (a == b) as.character(a) else paste0(a, "-", b)
    }, character(1)), collapse = ",")
  }, character(1)) %>% {paste0(names(.), "[", ., "]")}, collapse = "; ")
}
vcheck("addendum 16D validator 3: every HP-input date cell is date-typed (an error is cell-level: listed, not read, merge continues)",
       TRUE,
       sprintf("%d error cell(s)%s; %d placeholder cell(s) read as blank%s",
               nrow(date_errors),
               if (nrow(date_errors)) paste0(" -- ", paste(sprintf("%s!%s (%s: '%s')", date_errors$sheet,
                                                                  date_errors$cell, date_errors$kind,
                                                                  date_errors$raw), collapse = "; ")) else "",
               nrow(date_placeholders),
               if (nrow(date_placeholders)) paste0(" -- ",
                 paste(vapply(split(date_placeholders, paste(date_placeholders$sheet, date_placeholders$column)),
                              function(g) sprintf("%s!%s %s = '%s'", g$sheet[1], g$column[1],
                                                  compress_cells(g$cell),
                                                  paste(unique(g$raw), collapse = "/")),
                              character(1)), collapse = "; ")) else ""))

# --- Part D validator 4: lapse arithmetic on excluded rows (informational) -----
lapse <- inst %>%
  filter(class_excluded %in% c("auto_lapse", "auto_deferral")) %>%
  mutate(eif_ref = coalesce(d_eif_verified, d_eif_orig),
         gap_days = as.numeric(eif_ref - d_sign),
         n_days = coalesce(as.numeric(deadline_days), 30 * round(gap_days / 30)),
         n_src = if_else(!is.na(deadline_days), "deadline_days", "inferred (nearest 30)"),
         by_days = !is.na(eif_ref) & !is.na(n_days) & eif_ref == d_sign + n_days,
         by_months = !is.na(eif_ref) & !is.na(n_days) & n_days %% 30 == 0 &
           eif_ref == add_with_rollback(d_sign, months(as.integer(coalesce(n_days, 0) / 30))),
         arithmetic = case_when(is.na(eif_ref) ~ "no EIF on record",
                                by_days & by_months ~ "N days and N/30 calendar months agree",
                                by_days ~ "N days",
                                by_months ~ "N/30 calendar months",
                                TRUE ~ "neither (fixed date or other)")) %>%
  select(instrument_id, class_excluded, d_sign, eif_ref, gap_days, n_days,
         n_src, arithmetic)
write.csv(lapse, "output/review/lapse_arithmetic.csv", row.names = FALSE)
logit(sprintf("Addendum 16D validator 4 (lapse arithmetic on excluded rows, informational; N days OR N/30 calendar months accepted): %s.",
              paste(sprintf("%s %s", lapse$instrument_id,
                            sub("N/30 calendar months", "calendar months",
                                sub(" agree", "", lapse$arithmetic))), collapse = "; ")))

# --- Part D validator 5: duplicate deposit blocks (legacy dates) ----------------
blk <- d %>% filter(!is.na(d_rat_orig)) %>% select(instrument_id, member, d_rat_orig)
blk_n <- blk %>% count(instrument_id, name = "n_dated")
dup_blocks <- blk %>%
  inner_join(blk, by = c("member", "d_rat_orig"), suffix = c("_a", "_b"),
             relationship = "many-to-many") %>%
  filter(id_num(instrument_id_a) < id_num(instrument_id_b)) %>%
  count(instrument_id_a, instrument_id_b, name = "n_common") %>%
  left_join(blk_n, by = c("instrument_id_a" = "instrument_id")) %>%
  rename(n_dated_a = n_dated) %>%
  left_join(blk_n, by = c("instrument_id_b" = "instrument_id")) %>%
  rename(n_dated_b = n_dated) %>%
  filter(n_common >= 5 | (n_common >= 3 & n_common == pmin(n_dated_a, n_dated_b))) %>%
  left_join(inst %>% select(instrument_id, adopt_a = d_adopt),
            by = c("instrument_id_a" = "instrument_id")) %>%
  left_join(inst %>% select(instrument_id, adopt_b = d_adopt),
            by = c("instrument_id_b" = "instrument_id")) %>%
  mutate(years_apart = round(abs(as.numeric(adopt_b - adopt_a)) / 365.25, 1),
         class = if_else(years_apart <= 1, "informational (signed within a year: siblings ratified together)",
                         "REVIEW (signed more than a year apart)")) %>%
  arrange(desc(years_apart))
write.csv(dup_blocks, "output/review/duplicate_deposit_blocks.csv", row.names = FALSE)
dup_review <- dup_blocks %>% filter(years_apart > 1)
logit(sprintf("Addendum 16D validator 5 (duplicate deposit blocks, legacy dates; >= 5 common members or all dated dyads): %d pair(s) -- %d informational (signed within a year), %d REVIEW (more than a year apart): %s.",
              nrow(dup_blocks), sum(dup_blocks$years_apart <= 1), nrow(dup_review),
              if (nrow(dup_review)) paste(sprintf("%s (%s) vs %s (%s): %d common of %d/%d",
                                                  dup_review$instrument_id_a, format(dup_review$adopt_a, "%Y"),
                                                  dup_review$instrument_id_b, format(dup_review$adopt_b, "%Y"),
                                                  dup_review$n_common, dup_review$n_dated_a,
                                                  dup_review$n_dated_b), collapse = "; ") else "none"))

# --- Part B: class words in the notes vs the master class -----------------------
class_note <- ti %>%
  transmute(instrument_id = as.character(instrument_id),
            note_class = case_when(grepl("auto_lapse", notes, ignore.case = TRUE) ~ "auto_lapse",
                                   grepl("auto_deferral", notes, ignore.case = TRUE) ~ "auto_deferral",
                                   TRUE ~ NA_character_)) %>%
  filter(!is.na(note_class)) %>%
  left_join(inst %>% select(instrument_id, eif_class), by = "instrument_id") %>%
  filter(is.na(eif_class) | eif_class != note_class)
vcheck("addendum 16B: class word in the instruments notes agrees with the master class (the note is a marker, never parsed; mismatch -> review)",
       TRUE, sprintf("%d mismatch(es)", nrow(class_note)))

# --- Part B: reverse check -- master deposit_* rows with no dyad data ------------
master_without_dyads <- if (is.null(te)) tibble(instrument_id = character(0)) else
  te %>% filter(eif_class %in% DEPOSIT_MAP, !instrument_id %in% in_sample_ids) %>%
  select(instrument_id, title, doc_type, adoption_year, eif_class, eif_note)
write.csv(master_without_dyads, "output/review/master_without_dyads.csv", row.names = FALSE)
A16_REVERSE_KNOWN <- c("62.1", "74.2")
logit(sprintf("Addendum 16B reverse check: %d master row(s) carry a deposit_* class but have no rows in the dyad data (output/review/master_without_dyads.csv; R10 targets, not HP entry)%s. Known cases %s: %s.",
              nrow(master_without_dyads),
              if (nrow(master_without_dyads)) paste0(": ", paste(master_without_dyads$instrument_id, collapse = ", ")) else "",
              paste(A16_REVERSE_KNOWN, collapse = " and "),
              if (all(A16_REVERSE_KNOWN %in% master_without_dyads$instrument_id)) "both listed"
              else if (is.null(te)) "no master sheet"
              else paste0("NOT listed -- their master class is ",
                          paste(sprintf("%s = %s", A16_REVERSE_KNOWN,
                                        coalesce(te$eif_class[match(A16_REVERSE_KNOWN, te$instrument_id)], "blank")),
                                collapse = ", "),
                          " (the check keys on a deposit_* class; they will list once classed)")))

# --- Part A: portal crosswalk -----------------------------------------------------
SEED_PATH <- "data/crosswalk/portal_seed.csv"
seed <- if (file.exists(SEED_PATH))
  read.csv(SEED_PATH, colClasses = "character", na.strings = "", encoding = "UTF-8",
           stringsAsFactors = FALSE) %>% as_tibble() else
  tibble(instrument_id = character(0), portal_id = character(0),
         portal_detail_id = character(0), d_adopt = character(0),
         short_title = character(0), basis = character(0))
# the detail-page id (the n in /agreement/detail/<n>.html) comes from the seed
# and, where HP recorded a status source as a portal address, from that cell
# (read without regard to letter case). A cell that cites more than one
# detail page gives no id: which page is the instrument's is HP's to say
DETAIL_RX <- "agreement\\.asean\\.org/agreement/detail/[0-9]+"
detail_ids_in <- function(x) lapply(as.character(x), function(v) {
  if (is.na(v)) return(character(0))
  unique(sub("^.*/", "", regmatches(v, gregexpr(DETAIL_RX, v, ignore.case = TRUE))[[1]]))
})
one_detail_id <- function(x) vapply(detail_ids_in(x), function(v) if (length(v) == 1) v else NA_character_, character(1))
xw_detail_multi <- inst %>%
  transmute(instrument_id, pages = vapply(detail_ids_in(inst_status_source), paste, character(1), collapse = ", "),
            n_pages = lengths(detail_ids_in(inst_status_source))) %>%
  filter(n_pages > 1)
xw <- seed %>%
  transmute(instrument_id, portal_id_seed = portal_id, detail_id_seed = portal_detail_id,
            d_adopt_seed = d_adopt, short_title, seed_basis = basis) %>%
  full_join(inst %>% transmute(instrument_id, portal_id_hp = portal_id,
                               detail_id_hp = one_detail_id(inst_status_source),
                               in_dyad_file = TRUE, d_adopt_corpus = as.character(d_adopt)),
            by = "instrument_id") %>%
  mutate(in_dyad_file = coalesce(in_dyad_file, FALSE),
         portal_detail_id = coalesce(detail_id_seed, detail_id_hp),
         detail_id_source = case_when(
           !is.na(detail_id_seed) & !is.na(detail_id_hp) & detail_id_seed == detail_id_hp ~ "seed and HP status source",
           !is.na(detail_id_seed) & !is.na(detail_id_hp) ~ "seed (HP status source DISAGREES)",
           !is.na(detail_id_seed) ~ "seed",
           !is.na(detail_id_hp) ~ "HP status source",
           TRUE ~ NA_character_),
         agreement = case_when(
           is.na(portal_id_seed) & is.na(portal_id_hp) ~ "unmatched",
           is.na(portal_id_seed) ~ "HP cell only",
           is.na(portal_id_hp) ~ if_else(in_dyad_file, "seed only (HP cell blank)",
                                         "seed only (not in the dyad file)"),
           id_num(portal_id_seed) == id_num(portal_id_hp) ~ "agree",
           TRUE ~ "DISAGREE"),
         # HP's cells are numeric: 20.10 is stored as 20.1 -- the seed's text
         # value is canonical where both exist and agree numerically
         trailing_zero_lost = agreement == "agree" & portal_id_seed != portal_id_hp,
         portal_id = coalesce(portal_id_seed, portal_id_hp),
         adopt_date_agrees = is.na(d_adopt_seed) | is.na(d_adopt_corpus) |
           d_adopt_seed == d_adopt_corpus) %>%
  arrange(id_num(instrument_id))
write.csv(xw %>% select(instrument_id, portal_id, portal_detail_id, detail_id_source, portal_id_seed,
                        portal_id_hp, agreement, trailing_zero_lost, in_dyad_file,
                        d_adopt_seed, d_adopt_corpus, adopt_date_agrees, short_title,
                        seed_basis),
          "data/crosswalk/portal_crosswalk.csv", row.names = FALSE, na = "")
xw_disagree <- xw %>% filter(agreement == "DISAGREE")
xw_tz <- xw %>% filter(trailing_zero_lost)
xw_adopt <- xw %>% filter(!adopt_date_agrees)
xw_detail_dis <- xw %>% filter(grepl("DISAGREES", detail_id_source))
# one detail page belongs to one instrument: an id on file for two is sent to review
xw_detail_shared <- xw %>% filter(!is.na(portal_detail_id)) %>% group_by(portal_detail_id) %>% filter(n() > 1) %>%
  summarise(instruments = paste(instrument_id, collapse = ", "), .groups = "drop")
if (nrow(xw_detail_multi) + nrow(xw_detail_shared) > 0)
  logit(sprintf("Detail-page ids to review: %d status-source cell(s) cite more than one detail page (no id taken%s); %d id(s) are on file for more than one instrument%s.",
                nrow(xw_detail_multi),
                if (nrow(xw_detail_multi)) paste0(": ", paste(sprintf("%s (%s)", xw_detail_multi$instrument_id, xw_detail_multi$pages), collapse = "; ")) else "",
                nrow(xw_detail_shared),
                if (nrow(xw_detail_shared)) paste0(": ", paste(sprintf("detail %s = %s", xw_detail_shared$portal_detail_id, xw_detail_shared$instruments), collapse = "; ")) else ""))
logit(sprintf("Detail-page ids (portal_detail_id): %d on file -- %d from the seed (%d of them also in HP's inst_status_source cell, all agreeing: %s), %d from HP's inst_status_source cell alone (%s); %d instrument(s) with a portal number have none (%s).",
              sum(!is.na(xw$portal_detail_id)), sum(!is.na(xw$detail_id_seed)),
              sum(xw$detail_id_source %in% "seed and HP status source"),
              if (nrow(xw_detail_dis)) paste("NO --", paste(xw_detail_dis$instrument_id, collapse = ", ")) else "yes",
              sum(xw$detail_id_source %in% "HP status source"),
              paste(sprintf("%s = %s", xw$instrument_id[xw$detail_id_source %in% "HP status source"],
                            xw$portal_detail_id[xw$detail_id_source %in% "HP status source"]), collapse = ", "),
              sum(!is.na(xw$portal_id) & is.na(xw$portal_detail_id)),
              paste(xw$instrument_id[!is.na(xw$portal_id) & is.na(xw$portal_detail_id)], collapse = ", ")))
logit(sprintf("Addendum 16A crosswalk: seed %d pair(s) (%d with portal_detail_id); HP portal_id cells %d; agree %d, DISAGREE %d (review; never overwritten), HP-only %d, seed-only %d; trailing zero lost in %d numeric HP cell(s) (%s); seed/corpus adoption dates differ on %d (%s). Derived file data/crosswalk/portal_crosswalk.csv.",
              nrow(seed), sum(!is.na(seed$portal_detail_id)), sum(!is.na(inst$portal_id)),
              sum(xw$agreement == "agree"), nrow(xw_disagree),
              sum(xw$agreement == "HP cell only"), sum(grepl("^seed only", xw$agreement)),
              nrow(xw_tz),
              if (nrow(xw_tz)) paste(sprintf("%s: cell %s, seed %s", xw_tz$instrument_id,
                                             xw_tz$portal_id_hp, xw_tz$portal_id_seed), collapse = "; ") else "none",
              nrow(xw_adopt),
              if (nrow(xw_adopt)) paste(sprintf("%s seed %s vs corpus %s", xw_adopt$instrument_id,
                                                xw_adopt$d_adopt_seed, xw_adopt$d_adopt_corpus), collapse = "; ") else "none"))
d <- d %>%
  select(-any_of(c("portal_id_seed", "portal_detail_id"))) %>%
  left_join(xw %>% select(instrument_id, portal_id_seed, portal_detail_id,
                          portal_id_canonical = portal_id), by = "instrument_id") %>%
  mutate(portal_id_hp = portal_id, portal_id = portal_id_canonical) %>%
  select(-portal_id_canonical)

# --- Part F support: family and AFAS track -------------------------------------------
# parent_family = the integer part of the corpus ID; the AFAS track is read
# from the title ("Air Transport Services" -> air, "Financial Services" ->
# finance, general otherwise). Unnamed instruments fall back on the seed title.
fam_title <- coalesce(inst$instrument_name,
                      seed$short_title[match(inst$instrument_id, seed$instrument_id)])
fam_tbl <- tibble(
  instrument_id = inst$instrument_id,
  parent_family = floor(id_num(inst$instrument_id)),
  title_any = fam_title) %>%
  mutate(afas_track = case_when(
    parent_family != 61 ~ NA_character_,
    grepl("Air Transport Services", title_any, ignore.case = TRUE) ~ "air",
    grepl("Financial Services", title_any, ignore.case = TRUE) ~ "finance",
    TRUE ~ "general"))
d <- d %>%
  select(-any_of(c("parent_family", "afas_track", "title_any"))) %>%
  left_join(fam_tbl, by = "instrument_id")
logit(sprintf("Addendum 16F: AFAS tracks from titles -- %s; %d family(ies) with three or more instruments in the dyad file.",
              paste(sprintf("%s %d", names(table(fam_tbl$afas_track)), as.integer(table(fam_tbl$afas_track))),
                    collapse = ", "),
              sum(table(fam_tbl$parent_family) >= 3)))
if (any(fam_tbl$parent_family == 61 & is.na(fam_tbl$title_any)))
  logit(sprintf("  NOTE: no title on file for %s -- track defaults to 'general'.",
                paste(fam_tbl$instrument_id[fam_tbl$parent_family == 61 & is.na(fam_tbl$title_any)], collapse = ", ")))

# --- Part A: note pointers ----------------------------------------------------------
# HP's free-text notes point at other instruments ("Same as <ID>", "As <ID>
# but ...", "Sibling of <ID>", "Amends <ID>", "Family pointer to <ID>", ...).
# In some families the number is the PORTAL number. Nothing is resolved by
# string match alone: both readings are listed with the reading the addendum's
# rule proposes -- informational until HP confirms. "Same as" pointers are
# documentation; they never copy cell values.
ascii_txt <- function(x) {
  y <- iconv(enc2utf8(as.character(x)), "UTF-8", "ASCII//TRANSLIT", sub = "?")
  y[is.na(y)] <- as.character(x)[is.na(y)]
  # abbreviations whose full stop is not a sentence end
  y <- gsub("(?i)\\b(cf|add|incl|art|approx|vs|no)\\.", "\\1", y, perl = TRUE)
  y
}
all_ids <- union(in_sample_ids, if (is.null(te)) character(0) else te$instrument_id)
title_of <- function(ids) {
  nm <- inst$instrument_name[match(ids, inst$instrument_id)]
  st <- seed$short_title[match(ids, seed$instrument_id)]
  out <- coalesce(nm, st)
  out[is.na(out) & !is.na(ids) & ids %in% all_ids] <- "(master row; title not on file)"
  out
}
portal_to_corpus <- function(tok) {
  hit <- xw$instrument_id[match(tok, xw$portal_id)]
  # numeric fallback for HP-only cells whose trailing zero is lost
  ifelse(is.na(hit) & !is.na(id_num(tok)),
         xw$instrument_id[match(id_num(tok), id_num(xw$portal_id))], hit)
}
# the addendum-16A rule: which reading does a pointer token take?
resolve_token <- function(row_inst, token, explicit_portal = FALSE) {
  rf <- floor(id_num(row_inst)); tn <- id_num(token); tf <- floor(tn)
  corpus_target <- if (token %in% all_ids) token else NA_character_
  portal_target <- portal_to_corpus(token)
  rule <- if (is.na(tn)) (if (grepl("names", token)) "placeholder left in the note (member names, not an ID)"
                          else "placeholder left in the note")
  else if (explicit_portal) "the note says 'portal'"
  else if (rf %in% c(53, 61) && tf == 56) "56 / 56.1-56.9 on AFAFGIT and AFAS rows = portal (corpus 53 / 53.1-53.9)"
  else if (tn %in% c(71:77, 74.1, 74.2)) "71-77, 74.1, 74.2 = portal (corpus 70-76, 73.1, 73.2)"
  else if (tn %in% 82:85) "82-85 = portal (corpus 78-81)"
  else if (tf %in% c(12, 32, 33, 52, 61, 63)) "12.x / 32.x / 33.x / 52.x / 61.x / 63.x pointers = corpus"
  else "no rule in addendum 16A"
  reading <- if (is.na(tn)) (if (grepl("names", token)) "HP to supply the names" else "HP to supply the ID")
  else if (grepl("= portal|says 'portal'", rule)) "portal"
  else if (grepl("= corpus$", rule)) "corpus"
  else if (!is.na(corpus_target)) "corpus (default; unconfirmed)"
  else if (!is.na(portal_target)) "portal (the only reading that resolves; unconfirmed)"
  else "unresolved"
  target <- if (grepl("^portal", reading)) portal_target
  else if (grepl("^corpus", reading)) corpus_target else NA_character_
  list(corpus_target = corpus_target, portal_target = portal_target,
       rule = rule, reading = reading, target = target)
}
note_src <- bind_rows(
  if (!is.null(te)) tibble(sheet = "eif_class_master", column = "eif_note",
                           row_id = te$instrument_id, text = te$eif_note),
  tibble(sheet = "instruments", column = "notes",
         row_id = as.character(ti$instrument_id), text = ti$notes),
  tibble(sheet = "instruments", column = "threshold_composite_note",
         row_id = as.character(ti$instrument_id), text = ti$threshold_composite_note),
  tibble(sheet = "anomalous_dyads", column = "dyad_note",
         row_id = paste(td2$instrument_id, td2$member, sep = "/"), text = td2$dyad_note)) %>%
  filter(!is.na(text), nzchar(trimws(text))) %>%
  mutate(text = ascii_txt(text), row_inst = sub("/.*$", "", row_id))
UNIT_RX <- "\\s*(?:days|day|months|month|mo|signator[a-z]*|years|year|y|d|deposits?|members|states|instruments?)\\b"
DEC_RX <- paste0("(?<![0-9A-Za-z.=+~])(?<!Art )(?<!Article )([0-9]{1,2}\\.(?:[0-9]{1,2}|x))",
                 "(?![0-9A-Za-z%]|\\.[0-9]|", UNIT_RX, ")")
INT_RX <- paste0("(?<![0-9A-Za-z./=+~-])(?<!Art )(?<!Article )([0-9]{1,2})",
                 "(?![0-9A-Za-z%/]|\\.[0-9x]|-(?:of|[0-9])|", UNIT_RX, ")")
PHR_RX <- paste0("(?i)(same(?: [a-z-]+){0,4}? as|\\bame as|\\bas\\b|sibling(?: of|:)?|",
                 "\\bamends\\b|\\bimplements\\b|family pointer to|pointer to|parent of|",
                 "\\bparent\\b|\\bprecedes\\b|\\bfollows\\b|\\bafter\\b|\\bcf\\b|",
                 "successor(?: =| to)|pursuant[ _]to|terminated(?: by| both)?|",
                 "superseded(?: in practice)? by|\\bsee\\b|\\bportal\\b)")
LIST_TAIL_RX <- "[0-9]{1,2}(?:\\.[0-9x]{1,2})?\\s*(?:/|,|-|and|&)\\s*$"
rx_all <- function(rx, txt) {
  m <- gregexpr(rx, txt, perl = TRUE)[[1]]
  if (m[1] == -1) return(data.frame(pos = integer(0), tok = character(0)))
  data.frame(pos = as.integer(m), tok = regmatches(txt, list(m))[[1]],
             stringsAsFactors = FALSE)
}
clause_start <- function(txt, pos) {
  pre <- substr(txt, 1, pos - 1)
  cuts <- gregexpr(";|\\.\\s+(?=[A-Z\\[(])|\\s--\\s", pre, perl = TRUE)[[1]]
  if (cuts[1] == -1) 1L else as.integer(max(cuts)) + 1L
}
find_pointers <- function(txt) {
  out <- list(); txt0 <- txt
  # 1. bracketed placeholders HP left for an ID ("[first MoU ID]") -- blanked
  #    out afterwards so the digits inside them are never read as tokens
  ph <- gregexpr("\\[[^\\]]*(?:\\bID\\b|instrument|names)[^\\]]*\\]", txt, perl = TRUE)[[1]]
  if (ph[1] != -1) {
    phs <- regmatches(txt, list(ph))[[1]]
    for (i in seq_along(phs)) {
      cs <- clause_start(txt, ph[i])
      out[[length(out) + 1]] <- data.frame(
        pos = as.integer(ph[i]), token = phs[i], phrase = "(placeholder)",
        explicit_portal = FALSE, same_as = FALSE,
        excerpt = trimws(substr(txt0, cs, min(nchar(txt0), ph[i] + nchar(phs[i]) + 40))),
        stringsAsFactors = FALSE)
      substr(txt, ph[i], ph[i] + nchar(phs[i]) - 1) <- strrep(" ", nchar(phs[i]))
    }
  }
  toks <- rbind(cbind(rx_all(DEC_RX, txt), decimal = rep(TRUE, nrow(rx_all(DEC_RX, txt)))),
                cbind(rx_all(INT_RX, txt), decimal = rep(FALSE, nrow(rx_all(INT_RX, txt)))))
  if (nrow(toks) == 0) return(if (length(out)) do.call(rbind, out) else NULL)
  for (i in seq_len(nrow(toks))) {
    pos <- toks$pos[i]; cs <- clause_start(txt, pos)
    pre <- substr(txt, cs, pos - 1)
    pm <- gregexpr(PHR_RX, pre, perl = TRUE)[[1]]
    phrase <- NA_character_; gap <- pre
    if (pm[1] != -1) {
      last <- length(pm)
      phrase <- tolower(substr(pre, pm[last], pm[last] + attr(pm, "match.length")[last] - 1))
      gap <- substr(pre, pm[last] + attr(pm, "match.length")[last], nchar(pre))
      # other IDs of the same list ("56.1/56.2", "33.6-33.8", "32.1, 32.x")
      repeat {
        g2 <- sub(LIST_TAIL_RX, "", gap, perl = TRUE)
        if (identical(g2, gap)) break
        gap <- g2
      }
      if (nchar(gap) > 45 || grepl("[0-9]", gap) || grepl("(?i)protocols?\\s*$", gap, perl = TRUE) ||
          # "parent (56)" is a pointer; "vs parent's 22 [months]" is not
          (phrase == "parent" && !grepl("^\\s*\\($", gap)))
        phrase <- NA_character_
    }
    # an integer is only a pointer after a pointer phrase; a decimal ID is
    # kept as a bare mention too
    if (is.na(phrase) && !toks$decimal[i]) next
    out[[length(out) + 1]] <- data.frame(
      pos = pos, token = toks$tok[i],
      phrase = if (is.na(phrase)) "(bare mention)" else phrase,
      explicit_portal = grepl("(?i)portal\\s*$", pre, perl = TRUE),
      same_as = grepl("(?i)\\b(same|ame)\\b[^;]*\\bas\\b|^\\s*(clause )?as\\b", pre, perl = TRUE),
      excerpt = trimws(substr(txt0, cs, min(nchar(txt0), pos + nchar(toks$tok[i]) + 50))),
      stringsAsFactors = FALSE)
  }
  if (!length(out)) return(NULL)
  o <- do.call(rbind, out)
  o[order(o$pos), ]
}
ptr_rows <- lapply(seq_len(nrow(note_src)), function(i) {
  e <- find_pointers(note_src$text[i])
  if (is.null(e)) return(NULL)
  cbind(note_src[rep(i, nrow(e)), c("sheet", "column", "row_id", "row_inst")], e,
        stringsAsFactors = FALSE)
})
pointers <- bind_rows(ptr_rows)
if (nrow(pointers) > 0) {
  rs <- lapply(seq_len(nrow(pointers)), function(i)
    resolve_token(pointers$row_inst[i], pointers$token[i], pointers$explicit_portal[i]))
  pointers <- pointers %>%
    mutate(corpus_target = vapply(rs, function(r) r$corpus_target, character(1)),
           portal_target = vapply(rs, function(r) r$portal_target, character(1)),
           rule = vapply(rs, function(r) r$rule, character(1)),
           proposed_reading = vapply(rs, function(r) r$reading, character(1)),
           proposed_target = vapply(rs, function(r) r$target, character(1)),
           rule = if_else(grepl("x$", token), "placeholder suffix (.x) left in the note", rule),
           proposed_reading = if_else(grepl("x$", token), "HP to supply the ID", proposed_reading)) %>%
    # a token that resolves under neither reading and is not a placeholder is
    # a number, not a pointer
    filter(grepl("^\\[|x$", token) | !is.na(corpus_target) | !is.na(portal_target),
           # the row naming itself under the corpus reading is not a pointer
           !(token == row_inst & (is.na(proposed_target) | proposed_target == row_inst) &
               !grepl("^portal", proposed_reading))) %>%
    mutate(corpus_title = title_of(corpus_target), portal_title = title_of(portal_target),
           proposed_title = title_of(proposed_target),
           self_reference = !is.na(proposed_target) & proposed_target == row_inst) %>%
    distinct(sheet, column, row_id, token, phrase, .keep_all = TRUE) %>%
    arrange(id_num(row_inst), sheet, pos) %>%
    select(sheet, column, row_id, phrase, token, corpus_target, corpus_title,
           portal_target, portal_title, rule, proposed_reading, proposed_target,
           proposed_title, same_as, self_reference, excerpt)
}
write.csv(pointers, "output/review/note_pointers.csv", row.names = FALSE, na = "")
ptr_tab <- if (nrow(pointers)) table(sub(" \\(.*$", "", pointers$proposed_reading)) else integer(0)
logit(sprintf("Addendum 16A note pointers: %d pointer token(s) in %d note(s) -> output/review/note_pointers.csv (informational until HP confirms; 'Same as' pointers never copy cell values). Proposed readings: %s. Of these %d rest on no rule in the addendum (default reading, unconfirmed), %d are placeholders HP left for an ID, %d resolve to no instrument under the proposed reading.",
              nrow(pointers), n_distinct(paste(pointers$sheet, pointers$row_id)),
              if (nrow(pointers)) paste(sprintf("%s %d", names(ptr_tab), as.integer(ptr_tab)), collapse = ", ") else "none",
              sum(pointers$rule == "no rule in addendum 16A"),
              sum(grepl("placeholder", pointers$rule)),
              sum(is.na(pointers$proposed_target) & !grepl("placeholder", pointers$rule))))

# --- Part E: lineage ---------------------------------------------------------------
REL_TYPES <- c("amends", "implements", "succeeded_by", "preceded_by", "rival_to",
               "sibling_of", "pursuant_to", "absorbed_into_external")
SYM_REL <- c("rival_to", "sibling_of")
split_semi <- function(x) trimws(strsplit(ifelse(is.na(x), "", x), ";")[[1]])
lin_hp <- inst %>% filter(!is.na(related_instrument) | !is.na(relation_type)) %>%
  select(instrument_id, related_instrument, relation_type)
lin_hp_bad <- character(0)
lin_hp_long <- tibble(instrument_id = character(0), related_instrument = character(0),
                      relation_type = character(0))
if (nrow(lin_hp) > 0)
  for (i in seq_len(nrow(lin_hp))) {
    ri <- split_semi(lin_hp$related_instrument[i]); rt <- split_semi(lin_hp$relation_type[i])
    ri <- ri[nzchar(ri)]; rt <- rt[nzchar(rt)]
    ext_only <- length(ri) == 0 && length(rt) > 0 && all(rt == "absorbed_into_external")
    if (any(!rt %in% REL_TYPES) || (length(rt) != length(ri) && !ext_only))
      lin_hp_bad <- c(lin_hp_bad, lin_hp$instrument_id[i])
    else lin_hp_long <- bind_rows(lin_hp_long, tibble(
      instrument_id = lin_hp$instrument_id[i],
      related_instrument = if (ext_only) "external" else ri, relation_type = rt))
  }
vcheck("addendum 16E: relation_type vocabulary and one relation per related_instrument entry (';'-separated)",
       length(lin_hp_bad) == 0,
       if (length(lin_hp_bad)) paste("violations:", paste(lin_hp_bad, collapse = ", "))
       else sprintf("%d instrument(s) carry HP lineage (%d link(s))", nrow(lin_hp), nrow(lin_hp_long)),
       hard = TRUE)
lin_hp_unknown <- lin_hp_long %>%
  filter(related_instrument != "external", !related_instrument %in% all_ids)
vcheck("addendum 16E: every related_instrument entry is a corpus ID",
       nrow(lin_hp_unknown) == 0,
       if (nrow(lin_hp_unknown)) paste("not a corpus ID:", paste(sprintf("%s -> %s", lin_hp_unknown$instrument_id,
                                                                        lin_hp_unknown$related_instrument), collapse = ", "))
       else "all resolve")
# proposals parsed from the notes ("Same as" is NOT lineage). The first ID
# after the phrase is the target; "Art NN" and years are never read as IDs.
LIN_RX <- c(
  amends = "(?i)\\bamends\\b",
  implements = "(?i)\\bimplements\\b|family pointer to|\\bas parent\\s*(?=\\()",
  sibling_of = "(?i)\\bsibling(?: of|:)",
  pursuant_to = "(?i)pursuant[ _]to",
  succeeded_by = "(?i)\\bprecedes\\b|terminated by|superseded(?: in practice)? by|succeeded by|successor\\s*=",
  preceded_by = "(?i)\\bfollows\\b|successor to|\\bafter\\s+(?=[0-9]{1,2}\\.[0-9])",
  rival_to = "(?i)\\brival\\b")
ABSORB_RX <- "(?i)absorbed into[^.;]*?(?:outside (?:the )?corpus|APTERR)"
lin_row <- function(a, b, rel, tok = NA_character_, reading = NA_character_, src, basis = "note")
  data.frame(instrument_id = a, related_instrument = b, relation_type = rel,
             token = tok, reading = reading, basis = basis, source_text = src,
             stringsAsFactors = FALSE)
first_token <- function(txt) {
  tk <- rbind(rx_all(DEC_RX, txt), rx_all(INT_RX, txt))
  tk <- tk[!grepl("x$", tk$tok), , drop = FALSE]
  if (nrow(tk) == 0) return(NULL)
  tk <- tk[order(tk$pos), , drop = FALSE]
  list(tok = tk$tok[1], explicit_portal = grepl("(?i)portal\\s*$", substr(txt, 1, tk$pos[1] - 1), perl = TRUE))
}
expand_range <- function(txt) {
  # "30.1-30.6" -> every corpus ID between the two ends in the same family
  m <- regmatches(txt, regexpr("([0-9]{1,2}\\.[0-9]{1,2})\\s*-\\s*([0-9]{1,2}\\.[0-9]{1,2})", txt, perl = TRUE))
  if (!length(m)) return(character(0))
  ends <- id_num(strsplit(gsub("\\s", "", m), "-")[[1]])
  ids <- all_ids[floor(id_num(all_ids)) == floor(ends[1]) & id_num(all_ids) >= ends[1] - 1e-9 &
                   id_num(all_ids) <= ends[2] + 1e-9]
  ids[order(id_num(ids))]
}
lin_note <- list()
for (i in seq_len(nrow(note_src))) {
  if (note_src$sheet[i] == "anomalous_dyads") next
  rid <- note_src$row_inst[i]
  sentences <- trimws(strsplit(note_src$text[i], ";|(?<=[.])\\s+(?=[A-Z\\[(])", perl = TRUE)[[1]])
  for (cl in sentences[nzchar(sentences)]) {
    if (grepl(ABSORB_RX, cl, perl = TRUE))
      lin_note[[length(lin_note) + 1]] <- lin_row(rid, "external", "absorbed_into_external", src = cl)
    # "parent of <IDs>" is the inverse link: the child implements (or is
    # pursuant to) the row
    if (grepl("(?i)\\bparent of\\b", cl, perl = TRUE)) {
      after <- sub("(?i).*?\\bparent of\\b", "", cl, perl = TRUE)
      rel <- if (grepl("(?i)pursuant[ _]to", after, perl = TRUE)) "pursuant_to" else "implements"
      kids <- expand_range(after)
      ft <- first_token(sub("(?i)protocols?\\s*[0-9]{1,2}(?:\\s*-\\s*[0-9]{1,2})?", "", after, perl = TRUE))
      if (!length(kids) && !is.null(ft)) {
        r <- resolve_token(rid, ft$tok, ft$explicit_portal)
        if (!is.na(r$target)) kids <- r$target
      }
      for (k in setdiff(kids, rid))
        lin_note[[length(lin_note) + 1]] <- lin_row(k, rid, rel, src = cl,
                                                    basis = sprintf("note on %s ('parent of')", rid))
      next
    }
    for (rel in names(LIN_RX)) {
      mm <- regexpr(LIN_RX[[rel]], cl, perl = TRUE)
      if (mm[1] == -1) next
      after <- substr(cl, mm[1] + attr(mm, "match.length"), nchar(cl))
      placeholder <- grepl("^[^0-9]{0,40}\\[[^\\]]*\\bID\\b[^\\]]*\\]", after, perl = TRUE)
      ft <- if (placeholder) NULL else first_token(gsub("\\[[^\\]]*(?:\\bID\\b|instrument|names)[^\\]]*\\]", " ", after, perl = TRUE))
      if (is.null(ft)) {
        lin_note[[length(lin_note) + 1]] <- lin_row(
          rid, NA_character_, rel, reading = if (placeholder) "placeholder in the phrase" else "no ID in the phrase",
          src = cl)
        next
      }
      r <- resolve_token(rid, ft$tok, ft$explicit_portal)
      lin_note[[length(lin_note) + 1]] <- lin_row(rid, r$target, rel, tok = ft$tok,
                                                  reading = r$reading, src = cl)
    }
  }
}
lin_note <- bind_rows(lin_note) %>% as_tibble()
ekey <- function(a, rel, b) {
  sym <- rel %in% SYM_REL
  lo <- ifelse(sym & !is.na(b) & id_num(a) > suppressWarnings(id_num(b)), b, a)
  hi <- ifelse(sym & !is.na(b) & id_num(a) > suppressWarnings(id_num(b)), a, b)
  paste(lo, rel, hi)
}
if (nrow(lin_note) > 0)
  lin_note <- lin_note %>%
    filter(is.na(related_instrument) | related_instrument != instrument_id) %>%
    mutate(key = ekey(instrument_id, relation_type, related_instrument)) %>%
    distinct(key, .keep_all = TRUE)
# the addendum's known lineages: the fixture the parse is checked against
fam_ids <- function(f) all_ids[floor(id_num(all_ids)) == f]
kn <- function(a, b, rel) tibble(instrument_id = a, related_instrument = b, relation_type = rel)
afas_impl <- setdiff(fam_ids(61), c("61", "61.1", "61.6"))
known <- bind_rows(
  kn(c("12.1", "12.2", "12.3"), "12", "amends"),
  kn("32.1", "32.2", "rival_to"),
  kn(c("32.1", "32.2"), "32.4", "succeeded_by"),
  kn(setdiff(fam_ids(53), "53"), "53", "implements"),
  kn(afas_impl, "61.1", "implements"),
  kn("61.6", "61.1", "amends"), kn("61.1", "61", "succeeded_by"),
  kn("62.1", "62", "amends"), kn("63.1", "63", "amends"), kn("74.2", "74", "amends"),
  kn(c("73.1", "73.2"), "73", "amends"), kn("73", "external", "absorbed_into_external"),
  kn("76", "75", "sibling_of"), kn("78", "80", "pursuant_to")) %>%
  mutate(key = ekey(instrument_id, relation_type, related_instrument))
# 71 succeeded_by AIJV 1983 / AICO 1996 "if they are in the corpus (resolve by title)"
all_titles <- tibble(instrument_id = all_ids, title = title_of(all_ids))
aijv <- all_titles %>% filter(grepl("Industrial Joint Venture|AIJV", title, ignore.case = TRUE))
aico <- all_titles %>% filter(grepl("Industrial Cooperation Scheme|AICO", title, ignore.case = TRUE))
if (nrow(aijv) + nrow(aico) > 0)
  known <- bind_rows(known, kn("71", c(aijv$instrument_id, aico$instrument_id), "succeeded_by") %>%
                       mutate(key = ekey(instrument_id, relation_type, related_instrument)))
note_has_phrase <- paste(lin_note$instrument_id, lin_note$relation_type)[is.na(lin_note$related_instrument)]
hp_keys <- if (nrow(lin_hp_long)) ekey(lin_hp_long$instrument_id, lin_hp_long$relation_type,
                                       lin_hp_long$related_instrument) else character(0)
lineage_proposed <- bind_rows(
  lin_note %>%
    # a phrase without an ID is folded into the known-list row where one exists
    filter(!(is.na(related_instrument) &
               paste(instrument_id, relation_type) %in% paste(known$instrument_id, known$relation_type))) %>%
    mutate(known_list = case_when(
      key %in% known$key ~ "matches the known list",
      is.na(related_instrument) ~ "not on the known list (no ID in the phrase)",
      paste(instrument_id, relation_type) %in% paste(known$instrument_id, known$relation_type) &
        !relation_type %in% c("implements", "amends") ~ "CONFLICTS with the known list (different target)",
      TRUE ~ "not on the known list")),
  known %>% filter(!key %in% lin_note$key) %>%
    mutate(token = NA_character_, reading = NA_character_,
           basis = "known list only",
           source_text = if_else(paste(instrument_id, relation_type) %in% note_has_phrase,
                                 "addendum 16E known lineage -- the note has the phrase but no ID",
                                 "addendum 16E known lineage -- no phrase for it in HP's notes"),
           known_list = "known list, NOT found by the note parse")) %>%
  mutate(instrument_title = title_of(instrument_id),
         related_title = if_else(related_instrument %in% "external",
                                 "(outside the corpus)", title_of(related_instrument)),
         in_corpus = related_instrument %in% all_ids | related_instrument %in% "external",
         hp_confirmed = key %in% hp_keys) %>%
  arrange(id_num(instrument_id), relation_type) %>%
  select(instrument_id, instrument_title, relation_type, related_instrument,
         related_title, basis, known_list, reading, token, in_corpus,
         hp_confirmed, source_text)
# a reply HP gave about a note (item "lineage_note_<id>") is shown beside the
# proposal read from that note; it confirms nothing and promotes nothing
lin_replies <- hp_replies %>% filter(grepl("^lineage_note_", item), !is.na(instrument_id)) %>%
  group_by(item) %>% slice_tail(n = 1) %>% ungroup()          # one row per note: the latest reply
lineage_proposed$hp_reply <- NA_character_
for (i in seq_len(nrow(lin_replies))) {
  hit <- lineage_proposed$instrument_id %in% lin_replies$instrument_id[i] &
    lineage_proposed$basis %in% "note" & !lineage_proposed$hp_confirmed
  lineage_proposed$hp_reply[hit] <- sprintf("%s: \"%s\" -- %s", lin_replies$date[i],
                                            lin_replies$reply[i], lin_replies$effect[i])
}
write.csv(lineage_proposed, "output/review/lineage_proposed.csv", row.names = FALSE, na = "")
lin_conf <- lineage_proposed %>% filter(grepl("^CONFLICTS", known_list))
lin_new <- lineage_proposed %>% filter(grepl("^not on the known list", known_list))
logit(sprintf("Addendum 16E lineage: %d link(s) parsed from HP's notes. Against the %d known lineages: %d reproduced by the parse, %d not found in the notes (listed 'known list only'), %d conflict(s)%s. %d parsed link(s) are not on the known list: %s. 71 -> AIJV 1983 / AICO 1996 by title: %s. All in output/review/lineage_proposed.csv; promoted to the HP columns only on HP's confirmation.",
              nrow(lin_note), nrow(known), sum(known$key %in% lin_note$key),
              sum(!known$key %in% lin_note$key), nrow(lin_conf),
              if (nrow(lin_conf)) paste0(" (", paste(sprintf("%s %s %s", lin_conf$instrument_id, lin_conf$relation_type,
                                                              coalesce(lin_conf$related_instrument, "?")), collapse = "; "), ")") else "",
              nrow(lin_new),
              if (nrow(lin_new)) paste(sprintf("%s %s %s", lin_new$instrument_id, lin_new$relation_type,
                                               coalesce(lin_new$related_instrument, "(no ID)")), collapse = "; ") else "none",
              if (nrow(aijv) + nrow(aico) > 0)
                paste(c(sprintf("AIJV = %s", aijv$instrument_id), sprintf("AICO = %s", aico$instrument_id)), collapse = "; ")
              else "neither title is among the titled corpus instruments (not in the corpus as it stands; the note names them without an ID)"))

# --- a closing deposit implied by an examined EIF but not on file --------------------
# The rule holds only where HP's own entries leave no other reading: the
# master class is deposit_unanimous, HP has examined the EIF date, and every
# pool deposit on file lies on or before that EIF (7 days of grace). A pool
# member (not an acceding one) without a deposit on file then deposited
# before the EIF, and the record is wanted. A deposit is counted as 01 counts
# it (a date that belongs to another legal act is not one). Where pool
# deposits lie after the EIF the class or the EIF is in doubt and nothing is
# implied (those instruments are listed by the EIF checks). NOT covered: a
# threshold instrument whose k equals its pool, and a pool defined by
# signature that is wider than the members at adoption.
ordinal <- function(n) paste0(n, ifelse(n %% 100 %in% 11:13, "th", c("th", "st", "nd", "rd", rep("th", 6))[n %% 10 + 1]))
implied_all <- d %>%
  mutate(dep = !is.na(d_rat) & flag_other_act == 0) %>%
  group_by(instrument_id) %>%
  mutate(pool_n = sum(accession == 0), pool_dated = sum(accession == 0 & dep), pool_missing = pool_n - pool_dated,
         last_dated = suppressWarnings(max(d_rat[accession == 0 & dep], na.rm = TRUE)),
         last_member = paste(member[accession == 0 & dep & d_rat == last_dated], collapse = "/"),
         pool_before_eif = all(d_rat[accession == 0 & dep] <= d_eif + 7)) %>%
  ungroup() %>%
  filter(in_estimation_sample == 1, rat_type == 1, eif_class %in% "deposit_unanimous", eif_verify_flag %in% 1,
         !is.na(d_eif), pool_before_eif %in% TRUE, accession == 0, !dep) %>%
  select(instrument_id, instrument_name, member, d_eif, d_cutoff, eif_lag_clause, pool_n, pool_dated, pool_missing,
         last_dated, last_member, verified_absent)
implied_close <- implied_all %>% filter(!verified_absent %in% TRUE)
# a pool member HP has verified absent, under unanimity and an EIF HP has
# examined: two of HP's own entries that cannot both stand
implied_contra <- implied_all %>% filter(verified_absent %in% TRUE)
# what a missing closing deposit means for the models and the tables
implied_when <- function(ic) ifelse(
  ic$pool_missing == 1 & ic$d_eif - coalesce(ic$eif_lag_clause, 0) > ic$d_cutoff,
  sprintf("One pool deposit is missing and the EIF less the clause's lag is after the cutoff, so that deposit lies after the cutoff: no model changes before the cutoff refresh; the last-depositor tables name the %s depositor of %d meanwhile.",
          ordinal(ic$pool_dated), ic$pool_n),
  ifelse(ic$d_eif > ic$d_cutoff,
         sprintf("The EIF is after the cutoff, but with %d pool deposits missing (or a lag in the clause) a missing deposit may lie inside the window; the last-depositor tables name the %s depositor of %d meanwhile.",
                 ic$pool_missing, ordinal(ic$pool_dated), ic$pool_n),
         "The EIF is inside the window: the last-depositor tables name the wrong closer until the deposit is entered."))
if (nrow(implied_contra))
  logit(sprintf("CONTRADICTION between two of HP's entries (unanimity, EIF examined, and a pool member verified absent): %s.",
                paste(sprintf("%s/%s (EIF %s)", implied_contra$instrument_id, implied_contra$member, implied_contra$d_eif), collapse = "; ")))
logit(sprintf("Closing deposits implied by an examined EIF but not on file (class deposit_unanimous, every pool deposit on file on or before the EIF; a pool member without a deposit): %d%s.",
              nrow(implied_close),
              if (nrow(implied_close)) paste0(" -- ", paste(sprintf("%s/%s (EIF %s; %d of %d pool deposits on file, the last %s %s)",
                                                                     implied_close$instrument_id, implied_close$member, implied_close$d_eif,
                                                                     implied_close$pool_dated, implied_close$pool_n,
                                                                     implied_close$last_member, implied_close$last_dated), collapse = "; ")) else ""))

# --- Part C: signing-day dates ---------------------------------------------------------
sign_day <- d %>%
  filter(!is.na(d_rat), d_rat == d_sign) %>%
  rowwise() %>%
  mutate(reg_res = reg_lookup(instrument_id, member)) %>%
  ungroup() %>%
  mutate(resolution = case_when(reg_res %in% "other_act" ~ "other_act",
                                reg_res %in% c("source_error", "wrong_eif") ~ "genuine",
                                TRUE ~ "default_suspected")) %>%
  select(instrument_id, member, d_rat, d_rat_source, act_type, resolution,
         in_estimation_sample)
logit(sprintf("Addendum 16C signing-day dates: %d dyad(s) with d_rat_final = d_sign -> review (%s).",
              nrow(sign_day),
              if (nrow(sign_day)) paste(sprintf("%s/%s %s", sign_day$instrument_id, sign_day$member,
                                                sign_day$resolution), collapse = "; ") else "none"))

# --- Part C: resolved view ---------------------------------------------------------------
dyads_resolved <- d %>%
  transmute(instrument_id, member, instrument_name, d_adopt,
            d_rat_legacy = d_rat_orig,
            on_anomalous_sheet = as.integer(on_sheet),
            rat_verify_flag, d_rat_template = d_rat_verified,
            in_backlog = as.integer(bk_row), d_rat_backlog = bk_d_rat,
            backlog_absent = bk_absent, backlog_hold = bk_hold,
            d_rat_final, source = d_rat_source,
            verified_absent = as.integer(verified_absent),
            act_type, act_type_source,
            event_in_window = status,
            after_cutoff = as.integer(!is.na(d_rat_final) & d_rat_final > d_cutoff),
            signing_day = as.integer(!is.na(d_rat_final) & d_rat_final == d_sign),
            accession_membership, accession_act,
            deposit_batch_id, batch_size, joint_instrument,
            in_estimation_sample, eif_class, anomaly_ww) %>%
  arrange(id_num(instrument_id), member)
write.csv(dyads_resolved, "output/dyads_resolved.csv", row.names = FALSE, na = "")
write.csv(note_unparsed, "output/review/dyad_note_unparsed.csv", row.names = FALSE, na = "")
bk_tab <- function(x) x %>%
  transmute(instrument_id, member, d_rat_legacy, d_rat_backlog = bk_d_rat,
            backlog_absent = bk_absent, backlog_hold = bk_hold, basis = bk_basis,
            act_type = bk_act, note = bk_note)
write.csv(bind_rows(
  bk_tab(bk_changed) %>% mutate(outcome = paste0("applied -- changes the legacy value: ", bk_changed$change)),
  bk_tab(bk_confirmed) %>% mutate(outcome = "applied -- confirms the legacy value"),
  bk_tab(bk_shadowed) %>% mutate(outcome = "not applied -- a template entry takes precedence"),
  bk_tab(bk_holds) %>% mutate(outcome = "ON HOLD -- not applied; HP's one look")),
  "output/review/backlog_resolution.csv", row.names = FALSE, na = "")
logit(sprintf("Addendum 16C outputs: output/dyads_resolved.csv (%d dyads: legacy / template / backlog / final / source / act type); output/review/backlog_resolution.csv (%d backlog records by outcome).",
              nrow(dyads_resolved), if (is.null(bk)) 0L else nrow(bk)))

# --- persisted review list --------------------------------------------------
review <- bind_rows(
  if (nrow(presum) > 0)
    tibble(item = "R9 addendum: presumptive x rat_type 1-3 co-occurrence",
           instrument_id = presum$instrument_id, member = NA_character_,
           detail = "presumptive deadline inside the ratification sample; review; excluded from deadline robustness"),
  if (nrow(bad_vocab) > 0)
    tibble(item = "deadline_type vocabulary", instrument_id = bad_vocab$instrument_id,
           member = NA_character_,
           detail = paste0("unrecognized value '", bad_vocab$deadline_type, "'")),
  if (nrow(iff_viol) > 0)
    tibble(item = "deadline_days/deadline_type iff rule",
           instrument_id = iff_viol$instrument_id, member = NA_character_,
           detail = "period and type inconsistent"),
  if (nrow(anchor_iff) > 0)
    tibble(item = "deadline_anchor/deadline_days iff rule",
           instrument_id = anchor_iff$instrument_id, member = NA_character_,
           detail = "anchor and period must be filled together"),
  if (nrow(anchor_vocab) > 0)
    tibble(item = "deadline_anchor vocabulary",
           instrument_id = anchor_vocab$instrument_id, member = NA_character_,
           detail = paste0("unrecognized value '", anchor_vocab$deadline_anchor, "'")),
  if (nrow(anchor_other) > 0)
    tibble(item = "R9 addendum 2: deadline_anchor = 'other'",
           instrument_id = anchor_other$instrument_id, member = NA_character_,
           detail = "d_deadline awaits manual derivation from the notes cell"),
  if (nrow(k_stray_inst) > 0)
    tibble(item = "R7: k_required on non-subset instrument (ignored)",
           instrument_id = k_stray_inst$instrument_id, member = NA_character_,
           detail = sprintf("rat_type %d; k applies to rat_type 2 only",
                            k_stray_inst$rat_type)),
  if (nrow(k_unexp) > 0)
    tibble(item = "R7: k outside expected set {2,3,5,6,7} (kept)",
           instrument_id = k_unexp$instrument_id, member = NA_character_,
           detail = sprintf("k = %d; confirm against clause text",
                            k_unexp$k_required)),
  if (nrow(lag_chk) > 0)
    tibble(item = "eif_lag_obs vs eif_lag_clause (R6 review)",
           instrument_id = lag_chk$instrument_id, member = NA_character_,
           detail = sprintf("deviation %.0f days", lag_chk$dev)),
  if (nrow(eifstate_viol) > 0) {
    es <- eifstate_dy %>%
      mutate(sw = swap_note(d_rat, d_eif, "the deposit", "d_eif")) %>%
      group_by(instrument_id) %>%
      summarise(detail = sprintf("d_eif_state != d_eif on the pivotal set (d_eif %s; late pivotal deposit(s): %s); suspected rat_type miscoding or EIF error%s",
                                 first(d_eif),
                                 paste(sprintf("%s %s", member, d_rat), collapse = ", "),
                                 if (all(grepl("no swap", sw))) " [day-month swap test: no swap resolves it]"
                                 else paste0(" [day-month swap test: ",
                                             paste(sprintf("%s -- %s", member[!grepl("no swap", sw)],
                                                           gsub("^ \\[day-month swap test: |\\]$", "", sw[!grepl("no swap", sw)])),
                                                   collapse = "; "), "]")),
                .groups = "drop")
    tibble(item = "R9-3A: post-EIF deposit under unanimity (R6 review)",
           instrument_id = es$instrument_id, member = NA_character_, detail = es$detail)
  },
  if (nrow(sig_gt_m) > 0)
    tibble(item = "addendum 6: n_signatories > members_at_adoption",
           instrument_id = sig_gt_m$instrument_id, member = NA_character_,
           detail = sprintf("n_signatories = %d vs members_at_adoption = %d",
                            sig_gt_m$n_signatories, sig_gt_m$members_at_adoption)),
  if (nrow(sig_rt1_wrong) > 0)
    tibble(item = "addendum 6: signatory-unanimous should be rat_type 3",
           instrument_id = sig_rt1_wrong$instrument_id, member = NA_character_,
           detail = sprintf("n_signatories = %d < members_at_adoption = %d; recode via rat_type_corrected",
                            sig_rt1_wrong$n_signatories,
                            sig_rt1_wrong$members_at_adoption)),
  if (nrow(sig_rt3_wrong) > 0)
    tibble(item = "addendum 6: signatory-unanimous should be rat_type 1",
           instrument_id = sig_rt3_wrong$instrument_id, member = NA_character_,
           detail = sprintf("n_signatories = %d = members_at_adoption; recode via rat_type_corrected",
                            sig_rt3_wrong$n_signatories)),
  if (nrow(sig_count_viol) > 0)
    tibble(item = "addendum 6: deposit count at EIF != n_signatories (signatory-defined rt1)",
           instrument_id = sig_count_viol$instrument_id, member = NA_character_,
           detail = sprintf("%d deposits at/before d_eif (+7d) vs n_signatories = %d",
                            sig_count_viol$n_at_eif, sig_count_viol$ns)),
  if (nrow(sig_gt_m) == 0 && FALSE) NULL,   # placeholder keeps bind_rows shape stable
  if (nrow(phantom) > 0)
    tibble(item = "addendum 7: phantom dyad on pool-defined instrument",
           instrument_id = phantom$instrument_id, member = phantom$member,
           detail = sprintf("member outside the pool at signature (%d later-member dyads vs %d future-member slots); non-pivotal under R6 either way -- %s",
                            phantom$n_acc, phantom$slots,
                            case_when(
                              !is.na(phantom$d_rat) & phantom$act_type %in% "accession" ~
                                sprintf("record %s is an ACCESSION act (%s): reconciled", phantom$d_rat, phantom$d_rat_source),
                              !is.na(phantom$d_rat) & !is.na(phantom$act_type) ~
                                sprintf("record %s is typed '%s' by the depositary for a member that joined after adoption (non-pivotal by membership)", phantom$d_rat, phantom$act_type),
                              !is.na(phantom$d_rat) ~
                                sprintf("record %s carries no act type yet (probably an accession; R10 harvests the Document Type)", phantom$d_rat),
                              phantom$verified_absent ~ "no record (verified-absent)",
                              phantom$flag_r1 == 1 ~ "the legacy file marks it ratified but holds NO DATE (R1; censored meanwhile) -- R10 harvests the record, probably an accession",
                              TRUE ~ "no record")),
           needs = case_when(
             !is.na(phantom$d_rat) & phantom$act_type %in% "accession" ~ "none (resolved)",
             !is.na(phantom$d_rat) & !is.na(phantom$act_type) ~ "none (informational)",
             !is.na(phantom$d_rat) ~ "R10",
             phantom$flag_r1 == 1 & !phantom$verified_absent ~ "R10",
             TRUE ~ "none (informational)")),
  if (nrow(sig_posteif_dyads) > 0)
    tibble(item = "addendum 6: post-EIF deposit on signatory-defined instrument (candidate accession or data error)",
           instrument_id = sig_posteif_dyads$instrument_id,
           member = sig_posteif_dyads$member,
           detail = sprintf("d_rat %s > d_eif %s%s", sig_posteif_dyads$d_rat,
                            sig_posteif_dyads$d_eif,
                            swap_note(sig_posteif_dyads$d_rat, sig_posteif_dyads$d_eif,
                                      "d_rat", "d_eif"))),
  if (nrow(consent_before_parent) > 0)
    tibble(item = "addendum 11A: consent precedes own parent ratification",
           instrument_id = consent_before_parent$instrument_id,
           member = consent_before_parent$member,
           detail = sprintf("d_rat %s < parent d_rat %s%s",
                            consent_before_parent$d_rat,
                            consent_before_parent$d_parent_rat,
                            swap_note(consent_before_parent$d_parent_rat,
                                      consent_before_parent$d_rat,
                                      "the parent deposit", "d_rat"))),
  if (nrow(term_date_missing) > 0)
    tibble(item = "addendum 12: terminated without d_terminated (HP date hunt)",
           instrument_id = term_date_missing$instrument_id,
           member = NA_character_,
           detail = "status terminated but no termination/supersession date -- censoring inert until dated; never guessed"),
  if (nrow(dep_after_term) > 0)
    tibble(item = "addendum 12: deposit postdates termination",
           instrument_id = dep_after_term$instrument_id,
           member = dep_after_term$member,
           detail = sprintf("d_rat %s > d_terminated %s -- data error or supersession-date error; event kept as recorded pending resolution%s",
                            dep_after_term$d_rat, dep_after_term$d_terminated,
                            swap_note(dep_after_term$d_rat, dep_after_term$d_terminated,
                                      "d_rat", "d_terminated"))),
  if (nrow(term_before_eif) > 0)
    tibble(item = "addendum 12: termination precedes entry into force",
           instrument_id = term_before_eif$instrument_id,
           member = NA_character_,
           detail = sprintf("d_terminated %s < d_eif %s -- if genuine, candidate not_yet_in_force-then-abandoned handling (case-by-case)%s",
                            term_before_eif$d_terminated,
                            term_before_eif$d_eif,
                            swap_note(term_before_eif$d_eif, term_before_eif$d_terminated,
                                      "d_eif", "d_terminated"))),
  {
    # open only until HP has verified the EIF and no interim (flag_r1) deposit
    # date remains on the instrument
    pil <- c("32.1", "32.2")
    pil_open <- vapply(pil, function(i)
      any(d$instrument_id == i) &&
        !(isTRUE(inst$eif_verify_flag[inst$instrument_id == i] == 1) &&
            sum(d$flag_r1[d$instrument_id == i]) == 0), logical(1))
    if (any(pil_open))
    tibble(item = "addendum 13E: pilot facts pending CIL confirmation",
           instrument_id = pil[pil_open], member = NA_character_,
           detail = c("First Pilot: confirm pivotal roster BRN/MYS/SGP, joiner sequence THA 2011-10-25 / KHM 2015-07-07 / MMR 2016-02-24, collective EIF = third pivotal deposit (recorded 2010-10-25), termination 2020-09-20",
                      "Second Pilot: CONFIRM instrument ID 32.2; supply pivotal deposit dates IDN/PHL/LAO (anomalous-dyads sheet) and d_eif (= third pivotal deposit, verified pair); confirm events VNM 2014-12-19 / THA 2015-05-01 and termination 2020-09-20")[pil_open])
  },
  if (!isTRUE(any(inst$instrument_id == "32.4" & inst$eif_verify_flag == 1)))
    tibble(item = "addendum 13E: 32.4 candidate clause-cap-recorded-as-EIF (clause-cap)",
           instrument_id = "32.4", member = NA_character_,
           detail = "recorded d_eif 2019-07-21 = adoption + 180 days exactly; all ten deposits postdate it -- the pilots' successor's 'blown hortatory deadline'; verify actual EIF (cf. instrument 23)"),
  if (nrow(closed_contra) > 0)
    tibble(item = "addendum 13A: joiner-style deposits on a closed-coded instrument (contradiction)",
           instrument_id = closed_contra$instrument_id, member = NA_character_,
           detail = sprintf("%d deposit(s) vs n_signatories = %s; %d post-EIF -- closed coding or the deposits are wrong",
                            closed_contra$n_dep,
                            ifelse(is.na(closed_contra$ns), "?", closed_contra$ns),
                            closed_contra$n_posteif)),
  if (length(closed_ids) > 0)
    tibble(item = "addendum 13B: closed club without a named-party roster",
           instrument_id = closed_ids, member = NA_character_,
           detail = "non-named members are structurally ineligible, but the template carries no member roster -- supply one; non-depositor dyads kept censored meanwhile"),
  if (nrow(staged_inst) > 0)
    tibble(item = "addendum 13B: staged accession trigger pending hand-coding",
           instrument_id = staged_inst$instrument_id, member = NA_character_,
           detail = "risk entry uses adoption until the clause trigger date (eif_note) is coded"),
  if (nrow(term_pair_viol) > 0)
    tibble(item = "BLOCKING (hard): status/termination override without term_verify_flag",
           instrument_id = term_pair_viol$instrument_id, member = NA_character_,
           detail = "a value sits in inst_status_verified / d_terminated_verified with no term_verify_flag = 1 -- if you meant to CONFIRM the base status/date, put the 1 in term_verify_flag and clear the override cell"),
  if (exists("nyif_nosource") && nrow(nyif_nosource) > 0)
    tibble(item = "addendum 14B: not_yet_in_force without inst_status_source",
           instrument_id = nyif_nosource$instrument_id, member = NA_character_,
           detail = "record the basis for the status entry (free text / URL) in inst_status_source"),
  if (nrow(nyif_contra) > 0)
    tibble(item = "addendum 14B: legacy/verified d_eif on a not_yet_in_force instrument (contradiction)",
           instrument_id = nyif_contra$instrument_id, member = NA_character_,
           detail = sprintf("legacy d_eif %s%s -- forced NA (verified-absent); %s",
                            nyif_contra$d_eif_orig,
                            ifelse(is.na(nyif_contra$d_eif_verified), "",
                                   sprintf(" (and a VERIFIED date %s!)",
                                           nyif_contra$d_eif_verified)),
                            case_when(
                              !is.na(nyif_contra$d_eif_verified) ~ "a verified EIF contradicts the status: correct one of them",
                              nyif_contra$d_eif_orig == d$d_cutoff[1] ~ "the legacy value is the censoring-cutoff filler: explained",
                              nyif_contra$instrument_id %in% leg_eq_dl$instrument_id ~ "the legacy value is the clause DEADLINE recorded as the EIF (validator 1): explained",
                              TRUE ~ "the legacy value looks like a real date: confirm the status or correct the EIF")),
           needs = case_when(
             !is.na(nyif_contra$d_eif_verified) ~ "HP",
             nyif_contra$d_eif_orig == d$d_cutoff[1] |
               nyif_contra$instrument_id %in% leg_eq_dl$instrument_id ~ "none (resolved)",
             TRUE ~ "HP")),
  if (nrow(sunset_inst) > 0)
    tibble(item = "addendum 14A: sunset-clause extension verification",
           instrument_id = sunset_inst$instrument_id, member = NA_character_,
           detail = sprintf("validity %d year(s); check AMEM/sectoral-body records for an extension (record date + source in eif_note; extension overrides the derived expiry%s)",
                            sunset_inst$sunset_years,
                            ifelse(is.na(sunset_inst$d_terminated), "",
                                   sprintf("; currently derived close %s",
                                           sunset_inst$d_terminated)))),
  if (nrow(expired_undated) > 0)
    tibble(item = "addendum 14A: expired without a derivable window close",
           instrument_id = expired_undated$instrument_id, member = NA_character_,
           detail = "needs sunset_years + EIF (or a direct d_terminated) to close the window; censoring inert meanwhile"),
  {
    sweep <- d %>% filter(polcat_orig == 20) %>%
      distinct(instrument_id, polcat_verify_flag, polcat_verified)
    if (nrow(sweep) > 0)
      tibble(item = "addendum 15B: legacy polcat 20 sweep (organ-founding rule, docs/coding_memo.md)",
             instrument_id = sweep$instrument_id, member = NA_character_,
             detail = if_else(sweep$polcat_verify_flag == 1,
                              sprintf("RESOLVED: verified %d", sweep$polcat_verified),
                              "check against the organ-founding rule -- organ-founding stays 20; sector instruments misread as organ-related (cf. Contractors seed) get the sector code via the pair"))
  },
  tibble(item = "addendum 15A: portal coverage gap, one-look check",
         instrument_id = c("57", "58", "59"), member = NA_character_,
         detail = "master row, ABSENT from the ratification corpus; between portal 59 (corpus 56) and portal 62 (corpus 60) only two portal numbers exist for these three master integer IDs -- one lacks a portal entry or the numbering diverges; mark the unmatched one CIL-or-manual before the R10 scrape"),
  # (closed once the registry records the resolution: wrong_eif, Secretariat
  # date entered through the verified pair)
  if (is.na(reg_lookup("67")))
  tibble(item = "addendum 15C live case: Contractors Agreement EIF/PHL contradiction",
         instrument_id = "67", member = "PHL",
         detail = "CIL-reported EIF 1988-06-19 (entered in d_eif_verified as-reported) vs PHL sixth ratification 1988-06-22 -- one date is wrong (20/05 misread as 22/06, or EIF should be 22/07); Secretariat record is the tiebreaker, R10 to pull"),
  tibble(item = "addendum 15B: second direct polcat edit retrofitted (not named in the addendum)",
         instrument_id = "16", member = NA_character_,
         detail = "baseline diff found live 15 vs legacy 10 (same pre-column direct-edit pattern as ATIC); restored to legacy and re-entered as polcat_verified = 15, flag 1 -- please confirm"),
  if (isTRUE(inst$eif_class[inst$instrument_id == "61"] %in% DEPOSIT_MAP))
  tibble(item = "addendum 15F entry 15: ATISA eif_class / scope decision",
         instrument_id = "61", member = NA_character_,
         detail = "in sample as rat_type 1 with the deposit_unanimous prefill, but entry 15 calls it the auto_deferral flagship (EIF 2021-04-05 precedes most deposits) -- recode eif_class and decide scope membership"),
  {
    # the TAGP seed closes once sunset_years is on file (the sunset row below
    # then carries the extension check)
    # ... and the Flight Crew Licensing seed closes once an instrument of that
    # name is coded not_yet_in_force with its status source
    fcl_done <- any(grepl("Flight Crew Licen", inst$instrument_name, ignore.case = TRUE) &
                      inst$inst_status %in% "not_yet_in_force" & !is.na(inst$inst_status_source))
    seed_open <- c(isTRUE(is.na(inst$sunset_years[inst$instrument_id == "47"])), TRUE, !fcl_done)
    tibble(item = "addendum 14 seeds: pending verification",
           instrument_id = c("47", "52.10", NA_character_)[seed_open],
           member = NA_character_,
           detail = c("TAGP candidate (adopted 2002-07-05; CONFIRM mapping): fill sunset_years from Art VIII.4; EIF from CIL (recorded 2004-05-21); extension status pending AMEM/sectoral records",
                      "Tourism Professionals MRA candidate (adopted 2012-11-09; CONFIRM mapping): Art 9.2 verification pending -- the rat_type 4 call locks in or is revisited; eif_trigger left blank meanwhile",
                      "Flight Crew Licensing MRA (Part B seed): no confident ID match in the corpus -- identify the instrument and code not_yet_in_force with inst_status_source")[seed_open])
  },
  if (nrow(lag_late_stray) > 0)
    tibble(item = "addendum 10A: eif_lag_late on a rat_type 1/4 instrument (ignored semantics)",
           instrument_id = lag_late_stray$instrument_id, member = NA_character_,
           detail = sprintf("rat_type %d; late-ratifier lag applies to rat_type 2/3 only",
                            lag_late_stray$rat_type)),
  if (nrow(rt4_state_viol) > 0)
    tibble(item = "addendum 5: d_eif_state != d_rat under individual activation",
           instrument_id = rt4_state_viol$instrument_id, member = NA_character_,
           detail = "rat_type 4 deposit not self-activating in the data; check dates"),
  if (nrow(k_eif_viol) > 0)
    tibble(item = "R9-3A: deposit count at activation boundary != k (rat_type 2)",
           instrument_id = k_eif_viol$instrument_id, member = NA_character_,
           detail = sprintf("k = %d but %d-%d deposits at/before d_eif - %d days (+/- 7)",
                            k_eif_viol$k, k_eif_viol$n_strict, k_eif_viol$n_loose,
                            k_eif_viol$lag)),
  if (nrow(r5_left) > 0)
    tibble(item = "R5 pre-adoption date unresolved",
           instrument_id = r5_left$instrument_id, member = r5_left$member,
           detail = sprintf("d_rat %s < d_sign %s; still excluded from duration models%s",
                            r5_left$d_rat, r5_left$d_sign,
                            swap_note(r5_left$d_sign, r5_left$d_rat, "d_sign", "d_rat"))),
  if (nrow(eif_mismatch) > 0)
    tibble(item = "R9-3B: in-sample eif_class vs rat_type mismatch",
           instrument_id = eif_mismatch$instrument_id, member = NA_character_,
           detail = sprintf("eif_class '%s' but rat_type %d",
                            eif_mismatch$eif_class, eif_mismatch$rat_type)),
  if (nrow(eif_stray) > 0)
    tibble(item = "R9-3B: deposit_* class outside ratification sample (candidate omission)",
           instrument_id = eif_stray$instrument_id, member = NA_character_,
           detail = sprintf("eif_class '%s'; no rows in the dyad data -- an R10 target, not HP entry (output/review/master_without_dyads.csv)",
                            eif_stray$eif_class),
           needs = "R10"),
  if (nrow(eif_nonestated) > 0)
    tibble(item = "R9-3B: none_stated -- HP double-check",
           instrument_id = eif_nonestated$instrument_id, member = NA_character_,
           detail = "no EIF clause identified"),
  # ---- R9 addendum 16 ----
  if (nrow(date_errors) > 0)
    tibble(item = "addendum 16D validator 3: date cell is not date-typed (not read; treated as blank)",
           instrument_id = sub("/.*$", "", date_errors$key),
           member = ifelse(grepl("/", date_errors$key), sub("^.*/", "", date_errors$key), NA_character_),
           detail = sprintf("%s!%s (%s) holds %s '%s' -- re-enter it as a real date cell",
                            date_errors$sheet, date_errors$cell, date_errors$column,
                            date_errors$kind, date_errors$raw)),
  if (nrow(td_unknown) > 0)
    tibble(item = "addendum 16C: anomalous_dyads row names no instrument x member in the panel (skipped)",
           instrument_id = td_unknown$instrument_id, member = td_unknown$member,
           detail = sprintf("sheet row %d -- check the ID and the ISO3 code", td_unknown$sheet_row)),
  if (nrow(td_dup) > 0)
    tibble(item = "addendum 16C: duplicate anomalous_dyads key (first row used)",
           instrument_id = td_dup$instrument_id, member = td_dup$member,
           detail = sprintf("sheet row %d repeats an earlier row for the same dyad", td_dup$sheet_row)),
  if (nrow(td_num_ambig) > 0)
    tibble(item = "addendum 16C: numeric instrument_id on the dyad sheet (trailing-zero ambiguity)",
           instrument_id = td_num_ambig$instrument_id, member = td_num_ambig$member,
           detail = sprintf("sheet row %d: the ID cell is a number, so x.10 and x.1 cannot be told apart -- enter the ID as text", td_num_ambig$sheet_row)),
  if (nrow(absent_over_date) > 0)
    tibble(item = "addendum 16C: verified-absent overrides a legacy deposit date",
           instrument_id = absent_over_date$instrument_id, member = absent_over_date$member,
           detail = sprintf("legacy deposit %s is overridden to NO RECORD by the %s (applied) -- confirm the legacy date was wrong",
                            absent_over_date$d_rat_legacy, absent_over_date$d_rat_source)),
  if (nrow(tmpl_vs_bk) > 0)
    tibble(item = "addendum 16C: template and backlog disagree (template wins)",
           instrument_id = tmpl_vs_bk$instrument_id, member = tmpl_vs_bk$member,
           detail = sprintf("template: %s; backlog: %s", tmpl_vs_bk$tmpl_txt, tmpl_vs_bk$bk_txt)),
  if (nrow(bk_holds) > 0)
    tibble(item = "addendum 16C: backlog record on hold (not applied) -- HP's one look",
           instrument_id = bk_holds$instrument_id, member = bk_holds$member,
           detail = sprintf("backlog says %s; legacy %s stays in force meanwhile%s",
                            ifelse(bk_holds$bk_absent, "NO RECORD on the portal",
                                   paste("deposit", bk_holds$bk_d_rat)),
                            ifelse(is.na(bk_holds$d_rat_legacy), "blank", as.character(bk_holds$d_rat_legacy)),
                            ifelse(is.na(bk_holds$bk_note), "", paste0(" -- ", bk_holds$bk_note)))),
  if (nrow(bk_changed) > 0)
    tibble(item = "addendum 16C: applied backlog value differs from the legacy value",
           instrument_id = bk_changed$instrument_id, member = bk_changed$member,
           detail = sprintf("%s (legacy %s -> backlog %s; applied -- spot-check in output/dyads_resolved.csv)",
                            bk_changed$change,
                            ifelse(is.na(bk_changed$d_rat_legacy), "blank", as.character(bk_changed$d_rat_legacy)),
                            ifelse(bk_changed$bk_absent, "no record", as.character(bk_changed$bk_d_rat))),
           needs = "none (informational)"),
  if (nrow(sign_day) > 0)
    tibble(item = "addendum 16C: signing-day deposit date",
           instrument_id = sign_day$instrument_id, member = sign_day$member,
           detail = sprintf("d_rat_final %s equals the signing day (source: %s%s)%s -- resolution: %s",
                            sign_day$d_rat, sign_day$d_rat_source,
                            ifelse(is.na(sign_day$act_type), "", paste0(", act ", sign_day$act_type)),
                            ifelse(sign_day$in_estimation_sample == 1, "",
                                   "; class-excluded instrument, outside the estimation sample"),
                            sign_day$resolution),
           resolution = sign_day$resolution,
           needs = if_else(sign_day$resolution == "default_suspected", "HP", "none (resolved)")),
  if (nrow(dup_review) > 0)
    tibble(item = "addendum 16D validator 5: duplicate deposit block, instruments signed more than a year apart",
           instrument_id = dup_review$instrument_id_b, member = NA_character_,
           detail = sprintf("the legacy deposit dates of %s (signed %s) coincide with those of %s (signed %s) on %d member(s) (%d and %d dated dyads); the dates fit the later instrument -- the legacy deposit dates on %s are UNVERIFIED until the portal is re-read",
                            dup_review$instrument_id_b, dup_review$adopt_b,
                            dup_review$instrument_id_a, dup_review$adopt_a,
                            dup_review$n_common, dup_review$n_dated_b, dup_review$n_dated_a,
                            ifelse(dup_review$adopt_b < dup_review$adopt_a,
                                   dup_review$instrument_id_b, dup_review$instrument_id_a))),
  if (nrow(class_note) > 0)
    tibble(item = "addendum 16B: class word in the instruments notes disagrees with the master class",
           instrument_id = class_note$instrument_id, member = NA_character_,
           detail = sprintf("notes say '%s'; master eif_class is %s -- the master governs (the note is never parsed)",
                            class_note$note_class, coalesce(class_note$eif_class, "blank"))),
  if (nrow(xw_disagree) > 0)
    tibble(item = "addendum 16A: portal_id cell disagrees with the crosswalk seed (never overwritten)",
           instrument_id = xw_disagree$instrument_id, member = NA_character_,
           detail = sprintf("cell %s vs seed %s (%s)", xw_disagree$portal_id_hp,
                            xw_disagree$portal_id_seed, xw_disagree$short_title)),
  if (nrow(xw_detail_multi) > 0)
    tibble(item = "addendum 16A: inst_status_source cites more than one detail page",
           instrument_id = xw_detail_multi$instrument_id, member = NA_character_,
           detail = sprintf("the cell cites detail pages %s; no id is taken from it. Which page is this instrument's?",
                            xw_detail_multi$pages)),
  if (nrow(xw_detail_shared) > 0)
    tibble(item = "addendum 16A: one detail-page id is on file for more than one instrument",
           instrument_id = sub(",.*$", "", xw_detail_shared$instruments), member = NA_character_,
           detail = sprintf("detail %s is on file for %s; a detail page belongs to one instrument (a status source may cite another instrument's page)",
                            xw_detail_shared$portal_detail_id, xw_detail_shared$instruments)),
  if (nrow(xw_detail_dis) > 0)
    tibble(item = "addendum 16A: detail-page id in inst_status_source disagrees with the crosswalk seed",
           instrument_id = xw_detail_dis$instrument_id, member = NA_character_,
           detail = sprintf("status source gives detail %s, the seed %s (%s); the seed's id is used",
                            xw_detail_dis$detail_id_hp, xw_detail_dis$detail_id_seed, xw_detail_dis$short_title)),
  if (nrow(implied_close) > 0)
    tibble(item = "closing deposit implied by an examined EIF is not on file",
           instrument_id = implied_close$instrument_id, member = implied_close$member,
           detail = sprintf("class deposit_unanimous, EIF %s examined by HP; %d of %d pool deposits on file, all on or before the EIF (the last: %s %s), and none for %s. On these entries %s deposited before the EIF: the date and document type of that record are wanted (portal or CIL); if no such record exists, the class or the EIF date needs another look. %s",
                            implied_close$d_eif, implied_close$pool_dated, implied_close$pool_n,
                            implied_close$last_member, implied_close$last_dated, implied_close$member, implied_close$member,
                            implied_when(implied_close)),
           needs = "R10"),
  if (nrow(implied_contra) > 0)
    tibble(item = "verified absence contradicts an examined EIF under unanimity",
           instrument_id = implied_contra$instrument_id, member = implied_contra$member,
           detail = sprintf("class deposit_unanimous, EIF %s examined by HP, and %s (a pool member) is verified absent: the instrument could not have entered into force without that deposit. One of the three entries needs another look.",
                            implied_contra$d_eif, implied_contra$member)),
  if (nrow(xw_tz) > 0)
    tibble(item = "addendum 16A: portal_id cell is a number -- trailing zero lost",
           instrument_id = xw_tz$instrument_id, member = NA_character_,
           detail = sprintf("the cell reads %s; the seed's %s is used (same number). Portal ids are text ids: format the cell as text to keep the zero",
                            xw_tz$portal_id_hp, xw_tz$portal_id_seed),
           needs = "none (informational)"),
  if (nrow(xw_adopt) > 0)
    tibble(item = "addendum 16A: crosswalk seed and corpus disagree on the adoption date",
           instrument_id = xw_adopt$instrument_id, member = NA_character_,
           detail = sprintf("seed %s vs corpus %s", xw_adopt$d_adopt_seed, xw_adopt$d_adopt_corpus)),
  if (nrow(lin_hp_unknown) > 0)
    tibble(item = "addendum 16E: related_instrument is not a corpus ID",
           instrument_id = lin_hp_unknown$instrument_id, member = NA_character_,
           detail = sprintf("'%s' (%s) -- keys are corpus IDs; portal numbers belong in portal_id",
                            lin_hp_unknown$related_instrument, lin_hp_unknown$relation_type))
)
# ---- addendum 16 Part K: type, what each row needs, registry resolutions ----
for (cc in c("needs", "resolution"))
  if (!cc %in% names(review)) review[[cc]] <- NA_character_
review_type <- function(item) case_when(
  grepl("phantom|n_signatories > members|signatory-unanimous should|closed club|closed-coded", item) ~ "pool / accession",
  grepl("polcat", item) ~ "polcat",
  grepl("eif_class|deposit_\\* class|none_stated|class word|scope decision", item) ~ "class / scope",
  grepl("portal|crosswalk|backlog|duplicate deposit block|related_instrument", item) ~ "source / crosswalk",
  grepl("date cell|anomalous_dyads|dyad sheet|BLOCKING", item) ~ "template cell",
  grepl("terminated without|termination precedes|not_yet_in_force|sunset|expired", item) ~ "status / lifecycle",
  grepl("seeds|pilot facts", item) ~ "pending verification",
  grepl("deadline|k_required|k outside|eif_lag_late|presumptive|staged", item) ~ "clause coding",
  TRUE ~ "date anomaly")
REG_ITEM <- c(
  post_eif_deposit = "post-EIF deposit on signatory-defined|deposit count at EIF != n_signatories|post-EIF deposit under unanimity|eif_lag_obs vs eif_lag_clause",
  threshold_practice = "eif_lag_obs vs eif_lag_clause|activation boundary != k",
  signing_day_date = "signing-day",
  duplicate_deposit_block = "duplicate deposit block",
  eif_source_conflict = "EIF/PHL contradiction",
  clause_cap_as_eif = "clause-cap",
  consent_before_parent = "consent precedes own parent",
  pre_adoption_deposit = "pre-adoption date unresolved")
review <- review %>%
  mutate(type = review_type(item),
         needs = case_when(!is.na(needs) ~ needs,
                           grepl("^RESOLVED", detail) ~ "none (resolved)",
                           TRUE ~ "HP"),
         registry = NA_character_)
if (nrow(reg) > 0 && nrow(review) > 0)
  for (i in seq_len(nrow(reg))) {
    rx <- REG_ITEM[reg$type[i]]
    if (is.na(rx)) next
    hit <- grepl(rx, review$item) & review$instrument_id %in% reg$instrument_id[i] &
      (is.na(reg$member[i]) | is.na(review$member) | review$member %in% reg$member[i]) &
      is.na(review$registry)
    if (!any(hit)) next
    review$registry[hit] <- reg$resolution[i]
    review$resolution[hit] <- coalesce(review$resolution[hit], reg$resolution[i])
    review$needs[hit] <- switch(reg$resolution[i],
      unresolved = "HP",
      practice_differs = "none (by design: k and dates stand as sourced)",
      "none (resolved)")
    review$detail[hit] <- paste0(review$detail[hit], sprintf(" [registry: %s%s]", reg$resolution[i],
                                 if (reg$resolution[i] == "practice_differs") "; fails by design" else ""))
  }
review <- review %>%
  select(type, needs, item, instrument_id, member, detail, resolution)
if (nrow(review) > 0) {
  write.csv(review, "output/hp_review_list.csv", row.names = FALSE, na = "")
  rvt <- review %>% count(type, needs) %>% arrange(type, needs)
  logit(sprintf("Review list by type and what each row needs: %s.",
                paste(sprintf("%s / %s %d", rvt$type, rvt$needs, rvt$n), collapse = "; ")))
  logit(sprintf("Review list: %d row(s) need HP, %d wait for R10, %d are informational or resolved.",
                sum(review$needs == "HP"), sum(review$needs == "R10"),
                sum(!review$needs %in% c("HP", "R10"))))
  logit(sprintf("Review list persisted to output/hp_review_list.csv (%d items).",
                nrow(review)))
} else if (file.exists("output/hp_review_list.csv")) {
  file.remove("output/hp_review_list.csv")
  logit("Review list empty; stale output/hp_review_list.csv removed.")
} else {
  logit("Review list empty.")
}

# --- addendum 16 Part K item 3: what is left for HP ---------------------------
# For each HP-input column: applicable, filled, outstanding -- written to
# output/review/hp_outstanding.csv (one row per column) and
# output/review/hp_outstanding_cells.csv (one row per outstanding cell).
ti_id <- as.character(ti$instrument_id)
raw_filled <- function(col) {
  v <- if (col %in% names(ti)) ti[[col]] else rep(NA_character_, nrow(ti))
  # literal "NA" is a not-applicable marker in any column; the other
  # placeholders only count in date columns ("none" is a deadline_type value)
  low <- tolower(trimws(as.character(v)))
  ok <- filled(v) & low != "na" &
    !(col %in% TPL_DATE_COLS$instruments & low %in% DATE_PLACEHOLDERS)
  ti_id[ok]
}
est_ids <- inst_est$instrument_id
rt_of <- setNames(inst$rat_type, inst$instrument_id)
out_spec <- list(
  list("instrument_name", "required", "every instrument", inst$instrument_id),
  list("deadline_type", "required", "estimation sample", est_ids),
  list("deadline_days", "required", "deadline_type hard or presumptive",
       inst_est$instrument_id[inst_est$deadline_type %in% c("hard", "presumptive")]),
  list("deadline_anchor", "required", "deadline_type hard or presumptive",
       inst_est$instrument_id[inst_est$deadline_type %in% c("hard", "presumptive")]),
  list("eif_lag_clause_days", "required", "deposit_* class, except fixed_date_individual",
       inst_est$instrument_id[inst_est$eif_class %in% DEPOSIT_MAP &
                                !inst_est$eif_trigger %in% "fixed_date_individual"]),
  list("k_required", "required", "effective rat_type 2",
       inst_est$instrument_id[inst_est$rat_type == 2]),
  list("signatory_defined", "recommended", "estimation sample (blank reads as 0)", est_ids),
  list("n_signatories", "required", "signatory_defined = 1",
       inst_est$instrument_id[inst_est$signatory_defined %in% 1]),
  list("external_pivots", "required", "estimation sample (explicit 0/1)", est_ids),
  list("n_external", "required", "external_pivots = 1",
       inst_est$instrument_id[inst_est$external_pivots %in% 1]),
  list("consent_act", "required", "estimation sample", est_ids),
  list("eif_trigger", "required", "effective rat_type 4",
       inst_est$instrument_id[inst_est$rat_type == 4]),
  list("accession_open", "required", "effective rat_type 3 or 4",
       inst_est$instrument_id[inst_est$rat_type %in% 3:4]),
  list("eif_verify_flag", "verification pass", "estimation sample (EIF examined)", est_ids),
  list("d_adopt_confirmed", "required", "adoption date disagrees with the master (adopt_mismatch_days != 0)",
       ti_id[!is.na(suppressWarnings(as.numeric(ti$adopt_mismatch_days))) &
               suppressWarnings(as.numeric(ti$adopt_mismatch_days)) != 0]),
  list("inst_status", "R10 harvests; fill where known", "every instrument", inst$instrument_id),
  list("d_terminated", "required", "inst_status terminated",
       inst$instrument_id[inst$inst_status %in% "terminated"]),
  list("inst_status_source", "required", "inst_status not_yet_in_force",
       inst$instrument_id[inst$inst_status %in% "not_yet_in_force"]),
  list("portal_id", "opportunistic (R10 crosswalk)", "every instrument", inst$instrument_id),
  list("polcat_verify_flag", "verification pass", "every instrument", inst$instrument_id),
  list("fractional_confirm_distinct", "confirmation (blank = presumed distinct)", "fractional IDs",
       ti_id[suppressWarnings(as.numeric(ti_id)) != floor(suppressWarnings(as.numeric(ti_id)))]))
out_tab <- bind_rows(lapply(out_spec, function(o) {
  app <- intersect(o[[4]], ti_id)
  fl <- if (o[[1]] == "d_terminated") inst$instrument_id[!is.na(inst$d_terminated)]
        else if (o[[1]] == "d_adopt_confirmed") ti_id[!is.na(ti_dates$adopt)]
        else raw_filled(o[[1]])
  miss <- setdiff(app, fl)
  miss <- miss[order(suppressWarnings(as.numeric(miss)))]
  tibble(sheet = "instruments", column = o[[1]], kind = o[[2]], applicable_rule = o[[3]],
         applicable = length(app), filled = length(intersect(app, fl)),
         filled_outside_rule = length(setdiff(fl, app)),
         outstanding = length(miss), outstanding_ids = paste(miss, collapse = "; "))
}))
opt_cols <- c("d_sign_if_different", "eif_lag_late", "rat_type_corrected", "parent_instrument",
              "threshold_composite", "threshold_composite_note", "sunset_years",
              "deadline_modality", "parent_club_auth", "term_verify_flag",
              "inst_status_verified", "d_terminated_verified", "polcat_verified",
              "d_eif_verified", "related_instrument", "relation_type", "notes")
out_tab <- bind_rows(out_tab, bind_rows(lapply(intersect(opt_cols, names(ti)), function(cc)
  tibble(sheet = "instruments", column = cc, kind = "optional / where the clause calls for it",
         applicable_rule = "no fixed denominator", applicable = NA_integer_,
         filled = length(raw_filled(cc)), filled_outside_rule = NA_integer_,
         outstanding = NA_integer_, outstanding_ids = ""))))
# the dyad sheet: a row is settled once HP has examined it (flag) or an
# applied backlog record covers the dyad
dy_state <- d %>% filter(on_sheet) %>%
  transmute(instrument_id, member,
            state = case_when(rat_verify_flag == 1 ~ "examined on the sheet",
                              d_rat_source == "backlog" ~ "covered by an applied backlog record",
                              bk_row & bk_hold %in% 1 ~ "backlog record on hold",
                              TRUE ~ "not yet examined"))
dy_open <- dy_state %>% filter(state %in% c("not yet examined", "backlog record on hold"))
out_tab <- bind_rows(out_tab,
  tibble(sheet = "anomalous_dyads", column = "rat_verify_flag (+ d_rat_verified, dyad_note)",
         kind = "verification pass", applicable_rule = "every row on the sheet",
         applicable = nrow(dy_state), filled = sum(dy_state$state == "examined on the sheet"),
         filled_outside_rule = sum(dy_state$state == "covered by an applied backlog record"),
         outstanding = nrow(dy_open),
         outstanding_ids = paste(sprintf("%s/%s", dy_open$instrument_id, dy_open$member), collapse = "; ")),
  if (!is.null(te)) {
    te_open <- te %>% filter(is.na(eif_class))
    tibble(sheet = "eif_class_master", column = "eif_class", kind = "required (full master corpus)",
           applicable_rule = "every master row", applicable = nrow(te),
           filled = sum(!is.na(te$eif_class)), filled_outside_rule = NA_integer_,
           outstanding = nrow(te_open),
           outstanding_ids = paste(te_open$instrument_id[order(suppressWarnings(as.numeric(te_open$instrument_id)))],
                                   collapse = "; "))
  })
write.csv(out_tab, "output/review/hp_outstanding.csv", row.names = FALSE, na = "")
out_cells <- out_tab %>%
  filter(!is.na(outstanding), outstanding > 0, sheet == "instruments") %>%
  select(column, kind, outstanding_ids) %>%
  mutate(instrument_id = strsplit(outstanding_ids, "; ")) %>%
  tidyr::unnest(instrument_id) %>%
  select(instrument_id, column, kind)
out_by_inst <- out_cells %>%
  filter(kind %in% c("required", "recommended", "verification pass")) %>%
  group_by(instrument_id) %>%
  summarise(n_outstanding = n(), columns = paste(column, collapse = "; "), .groups = "drop") %>%
  left_join(inst %>% select(instrument_id, instrument_name, rat_type, in_estimation_sample),
            by = "instrument_id") %>%
  arrange(desc(n_outstanding), suppressWarnings(as.numeric(instrument_id))) %>%
  select(instrument_id, instrument_name, rat_type, in_estimation_sample, n_outstanding, columns)
write.csv(out_by_inst, "output/review/hp_outstanding_by_instrument.csv", row.names = FALSE, na = "")
req <- out_tab %>% filter(kind == "required")
logit(sprintf("WHAT IS LEFT FOR HP (addendum 16K-3): required cells outstanding %d across %d column(s) (%s); verification passes -- EIF %d of %d, polcat %d of %d, dyad sheet %d of %d rows open; master eif_class %d of %d unclassified. Tables: output/review/hp_outstanding.csv, hp_outstanding_by_instrument.csv.",
              sum(req$outstanding), sum(req$outstanding > 0),
              paste(sprintf("%s %d", req$column[req$outstanding > 0], req$outstanding[req$outstanding > 0]),
                    collapse = ", "),
              out_tab$outstanding[out_tab$column == "eif_verify_flag"],
              out_tab$applicable[out_tab$column == "eif_verify_flag"],
              out_tab$outstanding[out_tab$column == "polcat_verify_flag"],
              out_tab$applicable[out_tab$column == "polcat_verify_flag"],
              nrow(dy_open), nrow(dy_state),
              if (is.null(te)) 0L else sum(is.na(te$eif_class)), if (is.null(te)) 0L else nrow(te)))

# --- what waits on the portal ----------------------------------------------------------
# One table of what the merge can derive from the data that needs the
# Secretariat's portal: single records wanted from it, the R10 pilot, the full
# scrape. Built from the objects above (holds, registry, dyad sheet,
# crosswalk, outstanding cells), so it moves with the data. `who` says whose
# task a row is (the same word as `needs` on the review list where a row is
# on both); `portal_needed` says whether the portal is the only source. THE
# ROWS ARE NOT ADDITIVE: one portal page can settle several of them.
HOLD_PATH <- "data/portal/HOLD.txt"; WINDOWS_PATH <- "data/portal/suspect_windows.csv"
portal_hold <- file.exists(HOLD_PATH)
hold_since <- if (portal_hold) {
  hl <- readLines(HOLD_PATH, warn = FALSE, encoding = "UTF-8")
  hv <- grep("^\\s*(refuse_pages_from|since)\\s*:", hl, value = TRUE, ignore.case = TRUE)
  if (length(hv)) trimws(sub("^[^:]*:", "", hv[1])) else NA_character_
} else NA_character_
suspect <- if (file.exists(WINDOWS_PATH))
  tryCatch(read.csv(WINDOWS_PATH, colClasses = "character", na.strings = ""), error = function(e) NULL) else NULL
wp <- list()
wp_add <- function(group, what, who, portal_needed, meanwhile, where, instrument_id = NA, member = NA,
                   n = 1L, ids = NA, other_source = NA) {
  if (!length(what)) return(invisible())
  wp[[length(wp) + 1]] <<- tibble(group = group, what = what, who = who,
    instrument_id = as.character(instrument_id), member = as.character(member), n = as.integer(n),
    ids = as.character(ids), portal_needed = portal_needed, other_source = as.character(other_source),
    meanwhile = meanwhile, where = where)
}
GA <- "A. Single records wanted from the portal"; GB <- "B. R10 pilot"
GC <- "C. R10 full scrape (after the pilot and HP's go-ahead)"
GD <- "D. HP's passes that use the portal only in part"
GE <- "E. Open, but not for want of the portal"
WH <- "HP"; WS <- "the R10 scrape"; WE <- "the R10 scrape (HP may read it sooner)"
INVENTORY <- "today's listing as the pilot read it: data/portal/pilot_listing_inventory.csv"
idlist <- function(x) paste(x[order(suppressWarnings(as.numeric(sub("/.*$", "", x))))], collapse = "; ")
# rows of the review list that wait for the scrape, by dyad
r10_keys <- paste(review$instrument_id, review$member)[review$needs %in% "R10"]
# A1 backlog records on hold
reg_open <- reg %>% filter(resolution %in% "unresolved")
table_reread <- reg_open$instrument_id[reg_open$type == "duplicate_deposit_block"]
if (nrow(bk_holds))
  wp_add(GA, sprintf("second look at the deposit record: HP's first read gives %s, the legacy file %s%s",
                     ifelse(bk_holds$bk_absent %in% 1, "no record", as.character(bk_holds$bk_d_rat)),
                     ifelse(is.na(bk_holds$d_rat_legacy), "no date", as.character(bk_holds$d_rat_legacy)),
                     ifelse(bk_holds$instrument_id %in% table_reread,
                            " (the same page as the re-read of this instrument's whole table, listed in this group)", "")),
         WH, "yes", "the legacy value stays in force (the backlog record is on hold, not applied)",
         "output/review/backlog_resolution.csv", bk_holds$instrument_id, bk_holds$member)
# A2-A3 unresolved registry entries
if (nrow(reg_open)) {
  r5 <- paste(reg_open$instrument_id, reg_open$member) %in%
    paste(d$instrument_id, d$member)[d$flag_r5 %in% 1]
  no_doc <- grepl("no document on the portal", reg_open$note, ignore.case = TRUE)
  wp_add(ifelse(no_doc, GE, GA),
         ifelse(reg_open$type == "duplicate_deposit_block",
                paste0("re-read of the whole deposit table (every legacy date on it is unverified): ", reg_open$note),
                paste0(gsub("_", " ", reg_open$type), ": ", reg_open$note)),
         WH,
         case_when(no_doc ~ "no: HP's read is on file and found no document there; what is open is the Secretariat's practice",
                   reg_open$type %in% c("consent_before_parent", "pre_adoption_deposit") ~ "yes, or CIL",
                   reg_open$type == "duplicate_deposit_block" ~ "yes",
                   TRUE ~ "yes (the record and its scan)"),
         case_when(r5 ~ "the dyad is out of the duration models (pre-adoption date) until corrected",
                   reg_open$type == "consent_before_parent" ~ "the dyad is out of the risk set until resolved: its clock starts at the member's deposit on the parent, which is later than this deposit",
                   reg_open$with_without %in% 1 ~ "the dates stand as sourced; the anomaly-exclusion column of 04 drops them",
                   TRUE ~ "the dates stand as sourced"),
         "data/anomaly_registry.csv (unresolved)", reg_open$instrument_id, reg_open$member,
         other_source = ifelse(reg_open$type %in% c("consent_before_parent", "pre_adoption_deposit"), "CIL", NA))
}
# A4 signing-day dates the merge found that the registry does not hold
sd_open <- sign_day %>% filter(resolution == "default_suspected",
                               !paste(instrument_id, member) %in% paste(reg$instrument_id, reg$member))
if (nrow(sd_open))
  wp_add(GA, sprintf("deposit dated the signing day (%s, %s source): read the record and its scan before calling it a default",
                     sd_open$d_rat, sd_open$d_rat_source),
         WH, "yes (the record and its scan)", "the date stands, marked default_suspected",
         "output/hp_review_list.csv (signing-day deposit date)", sd_open$instrument_id, sd_open$member)
# A5 the coverage gap between portal 59 and 62
gap_rows <- review %>% filter(grepl("portal coverage gap", item), needs %in% "HP")
if (nrow(gap_rows))
  wp_add(GA, sprintf("one look at the listing: portal numbers 60 and 61 lie between portal 59 (corpus 56) and portal 62 (corpus 60), and the master sheet has %d rows there (master rows %s, none of them in the dyad file). Which of them has no portal entry? That one is marked CIL-or-manual before the scrape",
                     nrow(gap_rows), paste(gap_rows$instrument_id[order(id_num(gap_rows$instrument_id))], collapse = ", ")),
         WH, "yes", "none of the three is in the dyad file; nothing in the data depends on it before the full scrape",
         paste0("output/hp_review_list.csv (portal coverage gap); ", INVENTORY,
                "; a reading of that listing, for HP to confirm, is in the last section of docs/R9_addendum16_dyad_layer_lineage_r10_pilot.md"),
         n = nrow(gap_rows), ids = idlist(gap_rows$instrument_id))
# A6 rows of the dyad sheet not yet examined (the registry rows above are not repeated)
dy_wait <- d %>% filter(on_sheet) %>%
  inner_join(dy_state %>% filter(state == "not yet examined"), by = c("instrument_id", "member")) %>%
  filter(!paste(instrument_id, member) %in% paste(reg_open$instrument_id, reg_open$member)) %>%
  mutate(kind = case_when(flag_r1 %in% 1 ~ "undated",
                          !is.na(d_rat_orig) & d_rat_orig == d_cutoff ~ "cutoff",
                          TRUE ~ "other"),
         key = paste0(instrument_id, "/", member))
du <- dy_wait %>% filter(kind == "undated")
if (nrow(du)) {
  on_r10 <- paste(du$instrument_id, du$member) %in% r10_keys
  no_num <- sort(unique(du$instrument_id[!du$instrument_id %in% xw$instrument_id[!is.na(xw$portal_id)]]))
  wp_add(GA, sprintf("the depositary's record (date and document type) for dyads the legacy file marks ratified without a date. %d of the %d are on the review list as waiting for R10%s",
                     sum(on_r10), nrow(du),
                     if (length(no_num)) sprintf("; %d of the %d sit on instruments with no portal number on file (%s), which the scrape reaches only once the crosswalk has them",
                                                 sum(du$instrument_id %in% no_num), nrow(du), paste(no_num[order(id_num(no_num))], collapse = ", ")) else ""),
         WE, "yes, or CIL", "censored at the cutoff (interim rule); most are later members' accessions",
         "anomalous_dyads sheet (rows not yet examined); output/hp_review_list.csv (needs = R10)",
         n = nrow(du), ids = idlist(du$key), other_source = "CIL")
}
dw <- dy_wait %>% filter(kind == "cutoff")
if (nrow(dw))
  wp_add(GA, sprintf("the real record: the legacy deposit date %s is the censoring cutoff itself", dw$d_rat_orig),
         WH, "yes, or CIL",
         ifelse(dw$in_estimation_sample == 1, "counted as an event dated the cutoff day",
                "kept as an event on the cutoff day: it enters the deposit-batch table and the deferral-extension counts (class-excluded instrument: no main model uses it)"),
         "anomalous_dyads sheet (rows not yet examined)", dw$instrument_id, dw$member, other_source = "CIL")
dw <- dy_wait %>% filter(kind == "other")
if (nrow(dw))
  wp_add(GA, "the record for this dyad: the sheet row is open (see its issue and dyad_note cells)",
         WH, "yes, or CIL",
         ifelse(is.na(dw$d_rat), sprintf("%s stays without a deposit (censored; listed as a holdout) until the record is entered", dw$member),
                "the legacy date stands"),
         "anomalous_dyads sheet (rows not yet examined)", dw$instrument_id, dw$member, other_source = "CIL")
# A7 closing deposits implied by an examined EIF
if (nrow(implied_close))
  wp_add(GA, sprintf("the closing deposit: class deposit_unanimous, EIF %s examined by HP, %d of %d pool deposits on file and none for this member%s",
                     implied_close$d_eif, implied_close$pool_dated, implied_close$pool_n,
                     ifelse(implied_close$instrument_id %in% xw$instrument_id[!is.na(xw$portal_id) | !is.na(xw$portal_detail_id)], "",
                            " (the instrument has no portal number on file: the scrape reaches it only once the crosswalk has it)")),
         ifelse(paste(implied_close$instrument_id, implied_close$member) %in% r10_keys, WE, WH),
         "yes, or CIL", implied_when(implied_close),
         "output/hp_review_list.csv (closing deposit implied by an examined EIF)",
         implied_close$instrument_id, implied_close$member, other_source = "CIL")
# A8 notes on which HP has replied
if (nrow(lin_replies))
  wp_add(GA, sprintf("HP's check of which instrument the master note belongs to. HP, %s: \"%s\"",
                     lin_replies$date, lin_replies$reply),
         WH, "no: the titles, dates and portal_id cells on file already identify the instruments; the listing lets HP confirm",
         "the note stays where HP typed it; no lineage link is promoted",
         paste0("output/review/lineage_proposed.csv (hp_reply); data/hp_inputs/hp_replies.csv; ", INVENTORY),
         lin_replies$instrument_id)
# A9 seed pairs that are inferences
seed_inf <- seed %>% filter(grepl("inferred|confirm", paste(short_title, basis), ignore.case = TRUE))
if (nrow(seed_inf))
  wp_add(GA, sprintf("confirm the crosswalk pair corpus %s = portal %s on the listing: %s (basis: %s)",
                     seed_inf$instrument_id, seed_inf$portal_id, seed_inf$short_title, seed_inf$basis),
         WH, "yes (the title on the listing row)", "the seed pair is used as it stands",
         paste0("data/crosswalk/portal_seed.csv; ", INVENTORY), seed_inf$instrument_id)
# A10 a termination or expiry that is a code prefill and has not been confirmed
term_open <- inst %>%
  filter(inst_status %in% c("terminated", "expired"), grepl("prefill", inst_status_source, ignore.case = TRUE),
         !suppressWarnings(as.integer(term_verify_flag)) %in% 1)
if (nrow(term_open)) {
  n_dy <- vapply(term_open$instrument_id, function(i) sum(d$instrument_id == i), integer(1))
  wp_add(GA, sprintf("the %s status and its date rest on a code prefill that term_verify_flag does not yet confirm (status source: \"%s\")",
                     term_open$inst_status, term_open$inst_status_source),
         WH, "yes, or CIL", sprintf("the prefilled status and date are in use (%d dyads of this instrument)", n_dy),
         "template, instruments sheet (inst_status_source, term_verify_flag)", term_open$instrument_id, other_source = "CIL")
}
# B the pilot
pilot_ids <- union(xw$instrument_id[floor(id_num(xw$instrument_id)) %in% 61], bk$instrument_id)
wp_add(GB, sprintf("the four acceptance tests of the pilot (backlog rows read from pasted tables reproduced exactly; rows from notes compared; status and EIF date against HP's entries; clause text captured). Detail-page id on file for %d of the %d pilot instruments; the state of the pilot is in the status file",
                   sum(!is.na(xw$portal_detail_id[xw$instrument_id %in% pilot_ids])), length(pilot_ids)),
       "the pilot script (run by hand); HP reads its mismatch list",
       "yes", "nothing: the pilot tests the scraper and writes nothing into final values or the template",
       paste0("output/review/r10_pilot_status.txt; output/review/r10_pilot_mismatch.csv; data/portal/pilot_scope.csv. ",
              "This list is built from the data and does not read the pilot's results: what the pilot leaves for HP to decide ",
              "(its differences, portal numbers that changed places, rows of the portal that are not on file) is in section 11 of output/instalment_report.md"),
       n = length(pilot_ids), ids = idlist(pilot_ids))
# C the full scrape
dated <- !is.na(d$d_rat)
leg <- dated & d$d_rat_source == "legacy"
ga_now <- bind_rows(wp) %>% filter(group == GA)
ga_dyads <- paste(ga_now$instrument_id, ga_now$member)[!is.na(ga_now$member)]
n_leg_in_a <- sum(leg & (paste(d$instrument_id, d$member) %in% ga_dyads | d$instrument_id %in% table_reread))
wp_add(GC, sprintf("deposit dates that rest on the legacy file alone (no template entry and no applied backlog record; %d of them are also in group A, singly or through a whole-table re-read)",
                   n_leg_in_a),
       WS, "yes", "the legacy date is used",
       "output/dyads_resolved.csv (source = legacy)", n = sum(leg),
       ids = sprintf("%d instruments", n_distinct(d$instrument_id[leg])))
wp_add(GC, "act type (the portal's Document Type) for dated deposits that have none on file (these deposits are among the dates above)",
       WS, "yes", "the accession flag rests on membership dates alone for these dyads",
       "output/dyads_resolved.csv (act_type blank)", n = sum(dated & is.na(d$act_type)),
       ids = sprintf("%d instruments", n_distinct(d$instrument_id[dated & is.na(d$act_type)])))
ot <- function(col, f) out_tab[[f]][out_tab$column == col][1]
wp_add(GC, "instrument status (inst_status blank on the template)", "the R10 scrape, or HP where the status is known",
       "yes, or HP where the status is known",
       "no termination or not-yet-in-force rule applies to a blank status (expiry is still derived where sunset_years is filled)",
       "output/review/hp_outstanding.csv (inst_status)", n = ot("inst_status", "outstanding"),
       ids = ot("inst_status", "outstanding_ids"))
# instruments without a portal number: with and without a detail-page id on file
no_num_all <- inst$instrument_id[is.na(inst$portal_id)]
has_det <- no_num_all[no_num_all %in% xw$instrument_id[!is.na(xw$portal_detail_id)]]
wp_add(GC, c("portal number (portal_id blank) for instruments with no detail-page id on file either: nothing can be harvested for them until the crosswalk has them",
             "portal number (portal_id blank) for instruments whose detail-page id IS on file: their detail page can be asked for by its address"),
       WS, "yes", c("the instrument is outside the crosswalk", "the detail-page id stands in for the missing number"),
       c("output/review/hp_outstanding.csv (portal_id)", "data/crosswalk/portal_crosswalk.csv (portal_detail_id)"),
       n = c(length(setdiff(no_num_all, has_det)), length(has_det)),
       ids = c(idlist(setdiff(no_num_all, has_det)), idlist(has_det)))
no_det <- xw %>% filter(!is.na(portal_id), is.na(portal_detail_id))
wp_add(GC, "detail-page id for instruments that have a portal number but no id on file (seed or HP's status-source cell); several of these are among the pilot's instruments",
       WS, "yes", "the detail page cannot be requested by address; its id is read off the listing",
       "data/crosswalk/portal_crosswalk.csv", n = nrow(no_det), ids = idlist(no_det$instrument_id))
if (!is.null(te)) {
  te_blank <- te %>% filter(is.na(eif_class))
  wp_add(GC, "clause text for the master rows without a class, so that eif_class can be proposed by pattern for HP to confirm",
         "the R10 scrape proposes; HP confirms", "yes for the proposals; no for HP's own reading of a clause from the treaty text",
         "the rows are outside the dyad file; no model uses them", "output/review/hp_outstanding.csv (eif_class)",
         n = nrow(te_blank), ids = idlist(te_blank$instrument_id), other_source = "treaty text")
  # master rows that have no rows in the dyad data, counted from the master sheet
  te_only <- te %>% filter(!instrument_id %in% in_sample_ids)
  te_only_num <- te_only$instrument_id[te_only$instrument_id %in% xw$instrument_id[!is.na(xw$portal_id)]]
  wp_add(GC, sprintf("deposit records, status and termination date of master rows that have no rows in the dyad data: %d rows, %d of them with a portal number on file (%s), %d with a deposit_* class. The addendum's two expected cases, %s: %s",
                     nrow(te_only), length(te_only_num), idlist(te_only_num), nrow(master_without_dyads),
                     paste(A16_REVERSE_KNOWN, collapse = " and "),
                     paste(sprintf("%s is %s", A16_REVERSE_KNOWN,
                                   ifelse(A16_REVERSE_KNOWN %in% te_only$instrument_id,
                                          paste0("among them, class ", coalesce(te$eif_class[match(A16_REVERSE_KNOWN, te$instrument_id)], "blank")),
                                          "not among them")), collapse = "; ")),
         WS, "yes", "not in any risk set", "eif_class_master sheet; output/hp_merge_log.txt (Addendum 16B reverse check)",
         n = nrow(te_only), ids = sprintf("%d master rows", nrow(te_only)))
}
wp_add(GC, sprintf("the cutoff refresh: the analysis cutoff (%s) moves once, after R10 coverage is complete", d$d_cutoff[1]),
       WS, "yes", sprintf("%d deposit(s) dated after the cutoff are censored and %d instrument(s) with a later EIF count as not yet in force",
                          n_beyond, nrow(eif_masked)),
       "output/hp_merge_log.txt (CUTOFF MASKING (addendum 16J))", n = NA)
n_joint <- if (file.exists("data/hp_inputs/joint_instruments.csv"))
  nrow(read.csv("data/hp_inputs/joint_instruments.csv", colClasses = "character")) else 0L
wp_add(GC, c("Timor-Leste's accession records (2025-11-24), for a descriptive footnote; no Timor-Leste dyad enters a risk set",
             "further joint instruments (one PDF under two instruments) and the upload stamps that bound the date of receipt",
             "the list of instruments that are on the portal but not in the corpus, and of corpus instruments that are not on the portal"),
       WS, "yes", c("not in the data",
                    sprintf("%d joint instrument(s) on file by hand (data/hp_inputs/joint_instruments.csv)", n_joint),
                    "no such list is on file; the listing as the pilot read it is a first view of it, not checked row by row"),
       c(rep("docs/R9_addendum16_dyad_layer_lineage_r10_pilot.md (Parts J, C and L)", 2),
         paste0("docs/R9_addendum16_dyad_layer_lineage_r10_pilot.md (Part L, after the pilot); ", INVENTORY)), n = NA)
# D HP's passes
clause_cols <- c("deadline_type", "eif_lag_clause_days", "external_pivots", "consent_act", "eif_trigger", "accession_open")
wp_add(GD, "EIF verification pass: estimation-sample instruments whose EIF date HP has not examined",
       WH, "only where HP reads the EIF date on the portal", "the legacy EIF date is used",
       "output/review/hp_outstanding.csv (eif_verify_flag)", n = ot("eif_verify_flag", "outstanding"),
       ids = ot("eif_verify_flag", "outstanding_ids"), other_source = "CIL")
wp_add(GD, sprintf("clause pass: required cells still blank (%s)",
                   paste(sprintf("%s %s", clause_cols, vapply(clause_cols, ot, numeric(1), f = "outstanding")), collapse = ", ")),
       WH, "only where HP reads the clause on the portal", "blank cells keep the instrument on its code defaults",
       "output/review/hp_outstanding.csv", n = sum(vapply(clause_cols, ot, numeric(1), f = "outstanding")),
       other_source = "treaty text, CIL")
waiting <- bind_rows(wp) %>% arrange(group)
write.csv(waiting, "output/review/waiting_on_portal.csv", row.names = FALSE, na = "")
wsum <- waiting %>% group_by(group) %>% summarise(rows = n(), .groups = "drop")
logit(sprintf("WHAT WAITS ON THE PORTAL (output/review/waiting_on_portal.csv): %s. By whose task: %s. The rows are not additive (one portal page can settle several). Portal hold: %s.%s",
              paste(sprintf("%s -- %d row(s)", wsum$group, wsum$rows), collapse = "; "),
              paste(sprintf("%s %d", names(table(waiting$who)), as.integer(table(waiting$who))), collapse = "; "),
              if (portal_hold) sprintf("IN FORCE, pages refused from %s (%s): no request to the portal, and no page saved from it since then is read, until HP lifts it", hold_since, HOLD_PATH)
              else "none in force",
              if (!is.null(suspect) && nrow(suspect))
                sprintf(" Period(s) during which the portal was reported compromised, kept on file (%s): %s; pages captured inside are never read.",
                        WINDOWS_PATH, paste(sprintf("%s to %s", suspect$refuse_from, coalesce(suspect$refuse_until, "(open)")), collapse = "; "))
              else ""))

# --- save -------------------------------------------------------------------
gates <- do.call(rbind, gate_log)
write.csv(gates, "output/review/gate_results.csv", row.names = FALSE)
logit(sprintf("HARD GATES: %d checked, %d passed, %d FAILED. Soft checks: %d passed, %d outstanding (completeness or review items; never blocking).",
              sum(gates$kind == "hard gate"),
              sum(gates$kind == "hard gate" & gates$status == "PASS"),
              sum(gates$status == "FAIL"),
              sum(gates$kind == "soft check" & gates$status == "PASS"),
              sum(gates$status == "OUTSTANDING")))
logit("")
drop_stale_final <- function(reason) {
  stale <- c("data/ratification_final.rds", "data/ratification_final.csv")
  stale <- stale[file.exists(stale)]
  if (length(stale)) {
    file.remove(stale)
    logit(sprintf("Stale %s removed (%s) -- 00b reverts to the repaired file.",
                  paste(basename(stale), collapse = " + "), reason))
  }
}
if (sum(n_in) == 0) {
  logit("No HP input beyond the code baseline: data/ratification_final.rds NOT written (00b keeps using the repaired file until HP inputs arrive).")
  drop_stale_final("no HP input beyond baseline")
} else if (length(hard_fails) > 0) {
  logit(sprintf("%d HARD consistency check(s) FAILED -- data/ratification_final.rds NOT written; fix the template (see review list) and re-run:",
                length(hard_fails)))
  for (h in hard_fails) logit(paste("  -", h))
  drop_stale_final("hard consistency failure")
  writeLines(log_lines, "output/hp_merge_log.txt")
  stop("R9 consistency validation failed; final dataset not written.")
} else {
  saveRDS(d, "data/ratification_final.rds")
  write.csv(d, "data/ratification_final.csv", row.names = FALSE, na = "")
  logit(sprintf("Saved data/ratification_final.rds (.csv) -- %d rows x %d cols.",
                nrow(d), ncol(d)))
  logit("Next: re-run 00b -> 01 -> 02 -> 03 -> 04 (00b picks up data/ratification_final.rds automatically once it exists).")
}
writeLines(log_lines, "output/hp_merge_log.txt")
cat("\nMerge log written to output/hp_merge_log.txt\n")
