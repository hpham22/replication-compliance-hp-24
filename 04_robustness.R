# =============================================================================
# 04_robustness.R
# Robustness suite around Model 3 (H2 headline spec):
#   (i)    MI vs listwise (mice m = 20, Rubin-pooled)
#   (ii)   excluding flag_r1 dyads (interim censored-at-cutoff recodes)
#   (iii)  time-varying preference divergence variant
#   (iv)   discrete-time cloglog cross-check
#   (v)    legacy deadline-flag subset (interim proxy for the d_deadline
#          replication of the draft's Table 1)
#   BLOCKED until HP template returns: signature-anchored DV (d_sign),
#   true deadline subset (d_deadline), k_share continuous moderator
#   (k_required). flag_r5 rows are already excluded upstream (00b).
#   R9 addendum 16, Part G (separate table): anomaly exclusion, family-
#   clustered SEs, family random effect alongside the member frailty, one
#   dyad per deposit batch, deferral extension on, avzcomplex control.
# The estimation sample excludes the class-excluded instruments (addendum
# 16B); the deferral extension enters one robustness column only.
# Outputs: output/tables/tab_robustness.txt/.tex, tab_robustness_mi.txt,
#          output/tables/tab_robustness_a16.txt/.tex/.csv,
#          output/robustness_notes.txt
# =============================================================================

suppressMessages({
  library(dplyr)
  library(survival)
  library(mice)
})
source("_helpers.R")

notes <- character(0)
note <- function(...) {
  msg <- paste0(...)
  notes <<- c(notes, msg)
  cat(msg, "\n")
}

panel <- load_main_panel()
fS <- function(f) update(f, Surv(t_start, t_stop, event_ivl) ~ .)
f3 <- event_ivl ~ zkofecgi_adopt + rat_type_f + zkofecgi_adopt:rat_type_f

m3   <- coxph(fS(f3), data = panel, cluster = instrument_id)      # baseline

# (ii) flag_r1 exclusion: all 61 RAW-FILE flag_r1 dyads turn out to be
# accession dyads, which R6 already removes from the pivotal set -- the
# with/without comparison is a no-op there. The informative sensitivity is
# therefore the R6 boundary itself: refit on the full panel including
# accession dyads (which also brings the flag_r1 interim recodes back in).
# Re-baselined per addendum 13E: the entered Second Pilot pivotal-roster
# dyads (flag_a13e) also carry flag_r1 (deposit dates pending CIL) but are
# NOT accession dyads -- they stay in the baseline as window-closed
# censored interim, so the zero-flag_r1 identity holds only outside them.
panel_full <- load_full_panel()   # estimation sample incl. accession dyads
if (!"flag_a13e" %in% names(panel)) panel$flag_a13e <- 0L
stopifnot(sum(panel$flag_r1[panel$flag_a13e == 0]) == 0)
m_acc <- coxph(fS(f3), data = panel_full, cluster = instrument_id)
f_tv <- event_ivl ~ zkofecgi_tv + rat_type_f + zkofecgi_tv:rat_type_f
m_tv <- coxph(fS(f_tv), data = panel, cluster = instrument_id)    # (iii)

# (v) deadline subset. R9 addendum rule: once HP's deadline_type is merged
# (dl_supplied), the subset is HARD deadlines only (presumptive = costless
# deferral, not a compliance deadline, never modeled here); until then, the
# legacy no_dl flag is the interim proxy. dl_supplied is deliberately
# distinct from "any hard exists": HP may type deadlines without coding any
# as hard, in which case the column is dropped rather than silently falling
# back to the proxy (which could contain reclassified-presumptive rows).
dl_supplied <- "deadline_type" %in% names(panel) &&
  any(!is.na(panel$deadline_type))
n_hard_inst <- if (dl_supplied)
  n_distinct(panel$instrument_id[panel$deadline_type %in% "hard"]) else 0L
