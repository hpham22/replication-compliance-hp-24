# =============================================================================
# 00b_construct_panel.R
# Counting-process (member-state x instrument x year) panel for time-varying
# Cox models, from the repaired dyad file.
# Input : data/ratification_final.rds (HP-merged, from 00c) when it exists,
#         else data/ratification_repaired.rds
# Output: data/panel_main.rds  (interval panel, listwise-capable; carries the
#                               deferral-extension rows flagged deferral_ext = 1
#                               -- load_main_panel() drops them by default)
#         data/panel_mi.rds    (mice mids object, m = 20, covariates only)
#         data/dyads.rds       (dyad-level file, ESTIMATION SAMPLE, for KM
#                               plots / descriptives)
#         data/dyads_all.rds   (every risk-eligible dyad incl. the class-
#                               excluded instruments, for family descriptives)
#         output/panel_log.txt
#
# Design (plan section 2):
# * Rows run from adoption year to min(ratification year, cutoff); interval
#   bounds t_start/t_stop in months since adoption; event = 1 in the
#   ratification interval only.
# * Covariates are merged by member-year and lagged one year (values at t-1
#   predict the hazard in t). The member-year covariate table is harvested
#   from the source file itself (each row records covariates at `year`);
#   coverage is therefore limited to observed measurement years -- a full
#   member-year refresh from the original sources (KOF, V-Dem, WGI, ...) is
#   an HP/external-data item and logged as such.
# * Preference divergence: KOF z-scores vs the ASEAN mean at the ADOPTION
#   year (fixed per dyad) as in the draft, plus a time-varying variant.
# * MI: mice, m = 20, covariates only (never outcome/duration/status),
#   including the Nelson-Aalen cumulative-hazard estimate per White-Royston.
# Validation gates abort the script on failure.
# =============================================================================

suppressMessages({
  library(dplyr)
  library(tidyr)
  library(purrr)
  library(lubridate)
  library(survival)
  library(mice)
})

set.seed(20260720)
# outputs as UTF-8 whatever the session locale (see _helpers.R)
if (!isTRUE(l10n_info()[["UTF-8"]]))
  invisible(suppressWarnings(try(Sys.setlocale("LC_CTYPE", "C.UTF-8"), silent = TRUE)))

log_lines <- character(0)
logit <- function(...) {
  msg <- paste0(...)
  log_lines <<- c(log_lines, msg)
  cat(msg, "\n")
}
gate <- function(label, pass, detail = "") {
  status <- if (pass) "PASS" else "FAIL"
  logit(sprintf("[GATE %s] %s%s", status, label,
                if (nzchar(detail)) paste0(" -- ", detail) else ""))
  if (!pass) {
    writeLines(log_lines, "output/panel_log.txt")
    stop(sprintf("Validation gate failed: %s", label))
  }
  invisible(TRUE)
}

# prefer the HP-merged final file (produced by 00c) when it exists
src <- if (file.exists("data/ratification_final.rds"))
  "data/ratification_final.rds" else "data/ratification_repaired.rds"
d <- readRDS(src)
logit(sprintf("Loaded %s: %d dyads, %d instruments.",
              src, nrow(d), n_distinct(d$instrument_id)))

MONTH <- 30.44
ONE_DAY <- 1 / MONTH

# --- 1. Member-year covariate table (harvest + consistency check) -----------
cov_vars <- c("kofgi", "kofecgi", "kofecgidj", "koffigi", "koffigidj",
              "kofsogi", "kofingi", "kofpogi",
              "polity2", "e_polity2", "e_boix_regime", "v2x_regime_amb",
              "v2clrspct", "v2x_rule", "ge_wgi", "rq_wgi",
              "econ_fredom", "trade_open", "e_gdppc", "W4")
my_raw <- d %>%
  filter(!is.na(year)) %>%
  select(member, year, all_of(cov_vars)) %>%
  distinct()
dup_chk <- my_raw %>%
  group_by(member, year) %>%
  summarise(across(all_of(cov_vars),
                   ~ n_distinct(round(na.omit(.x), 8)) > 1),
            .groups = "drop") %>%
  pivot_longer(-c(member, year)) %>%
  filter(value)
