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
vcheck <- function(label, pass, detail = "", hard = FALSE) {
  status <- if (pass) "PASS" else if (hard) "FAIL" else "OUTSTANDING"
  logit(sprintf("[%s] %s%s", status, label,
                if (nzchar(detail)) paste0(" -- ", detail) else ""))
  if (!pass && hard) hard_fails <<- c(hard_fails, label)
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
ti <- read_excel(TEMPLATE, sheet = "instruments")
td <- read_excel(TEMPLATE, sheet = "anomalous_dyads")
in_sample_ids <- unique(d$instrument_id)
# R9 addendum 3B sheet: in-sample rows arrive PRE-FILLED (rat_type mapping),
# so HP work on this sheet is detected via the out-of-sample rows
has_eif_sheet <- "eif_class_master" %in% excel_sheets(TEMPLATE)
te <- NULL
if (has_eif_sheet)
  te <- read_excel(TEMPLATE, sheet = "eif_class_master") %>%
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
                "d_adopt_confirmed") %in% names(ti)))
stopifnot(all(c("rat_verify_flag", "d_rat_verified") %in% names(td)))

filled <- function(x) !is.na(x) & trimws(as.character(x)) != ""
# R9 addendum 10B: HP work = divergence from the code-emitted baseline
# snapshot, so code prefills (12.x pool facts, instrument-23 note, eif_class
# rat_type mapping, ...) are never mistaken for HP input.
BASELINE_PATH <- "data/template_snapshots/code_baseline.xlsx"
norm_cells <- function(x) {
  x <- trimws(as.character(x)); x[!nzchar(x) | is.na(x)] <- NA_character_; x
}
bl_ti <- bl_td <- bl_te <- NULL
if (file.exists(BASELINE_PATH)) {
  bl_ti <- openxlsx::readWorkbook(BASELINE_PATH, sheet = "instruments")
  bl_td <- openxlsx::readWorkbook(BASELINE_PATH, sheet = "anomalous_dyads")
  bl_te <- tryCatch(openxlsx::readWorkbook(BASELINE_PATH, sheet = "eif_class_master"),
                    error = function(e) NULL)
} else {
  logit("WARNING: code baseline missing (data/template_snapshots/code_baseline.xlsx); falling back to any-filled-cell detection -- re-run 00a to establish the baseline.")
}
hp_n <- function(live_df, base_df, col, live_key, base_key) {
  lv <- norm_cells(live_df[[col]])
  if (is.null(base_df) || !col %in% names(base_df)) return(sum(!is.na(lv)))
  bv <- norm_cells(base_df[[col]])[match(live_key, base_key)]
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
          ratver = hp_n(td, bl_td, "rat_verify_flag", td_key, bl_td_key),
          eif_class_hp = if (is.null(te)) 0L else
            hp_n(te, bl_te, "eif_class",
                 norm_cells(te$instrument_id),
                 if (!is.null(bl_te)) norm_cells(bl_te$instrument_id) else NULL))
logit(paste("HP inputs beyond the code baseline:",
            paste(sprintf("%s=%d", names(n_in), n_in), collapse = ", ")))
if (sum(n_in) == 0)
  logit("No HP input beyond the code baseline -- nothing to merge; the checks below report the outstanding items.")