m_dl <- NULL
if (dl_supplied && n_hard_inst > 0) {
  dl_sub <- panel %>% filter(deadline_type == "hard")
  m_dl <- coxph(fS(f3), data = dl_sub, cluster = instrument_id)
  dl_notes <- c(
    sprintf("'deadline subset' keeps the %d instruments with deadline_type = 'hard' (R9 addendum): the stipulated date is a compliance benchmark; presumptive-deadline instruments (costless deferral) are excluded from this check.",
            n_hard_inst),
    if (n_distinct(dl_sub$rat_type) == 1)
      "All hard-deadline instruments share one activation rule, so rule terms are inestimable in that column; it reads as the divergence effect within the hard-deadline subset.")
} else if (dl_supplied) {
  dl_notes <- "deadline-subset column omitted: HP's deadline_type coding contains no 'hard' instruments, so the draft's Table 1 deadline replication has no estimable subset (and the legacy proxy is NOT used, since it may contain instruments HP reclassified as presumptive)."
} else {
  dl_sub <- panel %>% filter(legacy_no_dl == 0)
  m_dl <- coxph(fS(f3), data = dl_sub, cluster = instrument_id)
  dl_notes <- c(
    "'deadline subset' keeps dyads with legacy_no_dl = 0 -- an interim proxy for the draft's Table 1 deadline replication until HP supplies d_deadline/deadline_type (R9 addendum: the final rule filters deadline_type = 'hard' only).",
    "In the legacy-proxy variant the flag exists only for unanimous instruments, so rule terms cannot be estimated in that column (no rule variation);",
    "it reads as the divergence effect among deadline-bearing unanimous instruments.")
}

# R9 addendum footnote table: presumptive-deadline instruments inside the
# ratification sample are reported (count, policy area), never modeled
presum <- if (dl_supplied) {
  panel %>% filter(deadline_type == "presumptive") %>%
    distinct(instrument_id, polcat)
} else {
  panel[0, c("instrument_id", "polcat")]
}
writeLines(if (nrow(presum) > 0) c(
  "Footnote: presumptive-deadline instruments in the ratification sample (R9 addendum)",
  "Default-commencement clauses with costless individual deferral; not compliance",
  "deadlines; excluded from the deadline-subset robustness.",
  "",
  sprintf("N = %d instrument(s)", nrow(presum)),
  capture.output(print(presum %>% count(polcat, name = "instruments") %>%
                         as.data.frame(), row.names = FALSE))
) else c(
  "Footnote: presumptive-deadline instruments in the ratification sample (R9 addendum)",
  if (dl_supplied)
    "None coded by HP -- consistent with deferral clauses attaching to lapse-of-time EIF instruments outside this sample."
  else
    "deadline_type not yet supplied by HP (template pending); nothing to report."
), "output/tables/tab_deadline_presumptive_footnote.txt")

# Deadline-anchored outputs (makes dur_deadline live, per the addendum's
# 'dur_deadline replication' framing): descriptives + a Cox on time past the
# deadline for the risk set still unratified at the deadline. The exact DV
# spec of the draft's Table 1 is finalized against the draft when the filled
# template returns; this block activates only when hard deadlines exist.
if (!is.null(m_dl) && dl_supplied && n_hard_inst > 0) {
  # hard instruments with deadline_anchor = 'other' have no derived
  # d_deadline yet (manual review pending) -> excluded from the anchored
  # view, counted in the note
  n_pending <- n_distinct(dl_sub$instrument_id[is.na(dl_sub$dur_deadline)])
  dd <- dl_sub %>%
    filter(!is.na(dur_deadline)) %>%
    group_by(instrument_id, member) %>% slice(n()) %>% ungroup() %>%
    mutate(ratified = event, on_time = as.integer(ratified == 1 & dur_deadline <= 0))
  late <- dd %>% filter(dur_deadline > 0)
  out <- c("Deadline-anchored view of the hard-deadline subset (R9 addendum)",
           if (n_pending > 0)
             sprintf("(%d hard instrument(s) with deadline_anchor = 'other' excluded pending manual d_deadline derivation)", n_pending),
           sprintf("Dyads: %d; ratified: %d; ratified on/before deadline: %d (%.0f%% of ratified).",
                   nrow(dd), sum(dd$ratified), sum(dd$on_time),
                   100 * sum(dd$on_time) / max(1, sum(dd$ratified))),
           sprintf("Late risk set (unratified at deadline): %d dyads; median months past deadline to ratification: %s.",
                   nrow(late),
                   ifelse(any(late$ratified == 1),
                          sprintf("%.1f", median(late$dur_deadline[late$ratified == 1])), "--")))
  if (nrow(late) >= 30 && sum(late$ratified) >= 10) {
    m_late <- coxph(Surv(dur_deadline, ratified) ~ zkofecgi_adopt,
                    data = late, cluster = instrument_id)
    out <- c(out, "",
             "Cox on months past deadline (late risk set), divergence only:",
             capture.output(print(summary(m_late)$coefficients)))
  } else {
    out <- c(out, "Late risk set too small for a deadline-anchored Cox; descriptives only.")
  }
  out <- c(out, "",
           "Note: the exact DV specification of the draft's Table 1 replication is finalized against the draft once the filled template returns.")
  writeLines(out, "output/tables/tab_deadline_anchored.txt")
}