# Known raw-file inconsistency: polity2 was hand-merged from more than one
# Polity release and conflicts on a few member-years; resolve by preferring
# the value that agrees with the (internally consistent) V-Dem-hosted
# e_polity2 series, else the first value; list conflicts for HP.
polity_conf <- dup_chk %>% filter(name == "polity2")
if (nrow(polity_conf) > 0) {
  logit(sprintf("polity2 conflicts in raw file for %d member-years (%s); resolved by preferring the value matching e_polity2 -- HP to confirm the intended Polity release:",
                nrow(polity_conf),
                paste(paste(polity_conf$member, polity_conf$year), collapse = "; ")))
}
member_year <- my_raw %>%
  group_by(member, year) %>%
  summarise(across(setdiff(cov_vars, "polity2"), ~ first(na.omit(.x))),
            polity2 = {
              v <- na.omit(polity2); e <- na.omit(e_polity2)
              if (length(v) == 0) NA_real_
              else if (length(unique(v)) > 1 && length(e) > 0 &&
                       any(v == e[1])) v[v == e[1]][1]
              else v[1]
            },
            .groups = "drop")
for (i in seq_len(nrow(polity_conf))) {
  res <- member_year %>%
    filter(member == polity_conf$member[i], year == polity_conf$year[i])
  logit(sprintf("    %s %d -> polity2 = %g", res$member, res$year, res$polity2))
}
n_conflict_other <- nrow(dup_chk %>% filter(name != "polity2"))
logit(sprintf("Member-year covariate harvest: %d member-years (%d-%d), %d variables; non-polity2 conflicts: %d.",
              nrow(member_year), min(member_year$year), max(member_year$year),
              length(cov_vars), n_conflict_other))
gate("member-year harvest internally consistent outside documented polity2 conflicts",
     n_conflict_other == 0)
logit("NOTE (BLOCKED-adjacent): coverage limited to years observed in the source file; full member-year covariate refresh from original sources is an HP/external item.")

# --- 2. Dyad-level file -----------------------------------------------------
# R9 addendum 11A: structurally ineligible dyads (gated instrument, member
# never ratified the parent) carry no risk interval -- excluded from the
# risk set entirely and tallied separately from censored dyads.
# R9 addendum 12 adds: ineligible = 3 (participants-only club, member never
# joined), plus termination censoring -- d_end from 00c already closes
# unratified windows at d_terminated; censor_class partitions censored
# dyads into cutoff vs window_closed.
if (!"ineligible" %in% names(d)) d$ineligible <- 0L
if (!"d_parent_rat" %in% names(d)) d$d_parent_rat <- as.Date(NA)
if (!"d_terminated" %in% names(d)) d$d_terminated <- as.Date(NA)
if (!"inst_status" %in% names(d)) d$inst_status <- NA_character_
if (!"censor_class" %in% names(d))
  d$censor_class <- if_else(d$status == 1, NA_character_, "cutoff")
if (!"accession_open" %in% names(d)) d$accession_open <- NA_character_
if (!"joiner" %in% names(d)) d$joiner <- 0L
if (!"act_type" %in% names(d)) d$act_type <- NA_character_
if (!"flag_a13e" %in% names(d)) d$flag_a13e <- 0L
# R9 addendum 16 columns (absent when 00b runs on the repaired file)
a16_defaults <- list(in_estimation_sample = 1L, deferral_ext = 0L,
                     class_excluded = NA_character_, eif_class = NA_character_,
                     d_eif_ext = as.Date(NA), anomaly_ww = 0L,
                     deposit_batch_id = NA_character_, batch_size = NA_integer_,
                     joint_instrument = 0L, accession_membership = NA_integer_,
                     accession_act = 0L, flag_other_act = 0L,
                     d_rat_source = "legacy", verified_absent = FALSE,
                     d_eif_window = as.Date(NA), in_force_at_cutoff = NA_integer_,
                     parent_family = NA_real_, afas_track = NA_character_,
                     eif_trigger = NA_character_)
for (nm in names(a16_defaults))
  if (!nm %in% names(d)) d[[nm]] <- a16_defaults[[nm]]