# --- instrument-level merges ------------------------------------------------
ti2 <- ti %>%
  transmute(instrument_id = as.character(instrument_id),
            instrument_name = if_else(filled(instrument_name),
                                      trimws(instrument_name), NA_character_),
            hp_d_sign     = as_date_flex(d_sign_if_different),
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
            hp_portal     = suppressWarnings(as.integer(portal_id)),
            hp_polcat_ver = suppressWarnings(as.integer(polcat_verified)),
            hp_polcat_vflag = suppressWarnings(as.integer(polcat_verify_flag)),
            hp_modality   = if_else(filled(deadline_modality),
                                    tolower(trimws(deadline_modality)),
                                    NA_character_),
            hp_club_auth  = suppressWarnings(as.integer(parent_club_auth)),
            hp_status     = if_else(filled(inst_status),
                                    tolower(trimws(inst_status)), NA_character_),
            hp_d_term     = as_date_flex(d_terminated),
            hp_status_src = if_else(filled(inst_status_source),
                                    trimws(inst_status_source), NA_character_),
            hp_term_vflag = suppressWarnings(as.integer(term_verify_flag)),
            hp_status_ver = if_else(filled(inst_status_verified),
                                    tolower(trimws(inst_status_verified)),
                                    NA_character_),
            hp_d_term_ver = as_date_flex(d_terminated_verified),
            hp_consent    = if_else(filled(consent_act),
                                    tolower(trimws(consent_act)), NA_character_),
            hp_eif_trig   = if_else(filled(eif_trigger),
                                    tolower(trimws(eif_trigger)), NA_character_),
            hp_eif_vflag  = suppressWarnings(as.integer(eif_verify_flag)),
            hp_d_eif_ver  = as_date_flex(d_eif_verified),
            hp_d_adopt    = as_date_flex(d_adopt_confirmed))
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
    portal_id = hp_portal,          # addendum 15A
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
         -hp_portal, -hp_polcat_ver, -hp_polcat_vflag,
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

# --- dyad-level corrections -------------------------------------------------
# Addendum 4 verified pairs supersede direct correction of d_rat: legacy
# values preserved as d_rat_orig, working d_rat = d_rat_final =
# coalesce(d_rat_verified, d_rat_orig). rat_verify_flag = 1 with a BLANK
# date is allowed for this pair: examined, confirmed still no deposit
# (stays censored) -- unlike the EIF pair where checked requires a date.
td2 <- td %>%
  transmute(instrument_id = as.character(instrument_id), member,
            hp_rat_vflag = suppressWarnings(as.integer(rat_verify_flag)),
            hp_d_rat_ver = as_date_flex(d_rat_verified)) %>%
  filter(!is.na(hp_rat_vflag) | !is.na(hp_d_rat_ver))
rat_pair_viol <- td2 %>% filter(!is.na(hp_d_rat_ver), !hp_rat_vflag %in% 1)
vcheck("d_rat_verified requires rat_verify_flag = 1 (addendum 4)",
       nrow(rat_pair_viol) == 0,
       if (nrow(rat_pair_viol)) paste("violations:",
         paste(sprintf("%s/%s", rat_pair_viol$instrument_id,
                       rat_pair_viol$member), collapse = ", ")) else "",
       hard = TRUE)
d <- d %>%
  left_join(td2, by = c("instrument_id", "member")) %>%
  mutate(
    rat_verify_flag = coalesce(hp_rat_vflag, 0L),
    d_rat_verified = hp_d_rat_ver,
    d_rat_orig = d_rat,
    d_rat_final = coalesce(d_rat_verified, d_rat),
    d_rat = d_rat_final,
    hp_rat_fix = as.integer(rat_verify_flag == 1),
    # censoring discipline: verified dates record what is true in the world;
    # a verified date after the cutoff stays censored in analysis until the
    # uniform cutoff refresh
    status = case_when(
      rat_verify_flag == 1 & !is.na(d_rat) & d_rat <= d_cutoff ~ 1L,
      rat_verify_flag == 1 ~ 0L,
      TRUE ~ status),
    flag_r1 = if_else(rat_verify_flag == 1, 0L, flag_r1),
    flag_r5 = as.integer(!is.na(d_rat) & d_rat < d_adopt)
  ) %>%
  select(-hp_rat_vflag, -hp_d_rat_ver)
rat_cov <- d %>%
  filter(instrument_id %in% td$instrument_id & member %in% td$member) %>%
  semi_join(td %>% transmute(instrument_id = as.character(instrument_id), member),
            by = c("instrument_id", "member")) %>%
  summarise(
    changed   = sum(rat_verify_flag == 1 &
                      (is.na(d_rat_orig) & !is.na(d_rat_verified) |
                         (!is.na(d_rat_orig) & !is.na(d_rat_verified) &
                            d_rat_verified != d_rat_orig))),
    confirmed = sum(rat_verify_flag == 1 &
                      ((is.na(d_rat_orig) & is.na(d_rat_verified)) |
                         (!is.na(d_rat_orig) & !is.na(d_rat_verified) &
                            d_rat_verified == d_rat_orig))),
    unchecked = sum(rat_verify_flag != 1))