# (iv) discrete-time cross-check: cloglog hazard on yearly episodes with
# log-duration baseline; SEs clustered by instrument via sandwich-free
# approximation (coefficients reported with model SEs, flagged in notes)
m_dt <- glm(event_ivl ~ zkofecgi_adopt * rat_type_f + log(t_stop),
            family = binomial(link = "cloglog"), data = panel)

# (vi) k_share continuous moderator -- activates when HP's k_required covers
# every rat_type 2 instrument. k_share_full = 1 for unanimous (k = all
# members at adoption), k/m for subset; participating-only excluded (k
# undefined there).
k_avail <- "k_share" %in% names(panel) &&
  nrow(panel %>% filter(rat_type == 2)) > 0 &&
  all(!is.na(panel$k_share[panel$rat_type == 2]))
m_k <- NULL
if (k_avail) {
  panel_k <- panel %>%
    filter(rat_type %in% c(1, 2)) %>%
    mutate(k_share_full = if_else(rat_type == 1, 1, k_share))
  m_k <- coxph(fS(event_ivl ~ zkofecgi_adopt * k_share_full),
               data = panel_k, cluster = instrument_id)
}

# (ix) R9 addendum 7: exclude externally-pivotal instruments -- the
# mutual-pivotality environment the theory models is diluted by actors
# outside the dyad universe; H2 stability to their exclusion.
ext_avail <- "external_pivots" %in% names(panel) &&
  any(panel$external_pivots %in% 1)
m_ext <- NULL
if (ext_avail)
  m_ext <- coxph(fS(f3), data = panel %>% filter(!external_pivots %in% 1),
                 cluster = instrument_id)

# (viii) R9 addendum 5 specs -- activate once any rat_type 4 instrument is
# coded: (a) pool rat_type 3 and 4 (both non-interdependent baselines) and
# check H2 stability; (b) retain accession dyads for rat_type 4 instruments
# only (accession deposits there are behaviorally identical to ratifications
# -- nobody is pivotal).
has_rt4 <- any(panel$rat_type == 4)
m_pool <- m_acc4 <- NULL
if (has_rt4) {
  panel_pool <- panel %>%
    mutate(rat_type_f = relevel(factor(if_else(rat_type %in% c(3, 4),
                                               "non-interdependent",
                                               as.character(rat_type_f))),
                                ref = "non-interdependent"))
  m_pool <- coxph(fS(event_ivl ~ zkofecgi_adopt * rat_type_f),
                  data = panel_pool, cluster = instrument_id)
  panel_acc4 <- load_full_panel() %>%
    filter(accession == 0 | rat_type == 4)
  m_acc4 <- coxph(fS(f3), data = panel_acc4, cluster = instrument_id)
}

# (vii) signature-anchored DV -- distinct from the adoption anchor only if HP
# recorded signature-date exceptions; dyad-level Cox cross-check.
sign_avail <- all(c("flag_sign_diff", "dur_sign") %in% names(panel)) &&
  any(panel$flag_sign_diff == 1, na.rm = TRUE)
m_sign <- NULL
if (sign_avail) {
  dd_sign <- panel %>%
    group_by(instrument_id, member) %>% slice(n()) %>% ungroup()
  m_sign <- coxph(Surv(dur_sign, event_ivl) ~ zkofecgi_adopt * rat_type_f,
                  data = dd_sign, cluster = instrument_id)
}

term_labels <- c(
  zkofecgi_adopt = "KOF econ. divergence (adoption yr)",
  zkofecgi_tv = "KOF econ. divergence (lagged yr, tv)",
  "rat_type_funanimous" = "Unanimous rule",
  "rat_type_fsubset" = "Subset rule (k of n)",
  "zkofecgi_adopt:rat_type_funanimous" = "Divergence x unanimous",
  "zkofecgi_adopt:rat_type_fsubset" = "Divergence x subset",
  "zkofecgi_tv:rat_type_funanimous" = "Divergence(tv) x unanimous",
  "zkofecgi_tv:rat_type_fsubset" = "Divergence(tv) x subset",
  k_share_full = "k share (k / members at adoption)",
  "zkofecgi_adopt:k_share_full" = "Divergence x k share")