if (all(is.na(d$parent_family)))
  d$parent_family <- floor(suppressWarnings(as.numeric(d$instrument_id)))
if (all(is.na(d$accession_membership))) d$accession_membership <- d$accession
if (all(is.na(d$in_force_at_cutoff))) {
  d$d_eif_window <- if_else(!is.na(d$d_eif) & d$d_eif <= d$d_cutoff, d$d_eif, as.Date(NA))
  d$in_force_at_cutoff <- as.integer(!is.na(d$d_eif_window))
}
# addendum 16B: class-driven sample composition. Instruments whose master
# eif_class is not a deposit_* class carry no ratification trigger and leave
# the risk set; they are tallied separately (never censored laggards). The
# six auto_deferral instruments are carried as a flagged EXTENSION
# (deferral_ext = 1; rat_type 4, eif_trigger = fixed_date_individual,
# collective date = d_sign + deadline_days) that load_main_panel() admits only
# with include_deferral_extension = TRUE.
excl <- d %>% filter(in_estimation_sample == 0) %>%
  group_by(class_excluded) %>%
  summarise(instruments = n_distinct(instrument_id), dyads = n(),
            dated = sum(!is.na(d_rat)),
            ids = paste(unique(instrument_id), collapse = ", "), .groups = "drop")
if (nrow(excl) > 0) {
  for (i in seq_len(nrow(excl)))
    logit(sprintf("Addendum 16B: class %s -- %d instrument(s), %d dyad(s) (%d dated) OUT of the estimation sample: %s.",
                  excl$class_excluded[i], excl$instruments[i], excl$dyads[i],
                  excl$dated[i], excl$ids[i]))
  logit(sprintf("Addendum 16B deferral extension (default OFF): %d auto_deferral instrument(s) carry %d dyad(s), of which %d dated (%d within the analysis window) -- available as rat_type 4 / fixed_date_individual through load_main_panel(include_deferral_extension = TRUE).",
                n_distinct(d$instrument_id[d$deferral_ext == 1]),
                sum(d$deferral_ext == 1),
                sum(d$deferral_ext == 1 & !is.na(d$d_rat)),
                sum(d$deferral_ext == 1 & d$status == 1)))
}
d <- d %>%
  mutate(rat_type_class = rat_type,
         rat_type = if_else(deferral_ext == 1, 4, as.numeric(rat_type)),
         eif_trigger = if_else(deferral_ext == 1, "fixed_date_individual", eif_trigger),
         d_eif = if_else(deferral_ext == 1, d_eif_ext, d_eif),
         # nobody is pivotal on a deferral instrument: no R6 accession
         # exclusion applies within the extension
         accession = if_else(deferral_ext == 1, 0L, as.integer(accession)))
# addendum 16J: Timor-Leste has accession records dated 2025-11-24; no
# Timor-Leste dyad enters any risk set
ASEAN10 <- c("BRN", "KHM", "IDN", "LAO", "MYS", "MMR", "PHL", "SGP", "THA", "VNM")
gate("addendum 16J: no Timor-Leste (or other non-ASEAN-10) dyad in the dyad file",
     all(d$member %in% ASEAN10),
     sprintf("members: %s", paste(sort(unique(d$member)), collapse = " ")))
# addendum 13B: staged accession -> risk entry at the clause trigger; the
# trigger lives in free-text eif_note and is hand-coded when it appears
if (any(d$accession_open %in% "staged"))
  logit("Addendum 13B: staged-accession instrument(s) present -- risk entry uses adoption until the clause trigger date is hand-coded (00c review list).")
inelig <- d %>% filter(ineligible %in% c(1L, 3L))
saveRDS(inelig, "data/ineligible_dyads.rds")
if (any(inelig$ineligible == 1))
  logit(sprintf("Addendum 11A: %d structurally ineligible dyad(s) excluded from the risk set (never ratified the gating parent): %s. Tallied separately -- NOT censored laggards.",
                sum(inelig$ineligible == 1),
                paste(sprintf("%s/%s",
                              inelig$instrument_id[inelig$ineligible == 1],
                              inelig$member[inelig$ineligible == 1]),
                      collapse = ", ")))