logit(sprintf("Ratification verification coverage (addendum 4, anomalous dyads): %d checked-changed / %d checked-confirmed / %d unchecked.",
              rat_cov$changed, rat_cov$confirmed, rat_cov$unchecked))
n_beyond <- sum(d$rat_verify_flag == 1 & !is.na(d$d_rat_verified) &
                  d$d_rat_verified > d$d_cutoff)
if (n_beyond > 0)
  logit(sprintf("CENSORING DISCIPLINE: %d verified deposit date(s) postdate the cutoff -- recorded but censored in analysis. Refresh the cutoff in ONE uniform sweep for all instruments (never selectively) to admit them.",
                n_beyond))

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
d <- d %>%
  mutate(
    d_end = pmin(if_else(is.na(d_rat),
                         pmin(d_cutoff, coalesce(d_terminated, d_cutoff)),
                         d_rat), d_cutoff),
    censor_class = case_when(
      status == 1 ~ NA_character_,
      !is.na(d_terminated) & d_terminated <= d_cutoff ~ "window_closed",
      TRUE ~ "cutoff"),
    dur_adopt = as.numeric(d_end - d_adopt) / 30.44,
    dur_sign = as.numeric(d_end - d_sign) / 30.44,
    dur_deadline = as.numeric(d_end - d_deadline) / 30.44,
    dur_eif_legacy = as.numeric(d_rat - d_eif) / 30.44
  )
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
vcheck("deadline_type coverage (blank = not yet coded, distinct from 'none')",
       all(!is.na(inst$deadline_type)),
       sprintf("%d of %d coded", sum(!is.na(inst$deadline_type)), nrow(inst)))