models <- list(m3, m_acc, m_tv)
labels <- c("baseline", "incl. accession", "time-varying")
if (!is.null(m_dl))   { models <- c(models, list(m_dl));   labels <- c(labels, "deadline subset") }
if (!is.null(m_k))    { models <- c(models, list(m_k));    labels <- c(labels, "k share") }
if (!is.null(m_sign)) { models <- c(models, list(m_sign)); labels <- c(labels, "sign-anchored") }
if (!is.null(m_ext))  { models <- c(models, list(m_ext));  labels <- c(labels, "excl. external") }
if (!is.null(m_pool)) { models <- c(models, list(m_pool)); labels <- c(labels, "pool rt3+4") }
if (!is.null(m_acc4)) { models <- c(models, list(m_acc4)); labels <- c(labels, "acc. kept rt4") }
write_hr_table(
  models, labels,
  "output/tables/tab_robustness",
  "Robustness of the H2 interaction (Model 3 spec)",
  notes = c(
    "flag_r1 note: all 61 raw-file interim censored-at-cutoff dyads (R1) are accession dyads, so the pivotal-set baseline already excludes them;",
    "'incl. accession' relaxes the R6 exclusion (and thereby re-admits the flag_r1 recodes) as the informative with/without comparison.",
    "addendum 13 note: the baseline now RETAINS open-club joiner dyads on rat_type 3/4 (R6 inversion) and the 3 addendum-13E pivotal-roster entries (32.2, window-closed interim until their CIL dates arrive) -- these are not accession dyads.",
    "'time-varying' replaces the fixed adoption-year divergence with the lagged-year z-score.",
    dl_notes,
    if (k_avail) "'k share' recasts the rules as a continuous activation threshold (participating-only instruments excluded; unanimity = 1).",
    if (sign_avail) "'sign-anchored' re-anchors durations at the signature date (dyad-level; differs from adoption only for HP-recorded exceptions).",
    if (ext_avail) "'excl. external' drops externally-pivotal instruments (addendum 7): the activating pool includes non-ASEAN states, diluting the mutual-pivotality environment the theory models.",
    if (has_rt4) "'pool rt3+4' pools participating-only and individual activation as one non-interdependent reference (addendum 5 H2-stability check).",
    if (has_rt4) "'acc. kept rt4' retains accession dyads for rat_type 4 instruments only (behaviorally identical to ratifications; nobody pivotal).",
    "Discrete-time cloglog cross-check reported in output/robustness_notes.txt."),
  term_labels = term_labels)

# =============================================================================
# R9 addendum 16, Part G: six additions. The headline specification (Model 3)
# is unchanged; each column below is that specification on a different sample
# or with a different error structure.
#   1. anomaly exclusion: every instrument or dyad with with_without = 1 in
#      data/anomaly_registry.csv dropped
#   2. standard errors clustered by family (parent_family) instead of instrument
#   3. a family-level random effect alongside the member frailty
#   4. batch sensitivity: one dyad per deposit_batch_id (earliest-adopted
#      instrument)
#   5. the deferral extension switched on (six auto_deferral instruments back
#      as rat_type 4 / fixed_date_individual; OFF in every headline model)
#   6. avzcomplex as a technicality control on the subsample that has it
# =============================================================================
for (cc in c("anomaly_ww", "deposit_batch_id", "parent_family"))
  if (!cc %in% names(panel)) stop(sprintf("panel lacks %s -- re-run 00c and 00b", cc))
# sample actually used by the model: rows with the adoption-year divergence
# score (KOF coverage at the adoption year decides this; listwise)
samp <- function(p) {
  p <- p %>% filter(!is.na(zkofecgi_adopt))
  c(instruments = n_distinct(p$instrument_id),
    dyads = nrow(distinct(p, instrument_id, member)),
    events = sum(p$event_ivl))
}
samp_all <- function(p) c(instruments = n_distinct(p$instrument_id),
                          dyads = nrow(distinct(p, instrument_id, member)),
                          events = sum(p$event_ivl))
# 1. anomaly exclusion
p_anom <- panel %>% filter(anomaly_ww == 0)
m_anom <- coxph(fS(f3), data = p_anom, cluster = instrument_id)
# 2. family-clustered SEs (same point estimates as the baseline)
m_fam <- coxph(fS(f3), data = panel, cluster = parent_family)
# 4. one dyad per deposit batch: among EVENT dyads that share a batch, keep
#    the earliest-adopted instrument's dyad and drop the rest of the batch
batch_keep <- panel %>%
  filter(event == 1, !is.na(deposit_batch_id)) %>%
  distinct(instrument_id, member, deposit_batch_id, d_adopt) %>%
  group_by(deposit_batch_id) %>%
  arrange(d_adopt, suppressWarnings(as.numeric(instrument_id)), .by_group = TRUE) %>%
  mutate(keep = row_number() == 1, in_panel_batch = n()) %>%
  ungroup()