if (any(inelig$ineligible == 3))
  logit(sprintf("Addendum 12: %d club non-participant dyad(s) excluded from the risk set (participants-only instrument; member never joined): %s. Tallied separately -- NOT censored laggards.",
                sum(inelig$ineligible == 3),
                paste(sprintf("%s/%s",
                              inelig$instrument_id[inelig$ineligible == 3],
                              inelig$member[inelig$ineligible == 3]),
                      collapse = ", ")))
dyads <- d %>%
  filter(flag_r5 == 0, ineligible == 0) %>%
  mutate(
    in_panel = as.integer(in_estimation_sample == 1 | deferral_ext == 1),
    # gated dyads enter the risk set at max(adoption, own parent-ratification)
    d_entry = pmax(d_adopt,
                   if_else(!is.na(parent_instrument) & !is.na(d_parent_rat),
                           d_parent_rat, d_adopt)),
    dur = pmax(dur_adopt, ONE_DAY),     # same-day ratifications -> 1 day
    flag_zero_dur = as.integer(dur_adopt <= 0),
    event = status,
    adopt_year = year(d_adopt)
  )
# Same-day family deposits (member ratifies parent and gated protocol on
# one day) are legitimate instant risk: floor to a one-day interval, like
# same-day ratifications. Only GATED dyads whose entry strictly postdates
# their endpoint (parent ratified after the cutoff, or the 00c-reviewed
# consent-before-parent inconsistency) carry no risk interval.
dyads <- dyads %>%
  mutate(d_entry = if_else(!is.na(parent_instrument) & event == 1 &
                             !is.na(d_parent_rat) & d_parent_rat == d_rat,
                           pmax(d_adopt, d_end - 1), d_entry))
entry_after_end <- dyads %>%
  filter(!is.na(parent_instrument), d_entry >= d_end)
if (nrow(entry_after_end) > 0) {
  logit(sprintf("Addendum 11A: %d gated dyad(s) with risk entry at/after their endpoint excluded (parent ratified after cutoff, or consent-before-parent under 00c review): %s.",
                nrow(entry_after_end),
                paste(sprintf("%s/%s", entry_after_end$instrument_id,
                              entry_after_end$member), collapse = ", ")))
  saveRDS(bind_rows(inelig, entry_after_end %>% mutate(ineligible = 2L)),
          "data/ineligible_dyads.rds")
  dyads <- dyads %>%
    filter(is.na(parent_instrument) | d_entry < d_end)
}
# every risk-eligible dyad, class-excluded instruments included (family
# descriptives in 01 read this); the estimation sample and the flagged
# deferral extension go on to the panel
dyads_all <- dyads
dyads <- dyads %>% filter(in_panel == 1)
n_zero <- sum(dyads$flag_zero_dur[dyads$deferral_ext == 0])
logit(sprintf("Dyads: %d risk-eligible (%d flag_r5 excluded) -- %d in the estimation sample, %d in the deferral extension (flagged), %d on class-excluded instruments (out of the risk set); %d same-day ratifications floored at one day in the estimation sample.",
              nrow(dyads_all), sum(d$flag_r5), sum(dyads$deferral_ext == 0),
              sum(dyads$deferral_ext == 1), sum(dyads_all$in_panel == 0), n_zero))
# addendum 16C: a date that belongs to another legal act is no event, and an
# accession-typed act never enters as a zero-duration ratification
zero_ev <- dyads %>% filter(event == 1, flag_zero_dur == 1, deferral_ext == 0)
gate("addendum 16C: no zero-duration event is an accession-typed or other-act record (63.1/VNM)",
     !any(zero_ev$accession_act == 1 | zero_ev$flag_other_act == 1) &&
       !any(dyads$event == 1 & dyads$flag_other_act == 1),
     sprintf("%d zero-duration event(s) in the estimation sample%s", nrow(zero_ev),
             if (nrow(zero_ev)) paste0(": ", paste(sprintf("%s/%s", zero_ev$instrument_id, zero_ev$member),
                                                   collapse = ", ")) else ""))