# presumptive x rat_type 1-3 co-occurrence: review list, NOT a gate failure
# (deferral clauses belong to lapse-of-time EIF instruments outside this
# sample; every instrument here is rat_type 1-3 by construction)
# addendum 14C amends addendum 1: presumptive is LEGITIMATE structure under
# rat_type 4 (per-state deferral is that class's design) -- the review flag
# now covers rat_type 1-3 only
presum <- inst %>%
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
eifstate_viol <- d %>%
  filter(rat_type == 1, accession == 0, signatory_defined != 1,
         !external_pivots %in% 1,   # addendum 7 exemption
         !is.na(d_eif_state), d_eif_state != d_eif) %>%
  distinct(instrument_id)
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
vcheck("addendum 13A: accession_open coded for every rat_type 3/4 instrument (mandatory)",
       all(!is.na(inst$accession_open[inst$rat_type %in% 3:4])),
       sprintf("%d of %d coded",
               sum(!is.na(inst$accession_open[inst$rat_type %in% 3:4])),
               sum(inst$rat_type %in% 3:4)))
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
vcheck("addendum 9A: consent_act explicitly coded for every in-sample instrument",
       all(!is.na(inst$consent_act)),
       sprintf("%d of %d coded", sum(!is.na(inst$consent_act)), nrow(inst)))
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
vcheck("addendum 9B: eif_trigger coded for every rat_type 4 instrument",
       all(!is.na(inst$eif_trigger[inst$rat_type == 4])),
       sprintf("%d of %d coded",
               sum(!is.na(inst$eif_trigger[inst$rat_type == 4])),
               sum(inst$rat_type == 4)))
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
sig_rt1_wrong <- inst %>%
  filter(signatory_defined == 1, rat_type == 1, !is.na(n_signatories),
         n_signatories < members_at_adoption)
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
vcheck("addendum 7: external_pivots explicitly coded (0/1) for every in-sample instrument",
       all(!is.na(inst$external_pivots)),
       sprintf("%d of %d coded", sum(!is.na(inst$external_pivots)), nrow(inst)))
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
phantom <- d %>%
  filter(signatory_defined == 1 | external_pivots %in% 1, accession == 1) %>%
  group_by(instrument_id) %>%
  mutate(asean_pool = first(activating_set_n) - coalesce(first(n_external), 0L),
         slots = pmax(0L, asean_pool - first(members_at_adoption)),
         n_acc = n()) %>%
  ungroup() %>%
  filter(n_acc > slots) %>%
  select(instrument_id, member, status, d_rat, flag_r1, slots, n_acc)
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
vcheck("k_required present for every rat_type 2 instrument (R7)",
       all(!is.na(inst$k_required[inst$rat_type == 2])),
       sprintf("%d of 24 filled",
               sum(!is.na(inst$k_required[inst$rat_type == 2]))))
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
       all(!is.na((d %>% distinct(instrument_id, instrument_name))$instrument_name)),
       sprintf("%d of %d named", n_in["name"], nrow(inst)))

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
  eif_mismatch <- te %>%
    select(instrument_id, eif_class) %>%   # te has its own rat_type column; use d's
    filter(instrument_id %in% in_sample_ids, !is.na(eif_class)) %>%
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
    logit(sprintf("R9-3B: master eif_class saved to data/eif_class_master.rds (%d classified of %d) -- consumed by 01's scope table.",
                  sum(!is.na(te$eif_class)), nrow(te)))
    d <- d %>%
      select(-any_of(c("eif_class", "eif_note"))) %>%
      left_join(te %>% select(instrument_id, eif_class, eif_note),
                by = "instrument_id")
  }
}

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
  if (nrow(eifstate_viol) > 0)
    tibble(item = "R9-3A: post-EIF deposit under unanimity (R6 review)",
           instrument_id = eifstate_viol$instrument_id, member = NA_character_,
           detail = "d_eif_state != d_eif on the pivotal set; suspected rat_type miscoding or EIF error"),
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
           detail = sprintf("member outside the pool at signature (%d accession dyads vs %d future-member slots)%s",
                            phantom$n_acc, phantom$slots,
                            ifelse(phantom$flag_r1 == 1 | !is.na(phantom$d_rat),
                                   "; CARRIES A RATIFICATION RECORD -- data error", ""))),
  if (nrow(sig_posteif_dyads) > 0)
    tibble(item = "addendum 6: post-EIF deposit on signatory-defined instrument (candidate accession or data error)",
           instrument_id = sig_posteif_dyads$instrument_id,
           member = sig_posteif_dyads$member,
           detail = sprintf("d_rat %s > d_eif %s", sig_posteif_dyads$d_rat,
                            sig_posteif_dyads$d_eif)),
  if (nrow(consent_before_parent) > 0)
    tibble(item = "addendum 11A: consent precedes own parent ratification",
           instrument_id = consent_before_parent$instrument_id,
           member = consent_before_parent$member,
           detail = sprintf("d_rat %s < parent d_rat %s",
                            consent_before_parent$d_rat,
                            consent_before_parent$d_parent_rat)),
  if (nrow(term_date_missing) > 0)
    tibble(item = "addendum 12: terminated without d_terminated (HP date hunt)",
           instrument_id = term_date_missing$instrument_id,
           member = NA_character_,
           detail = "status terminated but no termination/supersession date -- censoring inert until dated; never guessed"),
  if (nrow(dep_after_term) > 0)
    tibble(item = "addendum 12: deposit postdates termination",
           instrument_id = dep_after_term$instrument_id,
           member = dep_after_term$member,
           detail = sprintf("d_rat %s > d_terminated %s -- data error or supersession-date error; event kept as recorded pending resolution",
                            dep_after_term$d_rat, dep_after_term$d_terminated)),
  if (nrow(term_before_eif) > 0)
    tibble(item = "addendum 12: termination precedes entry into force",
           instrument_id = term_before_eif$instrument_id,
           member = NA_character_,
           detail = sprintf("d_terminated %s < d_eif %s -- if genuine, candidate not_yet_in_force-then-abandoned handling (case-by-case)",
                            term_before_eif$d_terminated,
                            term_before_eif$d_eif)),
  if (any(d$instrument_id %in% c("32.1", "32.2")))
    tibble(item = "addendum 13E: pilot facts pending CIL confirmation",
           instrument_id = c("32.1", "32.2"), member = NA_character_,
           detail = c("First Pilot: confirm pivotal roster BRN/MYS/SGP, joiner sequence THA 2011-10-25 / KHM 2015-07-07 / MMR 2016-02-24, collective EIF = third pivotal deposit (recorded 2010-10-25), termination 2020-09-20",
                      "Second Pilot: CONFIRM instrument ID 32.2; supply pivotal deposit dates IDN/PHL/LAO (anomalous-dyads sheet) and d_eif (= third pivotal deposit, verified pair); confirm events VNM 2014-12-19 / THA 2015-05-01 and termination 2020-09-20")),
  if (!isTRUE(any(inst$instrument_id == "32.4" & inst$eif_verify_flag == 1)))
    tibble(item = "addendum 13E: 32.4 candidate clause-cap-recorded-as-EIF",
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
           detail = sprintf("legacy d_eif %s%s -- forced NA (verified-absent); confirm the status or correct the EIF",
                            nyif_contra$d_eif_orig,
                            ifelse(is.na(nyif_contra$d_eif_verified), "",
                                   sprintf(" (and a VERIFIED date %s!)",
                                           nyif_contra$d_eif_verified)))),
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
  tibble(item = "addendum 15C live case: Contractors Agreement EIF/PHL contradiction",
         instrument_id = "67", member = "PHL",
         detail = "CIL-reported EIF 1988-06-19 (entered in d_eif_verified as-reported) vs PHL sixth ratification 1988-06-22 -- one date is wrong (20/05 misread as 22/06, or EIF should be 22/07); Secretariat record is the tiebreaker, R10 to pull"),
  tibble(item = "addendum 15B: second direct polcat edit retrofitted (not named in the addendum)",
         instrument_id = "16", member = NA_character_,
         detail = "baseline diff found live 15 vs legacy 10 (same pre-column direct-edit pattern as ATIC); restored to legacy and re-entered as polcat_verified = 15, flag 1 -- please confirm"),
  tibble(item = "addendum 15F entry 15: ATISA eif_class / scope decision",
         instrument_id = "61", member = NA_character_,
         detail = "in sample as rat_type 1 with the deposit_unanimous prefill, but entry 15 calls it the auto_deferral flagship (EIF 2021-04-05 precedes most deposits) -- recode eif_class and decide scope membership"),
  tibble(item = "addendum 14 seeds: pending verification",
         instrument_id = c("47", "52.10", NA_character_),
         member = NA_character_,
         detail = c("TAGP candidate (adopted 2002-07-05; CONFIRM mapping): fill sunset_years from Art VIII.4; EIF from CIL (recorded 2004-05-21); extension status pending AMEM/sectoral records",
                    "Tourism Professionals MRA candidate (adopted 2012-11-09; CONFIRM mapping): Art 9.2 verification pending -- the rat_type 4 call locks in or is revisited; eif_trigger left blank meanwhile",
                    "Flight Crew Licensing MRA (Part B seed): no confident ID match in the corpus -- identify the instrument and code not_yet_in_force with inst_status_source")),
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
           detail = "still excluded from duration models"),
  if (nrow(eif_mismatch) > 0)
    tibble(item = "R9-3B: in-sample eif_class vs rat_type mismatch",
           instrument_id = eif_mismatch$instrument_id, member = NA_character_,
           detail = sprintf("eif_class '%s' but rat_type %d",
                            eif_mismatch$eif_class, eif_mismatch$rat_type)),
  if (nrow(eif_stray) > 0)
    tibble(item = "R9-3B: deposit_* class outside ratification sample (candidate omission)",
           instrument_id = eif_stray$instrument_id, member = NA_character_,
           detail = sprintf("eif_class '%s'; not an error to auto-fix",
                            eif_stray$eif_class)),
  if (nrow(eif_nonestated) > 0)
    tibble(item = "R9-3B: none_stated -- HP double-check",
           instrument_id = eif_nonestated$instrument_id, member = NA_character_,
           detail = "no EIF clause identified")
)
if (nrow(review) > 0) {
  write.csv(review, "output/hp_review_list.csv", row.names = FALSE)
  logit(sprintf("Review list persisted to output/hp_review_list.csv (%d items).",
                nrow(review)))
} else if (file.exists("output/hp_review_list.csv")) {
  file.remove("output/hp_review_list.csv")
  logit("Review list empty; stale output/hp_review_list.csv removed.")
} else {
  logit("Review list empty.")
}

# --- save -------------------------------------------------------------------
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