batch_drop <- batch_keep %>% filter(!keep) %>%
  transmute(key = paste(instrument_id, member)) %>% pull(key)
p_batch <- panel %>% filter(!paste(instrument_id, member) %in% batch_drop)
m_batch <- coxph(fS(f3), data = p_batch, cluster = instrument_id)
# 5. deferral extension on
p_def <- load_main_panel(include_deferral_extension = TRUE)
m_def <- coxph(fS(f3), data = p_def, cluster = instrument_id)
n_def_dyads <- nrow(distinct(p_def %>% filter(deferral_ext == 1), instrument_id, member))
n_def_used <- nrow(distinct(p_def %>% filter(deferral_ext == 1, !is.na(zkofecgi_adopt)),
                            instrument_id, member))
n_def_inst_used <- n_distinct(p_def$instrument_id[p_def$deferral_ext == 1 & !is.na(p_def$zkofecgi_adopt)])
# 6. avzcomplex control
p_avz <- panel %>% filter(!is.na(avzcomplex)) %>% droplevels()
m_avz <- tryCatch(coxph(fS(update(f3, . ~ . + avzcomplex)), data = p_avz,
                        cluster = instrument_id), error = function(e) NULL)
m_avz_base <- tryCatch(coxph(fS(f3), data = p_avz, cluster = instrument_id),
                       error = function(e) NULL)
# 3. family random effect alongside the member frailty. coxph() takes one
#    frailty term only; coxme (crossed random effects in a Cox model) is the
#    natural tool and is used when installed. Otherwise the model is fitted
#    in discrete time (lme4): cloglog hazard on the same yearly episodes with
#    a log-duration baseline and crossed random intercepts for member and
#    family -- the mixed-effects counterpart of the cloglog cross-check below.
re_engine <- if (requireNamespace("coxme", quietly = TRUE)) "coxme" else
  if (requireNamespace("lme4", quietly = TRUE)) "lme4 (discrete-time cloglog)" else "none"
p_re <- panel %>% filter(!is.na(zkofecgi_adopt)) %>%
  mutate(fam = factor(parent_family), member = factor(member))
re_fit <- NULL; re_status <- "not attempted"; re_terms <- NULL; re_sd <- c(member = NA, family = NA)
if (re_engine == "coxme") {
  re_fit <- tryCatch(coxme::coxme(Surv(t_start, t_stop, event_ivl) ~ zkofecgi_adopt * rat_type_f +
                                    (1 | member) + (1 | fam), data = p_re),
                     error = function(e) e)
  if (inherits(re_fit, "error")) {
    re_status <- paste("did NOT converge:", conditionMessage(re_fit)); re_fit <- NULL
  } else {
    b <- coxme::fixef(re_fit); se <- sqrt(diag(as.matrix(vcov(re_fit))))
    re_terms <- tibble(term = names(b), hr = exp(b), se = se, p = 2 * pnorm(-abs(b / se)))
    v <- coxme::VarCorr(re_fit)
    re_sd <- c(member = sqrt(v$member[[1]]), family = sqrt(v$fam[[1]]))
    re_status <- "converged"
  }
} else if (re_engine != "none") {
  warn <- character(0)
  re_fit <- tryCatch(withCallingHandlers(
    lme4::glmer(event_ivl ~ zkofecgi_adopt * rat_type_f + log(t_stop) +
                  (1 | member) + (1 | fam),
                family = binomial(link = "cloglog"), data = p_re,
                control = lme4::glmerControl(optimizer = "bobyqa",
                                             optCtrl = list(maxfun = 2e5))),
    warning = function(w) { warn <<- c(warn, conditionMessage(w)); invokeRestart("muffleWarning") }),
    error = function(e) e)
  if (inherits(re_fit, "error")) {
    re_status <- paste("did NOT converge:", conditionMessage(re_fit)); re_fit <- NULL
  } else {
    co <- summary(re_fit)$coefficients
    re_terms <- tibble(term = rownames(co), hr = exp(co[, 1]), se = co[, 2], p = co[, 4])
    v <- as.data.frame(lme4::VarCorr(re_fit))
    re_sd <- c(member = v$sdcor[v$grp == "member"], family = v$sdcor[v$grp == "fam"])
    conv_msg <- re_fit@optinfo$conv$lme4$messages
    re_status <- if (lme4::isSingular(re_fit))
      "converged to a SINGULAR fit (a random-effect variance is estimated at zero)"
    else if (length(conv_msg) || length(warn))
      paste("fitted WITH convergence warnings:", paste(unique(c(conv_msg, warn)), collapse = " | "))
    else "converged"
  }
}