# addendum 16J: cutoff masking on both final columns
cut_date <- d$d_cutoff[1]
n_rat_beyond <- sum(!is.na(dyads_all$d_rat) & dyads_all$d_rat > cut_date)
eif_beyond <- dyads_all %>% filter(!is.na(d_eif), d_eif > cut_date) %>% distinct(instrument_id, d_eif)
gate("addendum 16J: no event is dated after the cutoff (deposits after it are censored dyads)",
     !any(dyads_all$event == 1 & dyads_all$d_rat > cut_date, na.rm = TRUE) &&
       all(dyads_all$d_end <= cut_date),
     sprintf("cutoff %s; %d deposit(s) dated after it, all censored", cut_date, n_rat_beyond))
gate("addendum 16J: an EIF after the cutoff counts as not yet in force within the window",
     all(dyads_all$in_force_at_cutoff[!is.na(dyads_all$d_eif) & dyads_all$d_eif > cut_date] == 0) &&
       all(is.na(dyads_all$d_eif_window[!is.na(dyads_all$d_eif) & dyads_all$d_eif > cut_date])),
     sprintf("%d instrument(s) masked%s", nrow(eif_beyond),
             if (nrow(eif_beyond)) paste0(": ", paste(sprintf("%s (%s)", eif_beyond$instrument_id, eif_beyond$d_eif),
                                                      collapse = ", ")) else ""))

# addendum 12: censored dyads partition into cutoff-censored ('still
# pending') vs window-closed (terminated instrument -- ratification legally
# impossible after d_terminated). This is the re-baselined censored-pair
# identity: the old all-censored-at-cutoff count shifts legitimately as
# termination dates arrive (reclassification reported instrument by
# instrument in the 00c merge log).
# (a deposit dated after the cutoff, or a date belonging to another legal act,
# is a censored dyad whose censor_class is 'cutoff' -- addendum 16J / 16C)
cens_cut <- sum(dyads$event == 0 & dyads$censor_class %in% "cutoff")
cens_win <- sum(dyads$event == 0 & dyads$censor_class %in% "window_closed")
logit(sprintf("Addenda 12/14A censoring tally: %d cutoff-censored; %d window-closed (administratively censored at d_terminated -- terminated or expired instruments).",
              cens_cut, cens_win))
gate("addendum 12: censor_class partitions the censored dyads (cutoff + window_closed)",
     cens_cut + cens_win == sum(dyads$event == 0),
     sprintf("%d censored dyads total", sum(dyads$event == 0)))

# Adoption-year preference divergence (fixed per dyad, as in the draft)
adopt_z <- dyads %>%
  distinct(instrument_id, adopt_year) %>%
  left_join(member_year %>% select(member, year, kofgi, kofecgi, kofecgidj),
            by = c("adopt_year" = "year"), relationship = "many-to-many") %>%
  group_by(instrument_id) %>%
  mutate(across(c(kofgi, kofecgi, kofecgidj),
                ~ (.x - mean(.x, na.rm = TRUE)) / sd(.x, na.rm = TRUE),
                .names = "z{.col}_adopt")) %>%
  ungroup() %>%
  select(instrument_id, member, zkofgi_adopt, zkofecgi_adopt, zkofecgidj_adopt)
dyads <- dyads %>%
  left_join(adopt_z, by = c("instrument_id", "member")) %>%
  mutate(above_consensus = as.integer(zkofecgi_adopt > 0))
logit(sprintf("Adoption-year KOF z-scores: coverage %d / %d dyads (limited by harvested member-year coverage at adoption years).",
              sum(!is.na(dyads$zkofecgi_adopt)), nrow(dyads)))

# z-scores for the class-excluded dyads too (family descriptives only)
dyads_all <- dyads_all %>%
  left_join(adopt_z, by = c("instrument_id", "member")) %>%
  mutate(above_consensus = as.integer(zkofecgi_adopt > 0))
saveRDS(dyads_all, "data/dyads_all.rds")
saveRDS(dyads %>% filter(deferral_ext == 0), "data/dyads.rds")

# --- 3. Counting-process intervals -----------------------------------------
panel <- dyads %>%
  select(instrument_id, member, d_adopt, d_end, dur, event, adopt_year,
         rat_type, polcat, type, avzcomplex, delms, k_required, k_share,
         members_at_adoption, legacy_no_dl, clmv, accession,
         d_entry,
         any_of(c("d_deadline", "deadline_days", "deadline_anchor",
                  "deadline_type", "has_deadline", "hard_deadline",
                  "dur_deadline", "instrument_name",
                  "flag_sign_diff", "dur_sign", "hp_rat_fix",
                  "n_signatories", "signatory_defined", "external_pivots",
                  "n_external", "activating_set_n", "asean_share",
                  "consent_act", "eif_trigger", "eif_lag_late",
                  "eif_state_basis", "parent_instrument", "d_parent_rat",
                  "threshold_composite", "inst_status", "d_terminated",
                  "censor_class", "accession_open", "joiner", "act_type",
                  "flag_a13e",
                  # R9 addendum 16
                  "deferral_ext", "in_estimation_sample", "class_excluded",
                  "eif_class", "rat_type_class", "anomaly_ww",
                  "deposit_batch_id", "batch_size", "joint_instrument",
                  "accession_membership", "accession_act", "flag_other_act",
                  "d_rat_source", "d_eif", "d_eif_window", "in_force_at_cutoff",
                  "parent_family", "afas_track", "d_rat", "d_sign")),
         flag_r1, flag_zero_dur, flag_r4_status, flag_cutoff_filler,
         zkofgi_adopt, zkofecgi_adopt, zkofecgidj_adopt, above_consensus) %>%
  mutate(end_year = pmax(year(d_end), adopt_year),
         entry_year = pmax(year(d_entry), adopt_year)) %>%
  rowwise() %>%
  mutate(ivl = list(tibble(cal_year = entry_year:end_year))) %>%
  ungroup() %>%
  unnest(ivl) %>%
  mutate(
    ivl_start_date = pmax(d_entry, d_adopt, as.Date(paste0(cal_year, "-01-01"))),
    ivl_end_date   = pmin(d_adopt + dur * MONTH,
                          as.Date(paste0(cal_year + 1, "-01-01"))),
    t_start = as.numeric(ivl_start_date - d_adopt) / MONTH,
    t_stop  = pmin(as.numeric(ivl_end_date - d_adopt) / MONTH, dur)
  ) %>%
  filter(t_stop > t_start) %>%
  group_by(instrument_id, member) %>%
  arrange(t_start, .by_group = TRUE) %>%
  mutate(event_ivl = as.integer(event == 1 & row_number() == n())) %>%
  ungroup()

# --- 4. Lagged member-year covariate merge ---------------------------------
panel <- panel %>%
  mutate(cov_year = cal_year - 1) %>%
  left_join(member_year, by = c("member", "cov_year" = "year"))

# time-varying preference divergence (robustness variant): z vs ASEAN mean
# among values observed in the lagged year
tv_z <- member_year %>%
  group_by(year) %>%
  mutate(zkofecgi_tv = (kofecgi - mean(kofecgi, na.rm = TRUE)) /
           sd(kofecgi, na.rm = TRUE)) %>%
  ungroup() %>%
  select(member, year, zkofecgi_tv)
panel <- panel %>%
  left_join(tv_z, by = c("member", "cov_year" = "year"))
cov_cover <- panel %>%
  summarise(across(c(kofecgi, polity2, ge_wgi, trade_open, e_gdppc, W4),
                   ~ mean(!is.na(.x))))
logit(paste("Lagged covariate coverage on panel rows:",
            paste(sprintf("%s %.0f%%", names(cov_cover), 100 * unlist(cov_cover)),
                  collapse = "; ")))