a16_models <- list(m3, m_anom, m_fam, m_batch, m_def)
a16_labels <- c("baseline", "excl. anomaly", "family-clust.", "one per batch", "deferral ext.")
a16_data <- list(panel, p_anom, panel, p_batch, p_def)
if (!is.null(m_avz)) {
  a16_models <- c(a16_models, list(m_avz)); a16_labels <- c(a16_labels, "avzcomplex")
  a16_data <- c(a16_data, list(p_avz))
}
term_labels_a16 <- c(term_labels,
                     "rat_type_findividual" = "Individual activation",
                     "zkofecgi_adopt:rat_type_findividual" = "Divergence x individual",
                     avzcomplex = "Complexity (avzcomplex)")
a16_samp <- t(sapply(a16_data, samp))
a16_notes <- c(
  "R9 addendum 16, Part G. PRELIMINARY: HP's inputs are incomplete and the analysis cutoff is unchanged.",
  sprintf("Samples used (instruments / dyads / events; rows with the adoption-year divergence score): %s.",
          paste(sprintf("%s %d / %d / %d", a16_labels, a16_samp[, "instruments"],
                        a16_samp[, "dyads"], a16_samp[, "events"]), collapse = "; ")),
  sprintf("Before listwise deletion the estimation sample is %d instruments / %d dyads / %d events; the divergence score is missing where the harvested KOF series does not cover the adoption year (pre-1995 and 2018 onward, mostly).",
          samp_all(panel)[["instruments"]], samp_all(panel)[["dyads"]], samp_all(panel)[["events"]]),
  sprintf("'excl. anomaly' drops every instrument or dyad with with_without = 1 in data/anomaly_registry.csv (%d dyad(s) in the estimation sample, %d of them in the rows used).",
          nrow(distinct(panel %>% filter(anomaly_ww == 1), instrument_id, member)),
          nrow(distinct(panel %>% filter(anomaly_ww == 1, !is.na(zkofecgi_adopt)), instrument_id, member))),
  sprintf("'family-clust.' is the baseline with standard errors clustered by parent_family (%d clusters) instead of instrument (%d).",
          n_distinct(panel$parent_family), n_distinct(panel$instrument_id)),
  sprintf("'one per batch' keeps one dyad per deposit_batch_id, the earliest-adopted instrument's (%d event dyad(s) in %d batch(es) dropped).",
          length(batch_drop), n_distinct(batch_keep$deposit_batch_id[batch_keep$in_panel_batch > 1])),
  sprintf("'deferral ext.' switches the deferral extension ON: the six auto_deferral instruments return as rat_type 4 / fixed_date_individual (%d dyad(s); %d on %d instrument(s) carry the divergence score and enter the fit -- the 2018-2020 instruments have no score). It is OFF in every headline model.",
          n_def_dyads, n_def_used, n_def_inst_used),
  if (!is.null(m_avz))
    sprintf("'avzcomplex' adds the complexity score as a technicality control on the subsample that has it: %d instruments, %d dyads, %d events (rules present: %s). The same subsample WITHOUT the control gives divergence x unanimous HR %s -- the shift against the baseline column comes from the subsample, not from the control.",
            samp(p_avz)[["instruments"]], samp(p_avz)[["dyads"]], samp(p_avz)[["events"]],
            paste(levels(p_avz$rat_type_f), collapse = ", "),
            if (is.null(m_avz_base)) "(not estimable)" else {
              bb <- cox_block(m_avz_base); r <- bb[bb$term == "zkofecgi_adopt:rat_type_funanimous", ]
              if (nrow(r)) sprintf("%.3f (p %.3f)", r$hr, r$p) else "(term not estimable)" })
  else "'avzcomplex' column omitted: the model could not be estimated on the avzcomplex subsample.",
  if (!is.null(m_avz)) {
    rf <- p_avz %>% filter(!is.na(zkofecgi_adopt), rat_type_f == levels(p_avz$rat_type_f)[1])
    sprintf("  CAUTION: in the avzcomplex subsample the reference rule (%s) rests on %d instrument(s) and %d event(s); the rule terms and their standard errors there are not reliable. Read that column for the avzcomplex coefficient only.",
            levels(p_avz$rat_type_f)[1], n_distinct(rf$instrument_id), sum(rf$event_ivl))
  },
  {
    rf <- panel %>% filter(!is.na(zkofecgi_adopt), rat_type_f == levels(panel$rat_type_f)[1])
    sprintf("Reference rule in every column: %s -- %d instrument(s), %d event(s) in the rows used. It is thin; the pooled participating + individual reference ('pool rt3+4' in tab_robustness) is the steadier read.",
            levels(panel$rat_type_f)[1], n_distinct(rf$instrument_id), sum(rf$event_ivl))
  },
  sprintf("Family random effect alongside the member frailty (engine: %s): %s.", re_engine, re_status),
  if (!is.null(re_terms)) {
    it <- re_terms[grepl("^zkofecgi_adopt:rat_type_f", re_terms$term), ]
    c(sprintf("  random-effect SDs: member %.3f, family %.3f; %d rows, %d events, %d members, %d families.",
              re_sd[["member"]], re_sd[["family"]], nrow(p_re), sum(p_re$event_ivl),
              nlevels(droplevels(p_re$member)), nlevels(droplevels(p_re$fam))),
      sprintf("  %-38s exp(b) = %.3f (SE %.3f), p = %.3f", it$term, it$hr, it$se, it$p))
  },
  if (re_engine != "coxme")
    "  (coxme is not installed in this environment and CRAN is unreachable; coxph() accepts a single frailty term, so the two random effects are fitted in discrete time. Re-run with coxme installed for the Cox version.)")