# instrument-level factor coding (four levels per R9 addendum 5); reference =
# participating-only so unanimity coefficients read as the flattening against
# the least-interdependent baseline present. Addendum 5 leaves the final
# rt4-vs-rt3 reference choice to the model stage; empty levels are dropped so
# the factor is estimable before any rat_type 4 instruments are coded.
panel <- panel %>%
  mutate(rat_type_f = droplevels(factor(rat_type, levels = c(1, 2, 3, 4),
                                        labels = c("unanimous", "subset",
                                                   "participating",
                                                   "individual"))),
         rat_type_f = relevel(rat_type_f,
                              ref = if ("participating" %in% levels(rat_type_f))
                                "participating" else levels(rat_type_f)[1]),
         decade = factor(paste0(10 * (adopt_year %/% 10), "s")))

# --- 5. Validation gates ----------------------------------------------------
logit("")
logit("--- Validation gates ---")
exp_ivl <- dyads %>%
  mutate(end_year = pmax(year(d_adopt + dur * MONTH -
                                if_else(dur > ONE_DAY, 0, -1)), adopt_year)) %>%
  summarise(n = sum(pmax(year(pmin(d_adopt + dur * MONTH, d_end)), adopt_year) -
                      adopt_year + 1)) %>% pull(n)
obs_per_dyad <- panel %>% count(instrument_id, member)
gate("addendum 16B: deferral-extension rows are flagged and coded rat_type 4",
     all(panel$rat_type[panel$deferral_ext == 1] == 4) &&
       !any(panel$in_estimation_sample == 0 & panel$deferral_ext == 0),
     sprintf("%d extension row(s) on %d instrument(s); %d estimation-sample rows",
             sum(panel$deferral_ext == 1),
             n_distinct(panel$instrument_id[panel$deferral_ext == 1]),
             sum(panel$deferral_ext == 0)))
gate("row-count identity: sum of per-dyad intervals matches expectation",
     nrow(panel) <= exp_ivl && nrow(panel) >= nrow(dyads),
     sprintf("%d interval rows for %d dyads (upper bound %d; boundary-empty intervals dropped)",
             nrow(panel), nrow(dyads), exp_ivl))
gate("every dyad appears in the panel", nrow(obs_per_dyad) == nrow(dyads))
gate("no t_stop <= t_start", all(panel$t_stop > panel$t_start))
ev_chk <- panel %>%
  group_by(instrument_id, member) %>%
  summarise(ok = (sum(event_ivl) == first(event)) &&
              all(event_ivl[-n()] == 0), .groups = "drop")
gate("event only in final interval; censored dyads event = 0 throughout",
     all(ev_chk$ok))
# baseline-fact gate: always computed on the REPAIRED file, not the
# HP-merged final file -- legitimate HP corrections (d_rat fixes) shift the
# post-merge medians, but the raw data must still reproduce the plan's
# calibration values
d_base <- if (identical(src, "data/ratification_repaired.rds")) d else
  readRDS("data/ratification_repaired.rds")
if (!"flag_a13e" %in% names(d_base)) d_base$flag_a13e <- 0L
med_pre <- d_base %>%
  filter(flag_a13e == 0) %>%   # re-baselined (addendum 13E): entered rows postdate the plan baseline
  filter(status == 1 | flag_r5 == 1) %>%
  filter(!is.na(d_rat)) %>%
  mutate(dur = as.numeric(d_rat - d_adopt) / MONTH) %>%
  group_by(rat_type) %>% summarise(m = round(median(dur), 1), .groups = "drop")
gate("reproduce pre-R6 dyad medians 11.8 / 20.7 / 16.4 (repaired file)",
     all(med_pre$m == c(11.8, 20.7, 16.4)), paste(med_pre$m, collapse = "/"))
med_post <- dyads %>%
  filter(deferral_ext == 0) %>%
  filter(event == 1, accession == 0, !(joiner %in% 1)) %>%
  group_by(rat_type) %>%
  summarise(m = round(median(dur), 1), n = n(), .groups = "drop")
logit(paste("post-R6 (pivotal-set, joiners excluded per addendum 13C) medians:",
            paste(sprintf("rat_type %d: %.1f months (n=%d)",
                          med_post$rat_type, med_post$m, med_post$n),
                  collapse = "; ")))
med_model <- dyads %>%
  filter(deferral_ext == 0) %>%
  filter(event == 1, accession == 0 |
           (rat_type %in% 3:4 & accession_open %in% "open")) %>%
  group_by(rat_type) %>%
  summarise(m = round(median(dur), 1), n = n(), .groups = "drop")