write_hr_table(a16_models, a16_labels, "output/tables/tab_robustness_a16",
               "Addendum 16 robustness of the H2 interaction (Model 3 spec)",
               notes = a16_notes, term_labels = term_labels_a16)
# machine-readable summary for the instalment report
a16_row <- function(m, lab, p) {
  b <- cox_block(m); g <- function(tm, col) { r <- b[b$term == tm, ]; if (nrow(r)) r[[col]] else NA_real_ }
  s <- samp(p)
  tibble(spec = lab, instruments = s[["instruments"]], dyads = s[["dyads"]], events = s[["events"]],
         hr_div_x_unanimous = g("zkofecgi_adopt:rat_type_funanimous", "hr"),
         se_div_x_unanimous = g("zkofecgi_adopt:rat_type_funanimous", "se"),
         p_div_x_unanimous = g("zkofecgi_adopt:rat_type_funanimous", "p"),
         hr_div_x_subset = g("zkofecgi_adopt:rat_type_fsubset", "hr"),
         se_div_x_subset = g("zkofecgi_adopt:rat_type_fsubset", "se"),
         p_div_x_subset = g("zkofecgi_adopt:rat_type_fsubset", "p"),
         hr_divergence = g("zkofecgi_adopt", "hr"), p_divergence = g("zkofecgi_adopt", "p"),
         reference_rule = levels(p$rat_type_f)[1])
}
a16_tab <- bind_rows(Map(a16_row, a16_models, a16_labels, a16_data))
if (!is.null(re_terms)) {
  g <- function(tm, col) { r <- re_terms[re_terms$term == tm, ]; if (nrow(r)) r[[col]] else NA_real_ }
  s <- samp(p_re)
  a16_tab <- bind_rows(a16_tab, tibble(
    spec = sprintf("member + family RE [%s; %s]", re_engine, re_status),
    instruments = s[["instruments"]], dyads = s[["dyads"]], events = s[["events"]],
    hr_div_x_unanimous = g("zkofecgi_adopt:rat_type_funanimous", "hr"),
    se_div_x_unanimous = g("zkofecgi_adopt:rat_type_funanimous", "se"),
    p_div_x_unanimous = g("zkofecgi_adopt:rat_type_funanimous", "p"),
    hr_div_x_subset = g("zkofecgi_adopt:rat_type_fsubset", "hr"),
    se_div_x_subset = g("zkofecgi_adopt:rat_type_fsubset", "se"),
    p_div_x_subset = g("zkofecgi_adopt:rat_type_fsubset", "p"),
    hr_divergence = g("zkofecgi_adopt", "hr"), p_divergence = g("zkofecgi_adopt", "p"),
    reference_rule = levels(p_re$rat_type_f)[1]))
} else {
  a16_tab <- bind_rows(a16_tab, tibble(spec = sprintf("member + family RE [%s; %s]", re_engine, re_status)))
}
write.csv(a16_tab, "output/tables/tab_robustness_a16.csv", row.names = FALSE, na = "")
note("")
note("R9 addendum 16, Part G (output/tables/tab_robustness_a16.txt/.tex/.csv):")
for (i in seq_len(nrow(a16_tab)))
  note(sprintf("  %-34s divergence x unanimous HR %s (p %s); %s instruments, %s dyads, %s events",
               substr(a16_tab$spec[i], 1, 34),
               ifelse(is.na(a16_tab$hr_div_x_unanimous[i]), "--", sprintf("%.3f", a16_tab$hr_div_x_unanimous[i])),
               ifelse(is.na(a16_tab$p_div_x_unanimous[i]), "--", sprintf("%.3f", a16_tab$p_div_x_unanimous[i])),
               a16_tab$instruments[i], a16_tab$dyads[i], a16_tab$events[i]))