logit(paste("model-set medians (R6 inversion: open-club joiners included as events):",
            paste(sprintf("rat_type %d: %.1f months (n=%d)",
                          med_model$rat_type, med_model$m, med_model$n),
                  collapse = "; ")))
delms_cov <- dyads %>% filter(!is.na(delms)) %>% nrow()
gate("delms coverage >= 340 dyads post-R3 (pre-exclusions)",
     delms_cov >= 340, sprintf("%d dyads", delms_cov))

saveRDS(panel, "data/panel_main.rds")
logit("")
logit(sprintf("Panel saved: data/panel_main.rds -- %d interval rows, %d dyads, %d instruments (estimation sample: %d rows, %d dyads, %d instruments; deferral extension, flagged: %d rows, %d dyads, %d instruments).",
              nrow(panel), nrow(obs_per_dyad), n_distinct(panel$instrument_id),
              sum(panel$deferral_ext == 0),
              nrow(distinct(panel[panel$deferral_ext == 0, ], instrument_id, member)),
              n_distinct(panel$instrument_id[panel$deferral_ext == 0]),
              sum(panel$deferral_ext == 1),
              nrow(distinct(panel[panel$deferral_ext == 1, ], instrument_id, member)),
              n_distinct(panel$instrument_id[panel$deferral_ext == 1])))

# --- 6. Multiple imputation (m = 20, covariates only) -----------------------
# White & Royston (2009): include the Nelson-Aalen cumulative-hazard estimate
# and the event indicator in the imputation model; never impute
# outcome/duration/status themselves.
# R6 inversion carve-out (addendum 13C): open-club joiner dyads stay in
# (estimation sample only: the deferral extension is never imputed)
main_rows <- panel %>%
  filter(deferral_ext == 0) %>%
  filter(accession == 0 | (rat_type %in% 3:4 & accession_open %in% "open"))
na_cumhaz <- basehaz(coxph(Surv(t_start, t_stop, event_ivl) ~ 1,
                           data = main_rows), centered = FALSE) %>%
  rename(cumhaz_na = hazard)
mi_dat <- main_rows %>%
  mutate(cumhaz_na = approx(na_cumhaz$time, na_cumhaz$cumhaz_na,
                            xout = t_stop, rule = 2)$y) %>%
  select(instrument_id, member, t_start, t_stop, event_ivl, cumhaz_na,
         rat_type_f, decade, clmv,
         zkofecgi_adopt, zkofgi_adopt, zkofecgidj_adopt, zkofecgi_tv,
         polity2, v2x_rule, ge_wgi, rq_wgi, econ_fredom, trade_open,
         e_gdppc, W4)
imp_vars <- c("zkofecgi_adopt", "zkofgi_adopt", "zkofecgidj_adopt",
              "zkofecgi_tv", "polity2", "v2x_rule", "ge_wgi", "rq_wgi",
              "econ_fredom", "trade_open", "e_gdppc", "W4")
meth <- make.method(mi_dat)
meth[setdiff(names(meth), imp_vars)] <- ""      # impute covariates only
pred <- make.predictorMatrix(mi_dat)
pred[, c("instrument_id", "member", "t_start", "t_stop")] <- 0
logit("")
logit(sprintf("Running mice: m = 20, %d rows (pivotal set), imputing %d covariates with cumhaz + event in the predictor set...",
              nrow(mi_dat), length(imp_vars)))
imp <- mice(mi_dat, m = 20, maxit = 10, method = meth,
            predictorMatrix = pred, printFlag = FALSE, seed = 20260720)
gate("MI produced 20 complete datasets with no remaining NA in imputed vars",
     imp$m == 20 &&
       all(!is.na(complete(imp, 1)[, imp_vars])))
saveRDS(imp, "data/panel_mi.rds")
logit("MI saved: data/panel_mi.rds (mids object, m = 20, maxit = 10, pmm).")

logit("")
logit("All gates green -- panel construction complete.")
writeLines(log_lines, "output/panel_log.txt")
cat("\nPanel log written to output/panel_log.txt\n")