note(sprintf("  family random effect alongside the member frailty: %s (engine: %s).", re_status, re_engine))

# --- (i) MI vs listwise on the full-controls spec ---------------------------
imp <- readRDS("data/panel_mi.rds")
fit_mi <- with(imp, coxph(Surv(t_start, t_stop, event_ivl) ~
                            zkofecgi_adopt * rat_type_f + ge_wgi + polity2 +
                            W4 + log(e_gdppc) + trade_open))
pooled <- summary(pool(fit_mi), conf.int = TRUE)
listwise <- coxph(fS(event_ivl ~ zkofecgi_adopt * rat_type_f + ge_wgi +
                       polity2 + W4 + ln_gdppc + trade_open),
                  data = panel %>% mutate(ln_gdppc = log(e_gdppc)),
                  cluster = instrument_id)
lw <- cox_block(listwise) %>%
  mutate(term = sub("ln_gdppc", "log(e_gdppc)", term))
cmp <- pooled %>%
  transmute(term = as.character(term), hr_mi = exp(estimate),
            se_mi = std.error, p_mi = p.value) %>%
  left_join(lw %>% rename(hr_lw = hr, se_lw = se, p_lw = p), by = "term")
writeLines(c(
  "MI (m = 20, Rubin-pooled) vs listwise -- full-controls H2 spec",
  "(polcat/decade FE omitted here: MI predictor space; listwise column cluster-robust)",
  "",
  sprintf("%-38s %10s %10s %12s %10s", "term", "HR (MI)", "p (MI)", "HR (listw)", "p (listw)"),
  sprintf("%-38s %10.3f %10.3f %12.3f %10.3f", cmp$term, cmp$hr_mi, cmp$p_mi,
          cmp$hr_lw, cmp$p_lw)),
  "output/tables/tab_robustness_mi.txt")
note(sprintf("MI vs listwise: divergence x unanimous HR %.3f (MI) vs %.3f (listwise).",
             exp(pooled$estimate[pooled$term == "zkofecgi_adopt:rat_type_funanimous"]),
             lw$hr[lw$term == "zkofecgi_adopt:rat_type_funanimous"]))

# --- notes file -------------------------------------------------------------
sdt <- summary(m_dt)$coefficients
ix <- grep(":", rownames(sdt))
note("")
note("Discrete-time cloglog cross-check (yearly episodes, log-duration baseline; model-based SEs):")
for (i in ix)
  note(sprintf("  %-40s exp(b) = %.3f, p = %.3f",
               rownames(sdt)[i], exp(sdt[i, 1]), sdt[i, 4]))
note("")
note("HP-input status (data/hp_time_inputs_template.xlsx):")
note(if (sign_avail)
  "  - signature-anchored DV: estimated ('sign-anchored' column) -- HP recorded signature-date exceptions."
else
  "  - signature-anchored DV (dur_sign): d_sign is presumed = d_adopt (ASEAN testimonium practice); the robustness check only becomes distinct if HP records signature-date exceptions.")
note(if (dl_supplied && n_hard_inst > 0)
  sprintf("  - deadline-subset replication runs on deadline_type = 'hard' (R9 addendum; %d instruments); deadline-anchored view in tab_deadline_anchored.txt.", n_hard_inst)
else if (dl_supplied)
  "  - deadline-subset replication: HP typed deadlines but coded none as 'hard'; column omitted (see table notes)."
else
  "  - true deadline-subset replication: d_deadline/deadline_type not yet collected (legacy_no_dl proxy used above; final rule = hard deadlines only per R9 addendum).")
note(if (k_avail)
  "  - k_share continuous moderator: estimated ('k share' column) from HP's k_required."
else
  "  - k_share continuous moderator: k_required not yet collected (R7).")
note("  - flag_r5 dyads (53.4/VNM, 68/IDN): with signature = adoption, the signature-anchoring explanation is off the table; resolution requires Secretariat-record verification (likely entry errors).")
writeLines(notes, "output/robustness_notes.txt")
cat("\nRobustness tables and notes saved.\n")
