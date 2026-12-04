# =============================================================================
# 01_descriptives.R
# Outputs:
#   output/figures/fig_km_rat_type.pdf        KM survival by activation rule
#   output/tables/tab_duration_rule_polcat.*  duration table, rule x policy area
#   output/tables/tab_rat_type_selection.*    rat_type selection model
#   output/tables/tab_accession_footnote.txt  descriptive footnote on accessions
#   R9 addendum 16, Part F (family tables ordered by d_adopt, never by ID):
#   output/tables/family_rule_sequences.csv   rule sequence + transition labels
#   output/tables/nyif_anatomy.csv            never-in-force instruments
#   output/tables/deadline_outcomes.csv       deadline vs EIF, overshoot
#   output/tables/closers.csv (+ _summary)    last / activating / post-activation depositors
#   output/tables/deposit_batches.csv         same member, same day, 2+ instruments
#   output/tables/dormant_accessions.csv      accessions to instruments not in force
#   output/tables/duration_by_rat_type.csv    medians by activation rule
# Sample: pivotal set (accession == 0), flag_r5 excluded upstream; ESTIMATION
# sample only (class-excluded instruments enter the family tables alone).
# Cutoff masking (addendum 16J): a deposit after the cutoff is a censored
# dyad and an EIF after it counts as not yet in force (d_eif_window).
# =============================================================================

suppressMessages({
  library(dplyr)
  library(tidyr)
  library(ggplot2)
  library(survival)
  library(broom)
  library(nnet)
})
source("_helpers.R")

dyads <- readRDS("data/dyads.rds")
for (cc in c("accession_open", "joiner", "act_type"))
  if (!cc %in% names(dyads)) dyads[[cc]] <- if (cc == "joiner") 0L else NA_character_
# addendum 16J: the analysis window sees an EIF only if it falls at or before
# the cutoff
if (!"d_eif_window" %in% names(dyads))
  dyads$d_eif_window <- if_else(!is.na(dyads$d_eif) & dyads$d_eif <= dyads$d_cutoff,
                                dyads$d_eif, as.Date(NA))
RULE_LAB <- c("Unanimous", "Subset (k of n)", "Participating only", "Individual")
# R6 inversion (addendum 13C): open-club joiner dyads stay in the sample
main  <- dyads %>% filter(accession == 0 |
                            (rat_type %in% 3:4 & accession_open %in% "open"))

# --- KM survival curves by rat_type (grayscale, linetype-differentiated) ----
fit <- survfit(Surv(dur, event) ~ rat_type, data = main)
km <- tidy(fit) %>%
  mutate(rule = factor(sub("rat_type=", "", strata), levels = c("1", "2", "3", "4"),
                       labels = RULE_LAB))
p <- ggplot(km, aes(time, estimate, linetype = rule)) +
  geom_step(colour = "black", linewidth = 0.6) +
  scale_linetype_manual(values = c("solid", "longdash", "dotted", "dotdash"),
                        drop = TRUE) +
  coord_cartesian(xlim = c(0, 240)) +
  labs(x = "Months since adoption", y = "Share not yet ratified",
       linetype = "Activation rule") +
  theme_paper()
ggsave("output/figures/fig_km_rat_type.pdf", p, width = 6.5, height = 4.5,
       device = pdf)
lr <- survdiff(Surv(dur, event) ~ rat_type, data = main)
cat(sprintf("KM figure saved. Log-rank chi2 = %.1f (df = %d), p = %.4g\n",
            lr$chisq, length(lr$n) - 1, pchisq(lr$chisq, length(lr$n) - 1,
                                               lower.tail = FALSE)))

# --- Duration table: rule x policy area ------------------------------------
polcat_lab <- function(x) ifelse(is.na(x), "Missing (R4)", as.character(x))
tab <- main %>%
  mutate(polcat = polcat_lab(polcat),
         rule = factor(rat_type, 1:4, c("Unanimous", "Subset", "Participating", "Individual"))) %>%
  group_by(polcat, rule) %>%
  summarise(n = n(), events = sum(event),
            med = round(median(dur[event == 1]), 1), .groups = "drop") %>%
  mutate(cell = sprintf("%s (n=%d, ev=%d)", ifelse(is.na(med), "--", med), n, events)) %>%
  select(polcat, rule, cell) %>%
  pivot_wider(names_from = rule, values_from = cell, values_fill = "--") %>%
  arrange(suppressWarnings(as.numeric(polcat)))
writeLines(c("Median months to ratification (ratified dyads) by CAP policy area x activation rule",
             "Pivotal set (accession excluded); cells: median (n dyads, events).",
             "", capture.output(print(as.data.frame(tab), row.names = FALSE))),
           "output/tables/tab_duration_rule_polcat.txt")
cat("Duration table saved.\n")

# --- rat_type selection model (transparency exhibit) ------------------------
# Instrument-level multinomial logit of activation rule on policy area,
# decade, and document type; avzcomplex spec on the 35-instrument subsample.
inst <- dyads %>%
  group_by(instrument_id) %>%
  slice(1) %>%
  ungroup() %>%
  mutate(rule = relevel(factor(rat_type, 1:3,
                               c("unanimous", "subset", "participating")),
                        ref = "participating"),
         decade = factor(paste0(10 * (adopt_year %/% 10), "s")),
         doc_type = factor(type),
         polcat_grp = factor(case_when(          # coarse CAP groups to keep
           polcat == 15 ~ "commerce_finance",    # cells populated at n=120
           polcat == 10 ~ "transport",
           polcat == 20 ~ "gov_ops",
           is.na(polcat) ~ "missing",
           TRUE ~ "other")))
m_sel  <- multinom(rule ~ polcat_grp + decade + doc_type, data = inst,
                   trace = FALSE)
m_selc <- multinom(rule ~ polcat_grp + decade + doc_type + avzcomplex,
                   data = inst %>% filter(!is.na(avzcomplex)), trace = FALSE)
sel_fmt <- function(m, label) {
  co <- summary(m)$coefficients; se <- summary(m)$standard.errors
  z <- co / se; p <- 2 * pnorm(-abs(z))
  out <- c(sprintf("-- %s (N = %d instruments; ref. outcome: participating) --",
                   label, nrow(m$fitted.values)))
  for (r in rownames(co))
    out <- c(out, sprintf("  outcome %s:", r),
             sprintf("    %-28s RRR %8.3f%-3s (SE log-RRR %.3f)",
                     colnames(co), exp(co[r, ]), stars_for(p[r, ]), se[r, ]))
  c(out, sprintf("  AIC %.1f", AIC(m)), "")
}
writeLines(c("rat_type selection model -- multinomial logit, instrument level",
             "Transparency exhibit for the identification section: activation rules",
             "are not randomly assigned; this shows what predicts them.",
             "CAP groups: commerce_finance={15}; transport={10}; gov_ops={20}; else other.",
             "",
             sel_fmt(m_sel, "All instruments"),
             sel_fmt(m_selc, "avzcomplex subsample (delegation-coded)"),
             "* p<0.10, ** p<0.05, *** p<0.01 on RRRs."),
           "output/tables/tab_rat_type_selection.txt")
cat("Selection model table saved.\n")

# --- Free-riding exhibit (R9 addendum 3) ------------------------------------
# Post-activation ratifiers: pivotal-set members depositing after collective
# EIF. Structural zero under rat_type 1 (unanimity: EIF requires everyone);
# the observed rat_type 1 violations are the R6 suspected miscodings and are
# excluded here pending review.
# (addendum 16J: within the analysis window -- instruments whose EIF postdates
# the cutoff are not yet in force there and carry no post-activation share;
# deposits after the cutoff are censored, not post-activation events)
fr <- main %>%
  filter(rat_type %in% c(2, 3), !is.na(d_eif_window), !(joiner %in% 1)) %>%
  group_by(instrument_id, rat_type) %>%
  summarise(n_pivotal = n(),
            n_post = sum(event == 1 & d_rat > d_eif_window),
            share_post = n_post / n_pivotal, .groups = "drop") %>%
  mutate(rule = factor(rat_type, 2:3, c("Subset (k of n)", "Participating only")))
fr_plot <- fr %>%
  arrange(share_post) %>%
  mutate(ord = row_number())
p_fr <- ggplot(fr_plot, aes(x = share_post, y = ord, shape = rule)) +
  geom_point(colour = "black", size = 1.8) +
  scale_shape_manual(values = c(16, 1)) +
  scale_x_continuous(labels = function(x) sprintf("%.0f%%", 100 * x)) +
  labs(x = "Share of pivotal-set members ratifying after collective EIF",
       y = "Instrument (ordered by share)", shape = "Activation rule",
       caption = "Unanimous instruments are structurally at zero (EIF requires all deposits) and omitted.") +
  theme_paper() +
  theme(axis.text.y = element_blank(), axis.ticks.y = element_blank())
ggsave("output/figures/fig_freeride_dotplot.pdf", p_fr,
       width = 6.5, height = 4.5, device = pdf)

post_gap <- main %>%
  filter(rat_type %in% c(2, 3), !is.na(d_eif_window), event == 1,
         d_rat > d_eif_window, !(joiner %in% 1)) %>%
  mutate(gap_m = as.numeric(d_rat - d_eif_window) / 30.44) %>%
  group_by(rule = factor(rat_type, 2:3, c("Subset (k of n)", "Participating only"))) %>%
  summarise(n_deposits = n(), mean_months = round(mean(gap_m), 1),
            median_months = round(median(gap_m), 1), .groups = "drop")
fr_by_rule <- fr %>%
  group_by(rule) %>%
  summarise(instruments = n(),
            mean_share = round(mean(share_post), 3),
            median_share = round(median(share_post), 3), .groups = "drop")
headline <- fr %>% summarise(s = mean(share_post)) %>% pull(s)
writeLines(c(
  "Free-riding exhibit (R9 addendum 3): post-activation ratification",
  "Pivotal-set members with d_rat > collective d_eif, per instrument.",
  "",
  "By rule (rat_type 1 = structural zero by construction; rat_type 4 = share undefined, every deposit self-activating; both shown for contrast):",
  capture.output(print(as.data.frame(bind_rows(
    tibble(rule = "Unanimous", instruments = n_distinct(main$instrument_id[main$rat_type == 1]),
           mean_share = 0, median_share = 0), fr_by_rule,
    tibble(rule = "Individual (rat_type 4)",
           instruments = n_distinct(main$instrument_id[main$rat_type == 4]),
           mean_share = NA_real_, median_share = NA_real_))), row.names = FALSE)),
  if (any(main$rat_type == 4))
    "rat_type 4: post-collective-EIF share undefined (no collective trigger); per-state immediacy -- each deposit activates the instrument for that state on the deposit date."
  else
    "rat_type 4 (individual activation): none coded yet; row shown for the taxonomy (share undefined; deposits self-activating).",
  "",
  "Months between collective EIF and post-EIF deposits:",
  capture.output(print(as.data.frame(post_gap), row.names = FALSE)),
  if ("eif_state_basis" %in% names(main)) {
    bs <- main %>%
      filter(rat_type %in% c(2, 3), !is.na(d_eif_window), event == 1,
             d_rat > d_eif_window) %>%
      count(eif_state_basis)
    sprintf("Basis of post-EIF member EIF dates (addendum 10A): %s. Deposit-date gaps above are unaffected; member-EIF-date (d_eif_state) statistics inherit the basis.",
            paste(sprintf("%s = %d", bs$eif_state_basis, bs$n), collapse = ", "))
  },
  "",
  sprintf("HEADLINE (theory section): across rat_type 2/3 instruments, on average %.0f%% of pivotal-set members ratify only after the instrument is already in force.",
          100 * headline),
  "Note: R6-flagged unanimous instruments with post-EIF deposits (suspected miscoding) are under review and excluded here.",
  sprintf("Open-club joiner deposits (addendum 13C) are excluded from these pivotal-set shares -- club growth, not free-riding (%d joiner deposit(s) on %d open rat_type 3/4 instrument(s); events in the risk set).",
          sum(main$joiner %in% 1),
          dplyr::n_distinct(main$instrument_id[main$joiner %in% 1])),
  if ("inst_status" %in% names(main) &&
        any(main$inst_status %in% "terminated" & main$rat_type %in% c(2, 3))) {
    term_ids <- unique(main$instrument_id[main$inst_status %in% "terminated" &
                                            main$rat_type %in% c(2, 3)])
    sprintf("Terminated instruments (addendum 12): %s -- post-EIF shares are FINAL (ratification window closed), not still accumulating; all other shares accumulate until the cutoff.",
            paste(term_ids, collapse = ", "))
  } else
    "Terminated instruments (addendum 12): none coded among rat_type 2/3 -- all post-EIF shares still accumulate until the cutoff.",
  "Dot plot: output/figures/fig_freeride_dotplot.pdf"),
  "output/descriptives_summary.txt")
cat(sprintf("Free-riding exhibit saved (headline share %.0f%%).\n", 100 * headline))

# --- Scope table (R9 addendum 3B) -------------------------------------------
# eif_class over the full master corpus: HP-confirmed classification from 00c
# when available, else the provisional in-sample prefill from the template.
ec_rds <- "data/eif_class_master.rds"
tpl <- "data/hp_time_inputs_template.xlsx"
scope_src <- if (file.exists(ec_rds)) "HP-confirmed (00c merge)" else
  "provisional (in-sample rat_type prefill; out-of-sample awaiting HP)"
ec <- readxl::read_excel(tpl, sheet = "eif_class_master") %>%
  mutate(instrument_id = as.character(instrument_id))
if (file.exists(ec_rds))
  ec <- ec %>%
    select(-eif_class, -eif_note) %>%
    left_join(readRDS(ec_rds), by = "instrument_id")
ec <- ec %>%
  mutate(eif_class = ifelse(is.na(eif_class) | trimws(eif_class) == "",
                            "not_yet_classified", tolower(trimws(eif_class))))
scope <- ec %>%
  count(eif_class, name = "instruments") %>%
  mutate(share = sprintf("%.1f%%", 100 * instruments / sum(instruments))) %>%
  arrange(desc(instruments))
by_cap <- ec %>%
  count(eif_class, main_policy_area) %>%
  tidyr::pivot_wider(names_from = main_policy_area, values_from = n,
                     values_fill = 0, names_sort = TRUE)
# addendum 7: external_pivots count line from the instruments sheet
ti_ext <- readxl::read_excel(tpl, sheet = "instruments")
ext_line <- sprintf(
  "External pivots (addendum 7, in-sample): %d externally-pivotal / %d internal / %d not yet coded.",
  sum(ti_ext$external_pivots %in% 1), sum(ti_ext$external_pivots %in% 0),
  sum(is.na(ti_ext$external_pivots)))
# addendum 12: inst_status count line (working value = verified override
# over base, per the pair discipline; base is the portal-scrape channel)
status_line <- if ("inst_status" %in% names(ti_ext)) {
  st <- tolower(trimws(dplyr::coalesce(
    as.character(ti_ext$inst_status_verified),
    as.character(ti_ext$inst_status))))
  st[is.na(st) | st == ""] <- "not_yet_coded"
  sprintf("Instrument status (addendum 12, in-sample): %d in_force / %d terminated / %d not_yet_in_force / %d not yet coded (wholesale harvest = R10 portal scrape).",
          sum(st == "in_force"), sum(st == "terminated"),
          sum(st == "not_yet_in_force"), sum(st == "not_yet_coded"))
} else
  "Instrument status (addendum 12): template predates the inst_status column -- re-run 00a."
writeLines(c(
  sprintf("Scope table (R9 addendum 3B) -- %d master instruments by eif_class", nrow(ec)),
  ext_line,
  status_line,
  sprintf("Classification source: %s.", scope_src),
  "Deposit_* classes are the ratification-mandating instruments (the estimation sample);",
  "the remaining classes are the scope-statement exclusions for the manuscript footnote.",
  "",
  capture.output(print(as.data.frame(scope), row.names = FALSE)),
  "",
  "eif_class x CAP major topic (instrument-typology discussion):",
  capture.output(print(as.data.frame(by_cap), row.names = FALSE))),
  "output/scope_table.txt")
cat(sprintf("Scope table saved (%s).\n", scope_src))

# --- consent_act x rat_type x decade cross-tab (R9 addendum 9A) -------------
# Clustering check: if notification-type consent concentrates in particular
# rules or eras, it is a live H2 confound and the Model-4 control matters.
if ("consent_act" %in% names(dyads) && any(!is.na(dyads$consent_act))) {
  ct <- dyads %>%
    distinct(instrument_id, .keep_all = TRUE) %>%
    filter(!is.na(consent_act)) %>%
    mutate(decade = paste0(10 * (adopt_year %/% 10), "s")) %>%
    count(consent_act, rat_type, decade)
  writeLines(c(
    "consent_act x rat_type x decade (R9 addendum 9A clustering check)",
    "If notification-type consent clusters by rule or era, it is an H2 confound;",
    "Model 4 controls for it.", "",
    capture.output(print(tidyr::pivot_wider(ct, names_from = decade,
                                            values_from = n, values_fill = 0) %>%
                           arrange(consent_act, rat_type) %>% as.data.frame(),
                         row.names = FALSE))),
    "output/tables/tab_consent_act_crosstab.txt")
  cat("consent_act cross-tab saved.\n")
} else {
  writeLines(c("consent_act x rat_type x decade (R9 addendum 9A)",
               "consent_act not yet coded by HP (template pending)."),
             "output/tables/tab_consent_act_crosstab.txt")
}

# --- act_type x member x decade cross-tab (R9 addendum 13D) ------------------
# Procedure ACTUALLY USED per deposit record (vs the clause-permitted
# consent_act): standing executive-vs-legislative procedure patterns by
# state are themselves reportable. Coverage arrives with the R10
# portal/CIL harvest; the pilots' dyads are staged from addendum 13 Part E.
if ("act_type" %in% names(dyads) && any(!is.na(dyads$act_type))) {
  at <- dyads %>%
    filter(!is.na(act_type)) %>%
    mutate(decade = paste0(10 * (adopt_year %/% 10), "s")) %>%
    count(member, act_type, decade)
  writeLines(c(
    "act_type x member x decade (R9 addendum 13D)",
    sprintf("Coverage: %d dyad(s) with a deposit-record act label (full harvest = R10 portal/CIL; current codings staged from addendum 13 Part E on the two pilots).",
            sum(!is.na(dyads$act_type))),
    "Instrument-level consent_act (clause-permitted) is unchanged; this records the procedure actually used.",
    "",
    capture.output(print(tidyr::pivot_wider(at, names_from = act_type,
                                            values_from = n, values_fill = 0) %>%
                           arrange(member) %>% as.data.frame(),
                         row.names = FALSE))),
    "output/tables/tab_act_type_crosstab.txt")
  cat("act_type cross-tab saved.\n")
} else {
  writeLines(c("act_type x member x decade (R9 addendum 13D)",
               "act_type not yet harvested (R10 portal/CIL)."),
             "output/tables/tab_act_type_crosstab.txt")
}

# --- fixed-date launch cohorts (R9 addendum 9B) -----------------------------
# Coordination-focal-point check: deposits should cluster just before the
# clause-fixed commencement floor among willing states. Feeds
# docs/case_illustrations.md if the clustering materializes.
fdi <- if ("eif_trigger" %in% names(dyads)) {
  dyads %>% filter(eif_trigger %in% "fixed_date_individual", !is.na(d_eif))
} else dyads[0, ]
if (nrow(fdi) > 0) {
  lc <- fdi %>%
    group_by(instrument_id) %>%
    summarise(floor_date = first(d_eif),
              launch_cohort = sum(!is.na(d_rat) & d_rat <= first(d_eif)),
              later = sum(!is.na(d_rat) & d_rat > first(d_eif)), .groups = "drop")
  hist_d <- fdi %>%
    filter(!is.na(d_rat)) %>%
    mutate(months_from_floor = as.numeric(d_rat - d_eif) / 30.44)
  p_fd <- ggplot(hist_d, aes(months_from_floor)) +
    geom_histogram(binwidth = 3, fill = "grey40", colour = "black") +
    geom_vline(xintercept = 0, linetype = "dashed") +
    facet_wrap(~ instrument_id, scales = "free_y") +
    labs(x = "Deposit timing, months from clause-fixed floor (0 = floor date)",
         y = "Deposits",
         caption = "Fixed-date individual-activation instruments (addendum 9B); negative = launch cohort.") +
    theme_paper()
  ggsave("output/figures/fig_fixed_date_launch.pdf", p_fd,
         width = 6.5, height = 4.5, device = pdf)
  writeLines(c(
    "Fixed-date individual activation: launch cohorts (R9 addendum 9B)",
    capture.output(print(as.data.frame(lc), row.names = FALSE)),
    "Histogram: output/figures/fig_fixed_date_launch.pdf",
    "Pre-date clustering among willing states = coordination-focal-point pattern; add to docs/case_illustrations.md if it materializes."),
    "output/tables/tab_fixed_date_launch.txt")
  cat("Fixed-date launch-cohort exhibit saved.\n")
}

# --- Part D (R9 addendum 14): family-tagged deadline-patch comparison --------
# Capped 180d boilerplate family (hard 180d codings + 32.4, whose cap the
# addendum tags hortatory) vs the uncapped mixed-consent block (33.5-33.8,
# 32.3). Gaps reported family-matched, never pooled. Feeds
# docs/case_illustrations.md entry 12.
inst_d <- dyads %>%
  group_by(instrument_id) %>%
  slice(1) %>%
  ungroup()
for (cc in c("deadline_modality", "parent_club_auth", "sunset_years",
             "inst_status", "d_deadline"))
  if (!cc %in% names(inst_d)) inst_d[[cc]] <- NA
fam_a <- inst_d %>%
  filter((deadline_type %in% "hard" & deadline_days %in% 180) |
           instrument_id == "32.4") %>%
  mutate(family = if_else(instrument_id == "32.4",
                          "capped-180 (hortatory per addendum 14D)",
                          "capped-180 boilerplate (hard)"))
fam_b <- inst_d %>%
  filter(instrument_id %in% c("33.5", "33.6", "33.7", "33.8", "32.3")) %>%
  mutate(family = "uncapped mixed-consent block")
fam <- bind_rows(fam_a, fam_b) %>%
  mutate(
    gap_eif_deadline_d = as.numeric(d_eif - d_deadline),
    months_adopt_eif = round(as.numeric(d_eif - d_adopt) / 30.44, 1)) %>%
  select(family, instrument_id, d_adopt, deadline_type, deadline_days,
         deadline_modality, d_deadline, d_eif, gap_eif_deadline_d,
         months_adopt_eif) %>%
  arrange(family, d_adopt)   # addendum 16F: adoption order, never ID order
fam_sum <- fam %>%
  group_by(family) %>%
  summarise(n = n(),
            med_gap_d = median(gap_eif_deadline_d, na.rm = TRUE),
            med_adopt_eif_m = median(months_adopt_eif, na.rm = TRUE),
            .groups = "drop")
writeLines(c(
  "Family-tagged deadline-patch comparison (R9 addendum 14D; feeds case-illustrations entry 12)",
  "Gaps are FAMILY-MATCHED, never pooled: capped instruments report EIF-minus-deadline",
  "(positive = cap blown); the uncapped block reports adoption-to-EIF pace as its own benchmark.",
  "deadline_modality ({shall, should}) shown where HP has recorded it (addendum 14D tagging).",
  "Note: 32.4 carries HP's hard-180 coding but the addendum tags its cap hortatory",
  "(clause-cap-recorded-as-EIF anatomy; review item stands).",
  "",
  capture.output(print(as.data.frame(fam), row.names = FALSE)),
  "",
  "Family summaries (medians):",
  capture.output(print(as.data.frame(fam_sum), row.names = FALSE))),
  "output/tables/tab_deadline_families.txt")
cat("Deadline-family comparison saved.\n")

# --- Part D (R9 addendum 14): ASEAN-minus-X authorization line ---------------
# parent_club_auth is OPTIONAL-fill: blank = the parent's article was not
# examined, NOT unauthorized -- the line conditions on known linkages only.
club_ln <- {
  kk <- inst_d %>% filter(!is.na(k_share))
  if (nrow(kk) >= 3) {
    ter <- quantile(kk$k_share, 1/3, na.rm = TRUE)
    lowk <- kk %>% filter(k_share <= ter)
    auth_map <- inst_d %>%
      filter(parent_club_auth %in% c(0, 1)) %>%
      select(auth_parent = instrument_id, parent_club_auth)
    lowk2 <- lowk %>%
      select(-any_of("parent_club_auth")) %>%
      mutate(link_parent = coalesce(parent_instrument,
                                    as.character(floor(suppressWarnings(as.numeric(instrument_id)))))) %>%
      left_join(auth_map, by = c("link_parent" = "auth_parent"))
    sprintf("ASEAN-minus-X authorization (addendum 14D): %d low-k instrument(s) (k_share bottom tercile, <= %.2f); of these, %d sit under a parent CODED as club-authorizing (parent_club_auth = 1), %d under a parent coded 0, and %d have an unexamined parent (blank -- not unauthorized). Earliest authorization instances per the addendum: e-ASEAN 2000 Art 3(g), Tourism Agreement 2002 Art 9(1), Charter Art 21(2).",
            nrow(lowk), ter,
            sum(lowk2$parent_club_auth %in% 1),
            sum(lowk2$parent_club_auth %in% 0),
            sum(is.na(lowk2$parent_club_auth)))
  } else "ASEAN-minus-X authorization (addendum 14D): k_share coverage too thin to form terciles."
}
write(c("", club_ln), file = "output/descriptives_summary.txt", append = TRUE)
cat("Club-authorization line appended.\n")

# --- accession_package tabulation (R9 addendum 15D) ---------------------------
# Accession packages were curated and partly pre-executed: for each pre-1995
# instrument, which later members acceded and the lag from ASEAN admission
# (negative = pre-admission deposit, pre_accession flag).
if (!"pre_accession" %in% names(dyads)) dyads$pre_accession <- 0L
pkg <- dyads %>%
  filter(d_adopt < as.Date("1995-01-01"), accession == 1) %>%
  mutate(lag_months = round(as.numeric(d_rat - d_joined) / 30.44, 1)) %>%
  select(instrument_id, d_adopt, member, d_rat, d_joined, lag_months,
         pre_accession, event)
pkg_sum <- pkg %>%
  group_by(instrument_id, d_adopt) %>%
  summarise(acceded = sum(!is.na(d_rat)), open_slots = sum(is.na(d_rat)),
            members = paste(sprintf("%s%s", member[!is.na(d_rat)],
                                    if_else(pre_accession[!is.na(d_rat)] == 1,
                                            "*", "")), collapse = ", "),
            .groups = "drop") %>%
  arrange(d_adopt)
writeLines(c(
  "accession_package tabulation (R9 addendum 15D)",
  "Pre-1995 instruments x later-member accessions; lag measured from ASEAN",
  "admission (* = pre-admission deposit, pre_accession flag). Packages were",
  "curated and partly pre-executed -- ATIC skipped by all CLMV; the",
  "Contractors Agreement included (addendum-stated dates arriving through",
  "the anomalous-dyads channel).",
  "",
  capture.output(print(as.data.frame(pkg_sum), row.names = FALSE)),
  "",
  "Dyad detail (dated accessions on pre-1995 instruments):",
  capture.output(print(as.data.frame(pkg %>% filter(!is.na(d_rat)) %>%
                                       arrange(instrument_id, d_rat)),
                       row.names = FALSE))),
  "output/tables/tab_accession_package.txt")
cat("accession_package tabulation saved.\n")

# =============================================================================
# R9 addendum 16, Part F: family, non-entry, deadline, closer, batch and
# dormant-accession descriptives. These read the HP-merged dyad file directly
# so that the class-excluded instruments (lapse of time, deferral) appear in
# their families. Every family table is ordered by d_adopt, never by ID:
# instrument 61 is the 2020 successor and 61.1 the 1995 founding agreement.
# Closers, batches and dormant accessions report dates as recorded (the final
# columns) and flag what falls after the analysis cutoff; durations and the
# free-riding share above are computed inside the analysis window.
# =============================================================================
fin_path <- "data/ratification_final.rds"
if (file.exists(fin_path)) {
  fin <- readRDS(fin_path)
  for (cc in c("flag_other_act", "accession_act", "anomaly_ww", "joint_instrument"))
    if (!cc %in% names(fin)) fin[[cc]] <- 0L
  if (!"accession_membership" %in% names(fin)) fin$accession_membership <- fin$accession
  CUT <- fin$d_cutoff[1]
  num_id <- function(x) suppressWarnings(as.numeric(x))
  mon <- function(a, b) as.numeric(a - b) / 30.44
  fin <- fin %>%
    mutate(title_any = coalesce(instrument_name, title_any),
           dep = !is.na(d_rat) & flag_other_act == 0,       # a consent act on record
           pivotal = accession == 0)                        # R6 (membership or accession act)
  inst_all <- fin %>% group_by(instrument_id) %>% slice(1) %>% ungroup()
  summ <- c("", strrep("=", 78),
            "R9 addendum 16, Part F (analysis cutoff unchanged: " %>% paste0(CUT, ")"),
            strrep("=", 78))

  # --- F1. family rule sequences ---------------------------------------------
  rs <- inst_all %>%
    transmute(
      parent_family, track = coalesce(afas_track, "family"),
      instrument_id, title = title_any, d_adopt,
      rat_type_effective = rat_type, eif_class, k_required,
      eif_lag_clause, deadline_type, deadline_days, consent_act, inst_status,
      d_eif, in_force_at_cutoff,
      months_adopt_to_eif = if_else(is.na(d_eif), "never",
                                    sprintf("%.1f", mon(d_eif, d_adopt))),
      trigger = if_else(in_estimation_sample == 1, "ratification", "none"),
      has_k = in_estimation_sample == 1 & rat_type == 2,
      has_deadline = in_estimation_sample == 1 & deadline_type %in% c("hard", "presumptive"),
      rule = case_when(
        eif_class %in% "auto_lapse" ~ "lapse of time (no ratification trigger)",
        eif_class %in% "auto_deferral" ~ "deferral (lapse of time; late members bound by their own act)",
        in_estimation_sample == 0 ~ paste0(eif_class, " (no ratification trigger)"),
        TRUE ~ paste0(
          case_when(rat_type == 1 ~ "unanimity",
                    rat_type == 2 ~ paste0("threshold k=", coalesce(as.character(k_required), "?")),
                    rat_type == 3 ~ "participating only",
                    rat_type == 4 ~ "individual activation"),
          if_else(deadline_type %in% c("hard", "presumptive"),
                  sprintf(" + %s deadline (%sd)", deadline_type, deadline_days), "")))) %>%
    group_by(parent_family) %>% filter(n() >= 3) %>%
    group_by(parent_family, track) %>%
    arrange(d_adopt, num_id(instrument_id), .by_group = TRUE) %>%
    mutate(
      seq_on_track = row_number(),
      p_trigger = lag(trigger), p_k = lag(has_k), p_kv = lag(k_required),
      p_dl = lag(has_deadline), p_class = lag(eif_class),
      thr = case_when(is.na(p_trigger) | trigger == "none" | p_trigger == "none" ~ NA_character_,
                      !p_k & has_k ~ "threshold_introduced",
                      p_k & !has_k ~ "threshold_dropped",
                      p_k & has_k & !is.na(p_kv) & !is.na(k_required) & p_kv != k_required ~ "threshold_changed",
                      TRUE ~ NA_character_),
      dlc = case_when(is.na(p_trigger) | trigger == "none" | p_trigger == "none" ~ NA_character_,
                      !p_dl & has_deadline ~ "deadline_added",
                      p_dl & !has_deadline ~ "deadline_dropped",
                      TRUE ~ NA_character_),
      transition = case_when(
        is.na(p_trigger) ~ "(first on track)",
        p_trigger == "ratification" & trigger == "none" ~ "ratification_removed",
        p_trigger == "none" & trigger == "ratification" ~ "ratification_restored",
        !is.na(thr) ~ thr,
        !is.na(dlc) ~ dlc,
        TRUE ~ "same"),
      # a second change at the same step (61.11: threshold in, deadline out)
      transition_also = if_else(!is.na(thr) & !is.na(dlc), dlc, NA_character_),
      # a change the vocabulary has no label for (lapse of time -> deferral)
      class_change = if_else(!is.na(p_class) & !is.na(eif_class) & p_class != eif_class,
                             paste(p_class, "->", eif_class), NA_character_)) %>%
    ungroup() %>%
    arrange(parent_family, d_adopt, num_id(instrument_id)) %>%
    select(parent_family, track, seq_on_track, instrument_id, title, d_adopt,
           rat_type_effective, eif_class, k_required, eif_lag_clause,
           deadline_type, deadline_days, consent_act, inst_status,
           months_adopt_to_eif, in_force_at_cutoff, rule, transition,
           transition_also, class_change)
  write.csv(rs, "output/tables/family_rule_sequences.csv", row.names = FALSE, na = "")
  # fixtures (addendum 16F)
  rule_of <- function(ids) rs$rule[match(ids, rs$instrument_id)]
  tr_of <- function(id) rs$transition[match(id, rs$instrument_id)]
  cls_of <- function(ids) rs$eif_class[match(ids, rs$instrument_id)]
  k_of <- function(ids) rs$k_required[match(ids, rs$instrument_id)]
  hard_unan <- function(ids) all(grepl("^unanimity \\+ hard deadline", rule_of(ids)))
  fx <- c(
    "AFAS general: unanimity + hard deadline on 61.2, 61.3, 61.4, 61.7" =
      hard_unan(c("61.2", "61.3", "61.4", "61.7")),
    "AFAS general: ratification_removed at 61.10" = identical(tr_of("61.10"), "ratification_removed"),
    "AFAS general: lapse of time on 61.12, 61.14, 61.16" =
      all(cls_of(c("61.12", "61.14", "61.16")) %in% "auto_lapse"),
    "AFAS general: deferral on 61.22, 61.25" = all(cls_of(c("61.22", "61.25")) %in% "auto_deferral"),
    "AFAS finance: unanimity + hard deadline on 61.5, 61.9" = hard_unan(c("61.5", "61.9")),
    "AFAS finance: ratification_removed at 61.13" = identical(tr_of("61.13"), "ratification_removed"),
    "AFAS finance: lapse of time on 61.17" = all(cls_of("61.17") %in% "auto_lapse"),
    "AFAS finance: deferral on 61.20, 61.23, 61.26" =
      all(cls_of(c("61.20", "61.23", "61.26")) %in% "auto_deferral"),
    "AFAS air: unanimity + hard deadline on 61.8" = hard_unan("61.8"),
    "AFAS air: threshold_introduced at 61.11 (k = 6)" =
      identical(tr_of("61.11"), "threshold_introduced") && isTRUE(k_of("61.11") == 6),
    "AFAS air: threshold_changed at 61.19 (k = 7)" =
      identical(tr_of("61.19"), "threshold_changed") && isTRUE(k_of("61.19") == 7),
    "AFAS air: k = 7 through 61.27" = all(k_of(c("61.19", "61.21", "61.24", "61.27")) %in% 7),
    "AFAFGIT: unanimity throughout except 53.6 and 53.9 (k = 6)" = {
      f53 <- rs %>% filter(parent_family == 53)
      all(grepl("^unanimity", f53$rule[!f53$instrument_id %in% c("53.6", "53.9")])) &&
        all(f53$k_required[f53$instrument_id %in% c("53.6", "53.9")] %in% 6)
    })
  summ <- c(summ, "",
    sprintf("F1. Family rule sequences: %d instruments in %d families of three or more -> output/tables/family_rule_sequences.csv",
            nrow(rs), n_distinct(rs$parent_family)),
    "    (adoption order within family and track; transition = change against the previous instrument on the same track).",
    sprintf("    Transition labels: %s.",
            paste(sprintf("%s %d", names(table(rs$transition)), as.integer(table(rs$transition))), collapse = ", ")),
    sprintf("    Steps outside the label vocabulary (shown in class_change): %s.",
            if (any(!is.na(rs$class_change) & rs$transition == "same"))
              paste(sprintf("%s (%s)", rs$instrument_id[!is.na(rs$class_change) & rs$transition == "same"],
                            rs$class_change[!is.na(rs$class_change) & rs$transition == "same"]), collapse = "; ")
            else "none"),
    sprintf("    Fixtures: %d of %d reproduced.", sum(fx), length(fx)),
    sprintf("      [%s] %s", ifelse(fx, "ok", "DEPARTS"), names(fx)))
  cat(sprintf("Family rule sequences saved (%d of %d fixtures reproduced).\n", sum(fx), length(fx)))

  # --- F2. never-in-force anatomy ---------------------------------------------
  ny <- fin %>%
    filter(inst_status %in% "not_yet_in_force") %>%
    group_by(instrument_id) %>%
    summarise(
      title = first(title_any), d_adopt = first(d_adopt),
      rat_type_effective = first(rat_type),
      pivotal_set = sum(pivotal),
      deposits_in_set = sum(pivotal & dep),
      holdouts = paste(member[pivotal & !dep], collapse = " "),
      dormant_accessions = paste(sprintf("%s %s", member[!pivotal & dep], d_rat[!pivotal & dep]),
                                 collapse = "; "),
      n_dormant_accessions = sum(!pivotal & dep),
      first_deposit = suppressWarnings(min(d_rat[pivotal & dep])),
      last_deposit = suppressWarnings(max(d_rat[pivotal & dep])),
      years_open_at_cutoff = round(as.numeric(CUT - first(d_adopt)) / 365.25, 1),
      deadline_type = first(deadline_type), deadline_days = first(deadline_days),
      n_signatories = first(n_signatories),
      in_force_at_cutoff = first(in_force_at_cutoff),
      .groups = "drop") %>%
    mutate(missing = pivotal_set - deposits_in_set,
           anatomy = case_when(missing <= 0 ~ "complete on record (status contradiction)",
                               missing == 1 ~ "single_holdout",
                               deposits_in_set <= 1 ~ "neglect",
                               missing <= pivotal_set / 3 ~ "minority",
                               TRUE ~ "split"),
           pool_matches_n_signatories = is.na(n_signatories) | n_signatories == pivotal_set) %>%
    left_join(fin %>% group_by(instrument_id) %>%
                summarise(deposits_from = paste(sprintf("%s %d", names(table(d_rat_source[pivotal & dep])),
                                                        as.integer(table(d_rat_source[pivotal & dep]))), collapse = ", "),
                          .groups = "drop"), by = "instrument_id") %>%
    mutate(caveat = if (file.exists("data/anomaly_registry.csv")) {
      rg <- read.csv("data/anomaly_registry.csv", colClasses = "character", na.strings = "")
      rg <- rg[is.na(rg$member) & rg$resolution %in% "unresolved", ]
      if_else(instrument_id %in% rg$instrument_id,
              "legacy deposit dates UNVERIFIED (registry: unresolved) -- anatomy provisional", NA_character_)
    } else NA_character_) %>%
    arrange(d_adopt) %>%
    select(instrument_id, title, d_adopt, rat_type_effective, pivotal_set,
           deposits_in_set, missing, holdouts, anatomy, n_dormant_accessions,
           dormant_accessions, first_deposit, last_deposit, years_open_at_cutoff,
           deadline_type, deadline_days, in_force_at_cutoff, n_signatories,
           pool_matches_n_signatories, deposits_from, caveat)
  write.csv(ny, "output/tables/nyif_anatomy.csv", row.names = FALSE, na = "")
  NY_EXPECT <- c("49", "52.12", "54", "60", "61.5", "61.7", "63.1", "70", "71", "73.1", "75", "76")
  NY_HARD <- c("61.5", "61.7", "63.1")
  ny_dep <- c(
    if (length(setdiff(NY_EXPECT, ny$instrument_id)))
      paste("expected but not coded not_yet_in_force:", paste(setdiff(NY_EXPECT, ny$instrument_id), collapse = ", ")),
    if (length(setdiff(ny$instrument_id, NY_EXPECT)))
      paste("coded not_yet_in_force but not on the expected list:", paste(setdiff(ny$instrument_id, NY_EXPECT), collapse = ", ")),
    if (any(ny$rat_type_effective != 1))
      paste("not effective rat_type 1:", paste(ny$instrument_id[ny$rat_type_effective != 1], collapse = ", ")),
    if (!setequal(ny$instrument_id[ny$deadline_type %in% "hard"], NY_HARD))
      paste("hard-deadline set is", paste(ny$instrument_id[ny$deadline_type %in% "hard"], collapse = ", "),
            "(expected", paste(NY_HARD, collapse = ", "), ")"),
    if (any(!ny$pool_matches_n_signatories))
      paste("pivotal set differs from n_signatories on:",
            paste(sprintf("%s (%d vs %d)", ny$instrument_id[!ny$pool_matches_n_signatories],
                          ny$pivotal_set[!ny$pool_matches_n_signatories],
                          ny$n_signatories[!ny$pool_matches_n_signatories]), collapse = ", ")))
  masked_inforce <- inst_all %>% filter(!is.na(d_eif), d_eif > CUT, in_estimation_sample == 1)
  summ <- c(summ, "",
    sprintf("F2. Never-in-force anatomy: %d instrument(s) with inst_status = not_yet_in_force -> output/tables/nyif_anatomy.csv",
            nrow(ny)),
    capture.output(print(as.data.frame(ny %>% select(instrument_id, d_adopt, pivotal_set, deposits_in_set,
                                                     holdouts, anatomy, n_dormant_accessions,
                                                     years_open_at_cutoff, deadline_type, deadline_days)),
                         row.names = FALSE)),
    sprintf("    Anatomy classes: %s.",
            paste(sprintf("%s %d", names(table(ny$anatomy)), as.integer(table(ny$anatomy))), collapse = ", ")),
    sprintf("    Holdout counts by member: %s.", {
      h <- sort(table(unlist(strsplit(ny$holdouts, " "))), decreasing = TRUE)
      paste(sprintf("%s %d", names(h), as.integer(h)), collapse = ", ") }),
    sprintf("    Provisional rows (deposit dates unverified in the registry): %s.",
            if (any(!is.na(ny$caveat))) paste(ny$instrument_id[!is.na(ny$caveat)], collapse = ", ") else "none"),
    sprintf("    Against the expected twelve (all rat_type 1; hard deadline on 61.5, 61.7, 63.1): %s.",
            if (length(ny_dep)) paste("DEPARTURES --", paste(ny_dep, collapse = "; ")) else "no departure"),
    sprintf("    Not in force at the analysis cutoff although in force today (EIF after %s, masked): %s.", CUT,
            if (nrow(masked_inforce)) paste(sprintf("%s (EIF %s)", masked_inforce$instrument_id, masked_inforce$d_eif),
                                            collapse = ", ") else "none"))
  cat(sprintf("NYIF anatomy saved (%d instruments; %s).\n", nrow(ny),
              if (length(ny_dep)) "departures from the expected twelve" else "matches the expected twelve"))

  # --- F3. status crosstab, both margins (replaces the addendum-14D cell) ------
  est_inst <- inst_all %>% filter(in_estimation_sample == 1) %>%
    mutate(status = coalesce(inst_status, "uncoded"),
           rule = factor(rat_type, 1:4, c("rt1 unanimous", "rt2 subset", "rt3 participating", "rt4 individual")),
           dl = case_when(deadline_type %in% "hard" ~ "hard deadline",
                          deadline_type %in% "presumptive" ~ "presumptive deadline",
                          deadline_type %in% "none" ~ "no deadline",
                          TRUE ~ "deadline uncoded"))
  ct_rule <- addmargins(table(status = est_inst$status, rule = est_inst$rule))
  ct_dl <- addmargins(table(status = est_inst$status, deadline = est_inst$dl))
  ny_est <- est_inst %>% filter(status == "not_yet_in_force")
  summ <- c(summ, "",
    "F3. Status crosstab, estimation sample (addendum 16F replaces the addendum-14D theory cell).",
    "    inst_status x effective rat_type:",
    paste0("    ", capture.output(print(ct_rule))),
    "    inst_status x deadline:",
    paste0("    ", capture.output(print(ct_dl))),
    sprintf("    Non-entry is %s to unanimity (%d of %d not_yet_in_force instruments are rat_type 1).",
            if (all(ny_est$rat_type == 1)) "CONFINED" else "NOT confined", sum(ny_est$rat_type == 1), nrow(ny_est)),
    sprintf("    It is NOT confined to instruments without a deadline: %d of %d carry a hard deadline (%s); %d have none; %d uncoded.",
            sum(ny_est$deadline_type %in% "hard"), nrow(ny_est),
            paste(ny_est$instrument_id[ny_est$deadline_type %in% "hard"], collapse = ", "),
            sum(ny_est$deadline_type %in% "none"), sum(is.na(ny_est$deadline_type))))

  # --- F4. deadline outcomes ----------------------------------------------------
  dlo <- inst_all %>%
    filter(deadline_type %in% c("hard", "presumptive")) %>%
    transmute(instrument_id, title = title_any, parent_family,
              track = coalesce(afas_track, ""), d_adopt, rat_type_effective = rat_type,
              eif_class, deadline_type, deadline_anchor, deadline_days, d_deadline,
              d_eif, in_force_at_cutoff, inst_status,
              overshoot_months = if_else(is.na(d_eif), "never",
                                         sprintf("%+.1f", mon(d_eif, d_deadline))),
              overshoot_num = mon(d_eif, d_deadline),
              legacy_eif_was_deadline = !is.na(d_eif_orig) & !is.na(d_deadline) & d_eif_orig == d_deadline) %>%
    arrange(parent_family, d_adopt)
  write.csv(dlo %>% select(-overshoot_num), "output/tables/deadline_outcomes.csv", row.names = FALSE, na = "")
  DL_EXPECT <- c("61.2" = "+5.7", "61.3" = "+7.3", "61.4" = "+21.0", "61.8" = "+31.4",
                 "61.9" = "+32.3", "61.5" = "never", "61.7" = "never", "63.1" = "never")
  dl_got <- dlo$overshoot_months[match(names(DL_EXPECT), dlo$instrument_id)]
  dl_ok <- !is.na(dl_got) & dl_got == DL_EXPECT
  dlo_est <- dlo %>% filter(eif_class %in% c("deposit_unanimous", "deposit_subset",
                                             "deposit_participating", "deposit_individual") | is.na(eif_class))
  summ <- c(summ, "",
    sprintf("F4. Deadline outcomes: %d instrument(s) with a hard or presumptive deadline (%d in the estimation sample) -> output/tables/deadline_outcomes.csv",
            nrow(dlo), nrow(dlo_est)),
    capture.output(print(as.data.frame(dlo %>% arrange(desc(is.na(d_eif)), desc(overshoot_num)) %>%
                                         select(instrument_id, track, rat_type_effective, eif_class, deadline_type,
                                                deadline_days, d_deadline, d_eif, overshoot_months) %>% head(14)),
                         row.names = FALSE)),
    sprintf("    Estimation sample: %d never entered into force; %d entered late (median overshoot %.1f months); %d on or before the deadline.",
            sum(is.na(dlo_est$d_eif)), sum(dlo_est$overshoot_num > 0, na.rm = TRUE),
            median(dlo_est$overshoot_num[dlo_est$overshoot_num > 0], na.rm = TRUE),
            sum(dlo_est$overshoot_num <= 0, na.rm = TRUE)),
    sprintf("    Expected overshoots for the 'not later than <date>' family: %s.",
            paste(sprintf("%s %s%s", names(DL_EXPECT), dl_got, ifelse(dl_ok, "", paste0(" [EXPECTED ", DL_EXPECT, "]"))),
                  collapse = ", ")),
    sprintf("    %d of %d reproduced.", sum(dl_ok), length(dl_ok)))
  cat(sprintf("Deadline outcomes saved (%d of %d expected overshoots reproduced).\n", sum(dl_ok), length(dl_ok)))

  # --- F5. closers ----------------------------------------------------------------
  est <- fin %>% filter(in_estimation_sample == 1, pivotal, flag_r5 == 0)
  # unanimity, in force: the last pivotal deposit at or before EIF
  cl1 <- est %>%
    filter(rat_type == 1, !is.na(d_eif), dep) %>%
    group_by(instrument_id) %>%
    mutate(n_post_eif = sum(d_rat > d_eif + 7)) %>%
    filter(d_rat <= d_eif + 7) %>%
    arrange(d_rat, .by_group = TRUE) %>%
    summarise(
      title = first(title_any), parent_family = first(parent_family), d_adopt = first(d_adopt),
      d_eif = first(d_eif), external_pivots = first(coalesce(as.integer(external_pivots), 0L)),
      n_deposits = n(), n_post_eif = first(n_post_eif),
      d_last = max(d_rat),
      members = paste(member[d_rat == max(d_rat)], collapse = "/"),
      n_tied = sum(d_rat == max(d_rat)),
      d_prev = { u <- sort(unique(d_rat)); if (length(u) >= 2) u[length(u) - 1] else as.Date(NA) },
      anomaly_ww = max(anomaly_ww), .groups = "drop") %>%
    transmute(instrument_id, title, parent_family, d_adopt, rat_type = 1L,
              role = "last pivotal depositor (unanimity)", member = members, n_tied,
              d_rat = d_last, d_eif,
              gap_to_previous_deposit_months = round(mon(d_last, d_prev), 1),
              lag_from_eif_months = NA_real_,
              months_adopt_to_deposit = round(mon(d_last, d_adopt), 1),
              n_deposits, n_post_eif_deposits = n_post_eif, external_pivots, anomaly_ww,
              within_window = as.integer(d_last <= CUT & d_eif <= CUT))
  # A pool member with no deposit on record, on an instrument in force under
  # unanimity: the last depositor on file is then not the closer. The row is
  # kept and says so (the review list asks for the missing record)
  cl1_missing <- est %>% filter(rat_type == 1, !is.na(d_eif), !dep) %>%
    group_by(instrument_id) %>% summarise(pool_not_on_file = paste(member, collapse = "/"), .groups = "drop")
  cl1 <- cl1 %>% left_join(cl1_missing, by = "instrument_id") %>%
    mutate(note = ifelse(is.na(pool_not_on_file), NA_character_,
                         sprintf("closing deposit not on file: %s has no deposit on record, so the member shown is the last of the deposits on file and may not be the closer",
                                 pool_not_on_file))) %>%
    select(-pool_not_on_file)
  # Unanimity instruments with an EIF date on file that get NO row above: none
  # of their pool deposits on file is dated at or before the EIF (so there is
  # no "last deposit before the EIF" to show). They are named in the summary,
  # so that the table is not read as covering every unanimity instrument in force
  cl1_out <- est %>% filter(rat_type == 1, !is.na(d_eif)) %>%
    group_by(instrument_id) %>%
    summarise(d_eif = first(d_eif), n_pool = n(), n_dep = sum(dep), n_none = sum(!dep),
              none = paste(member[!dep], collapse = "/"), .groups = "drop") %>%
    filter(!instrument_id %in% cl1$instrument_id)
  # subset rule: the kth depositor, and everyone after activation
  cl2_base <- est %>%
    filter(rat_type == 2, !is.na(k_required), dep) %>%
    group_by(instrument_id) %>%
    arrange(d_rat, .by_group = TRUE) %>%
    mutate(ord = row_number(), n_deposits = n(),
           kth_date = if (n() >= first(k_required)) d_rat[first(k_required)] else as.Date(NA)) %>%
    ungroup()
  cl2_act <- cl2_base %>%
    filter(!is.na(kth_date), d_rat == kth_date) %>%
    group_by(instrument_id) %>%
    summarise(title = first(title_any), parent_family = first(parent_family), d_adopt = first(d_adopt),
              member = paste(member, collapse = "/"), n_tied = n(), d_rat = first(d_rat),
              d_eif = first(d_eif), k = first(k_required), n_deposits = first(n_deposits),
              external_pivots = first(coalesce(as.integer(external_pivots), 0L)),
              anomaly_ww = max(anomaly_ww), .groups = "drop") %>%
    transmute(instrument_id, title, parent_family, d_adopt, rat_type = 2L,
              role = sprintf("activating depositor (k = %d, by the clause)", k), member, n_tied,
              d_rat, d_eif, gap_to_previous_deposit_months = NA_real_,
              lag_from_eif_months = round(mon(d_rat, d_eif), 1),
              months_adopt_to_deposit = round(mon(d_rat, d_adopt), 1),
              n_deposits, n_post_eif_deposits = NA_integer_, external_pivots, anomaly_ww,
              within_window = as.integer(d_rat <= CUT & !is.na(d_eif) & d_eif <= CUT))
  cl2_post <- cl2_base %>%
    filter(!is.na(d_eif), d_rat > d_eif) %>%
    transmute(instrument_id, title = title_any, parent_family, d_adopt, rat_type = 2L,
              role = "post-activation depositor", member, n_tied = 1L, d_rat, d_eif,
              gap_to_previous_deposit_months = NA_real_,
              lag_from_eif_months = round(mon(d_rat, d_eif), 1),
              months_adopt_to_deposit = round(mon(d_rat, d_adopt), 1),
              n_deposits, n_post_eif_deposits = NA_integer_,
              external_pivots = coalesce(as.integer(external_pivots), 0L), anomaly_ww,
              within_window = as.integer(d_rat <= CUT & d_eif <= CUT))
  closers <- bind_rows(cl1, cl2_act, cl2_post) %>%
    arrange(rat_type, d_adopt, num_id(instrument_id), d_rat)
  write.csv(closers, "output/tables/closers.csv", row.names = FALSE, na = "")
  tally <- function(x, w = NULL) {
    mem <- unlist(strsplit(x$member, "/"))
    as.data.frame(table(member = factor(mem, levels = sort(unique(fin$member)))), responseName = "n")
  }
  c1_int <- cl1 %>% filter(external_pivots == 0)      # ASEAN-internal pools only
  cs <- tally(c1_int) %>% rename(last_on_unanimity = n) %>%
    left_join(tally(c1_int %>% filter(within_window == 1)) %>% rename(last_on_unanimity_in_window = n), by = "member") %>%
    left_join(tally(cl2_act) %>% rename(activating_on_subset = n), by = "member") %>%
    left_join(tally(cl2_post) %>% rename(post_activation_on_subset = n), by = "member") %>%
    left_join(cl2_post %>% group_by(member) %>%
                summarise(median_lag_after_eif_months = round(median(lag_from_eif_months), 1), .groups = "drop") %>%
                mutate(member = factor(member, levels = levels(tally(cl1)$member))), by = "member") %>%
    arrange(desc(last_on_unanimity))
  write.csv(cs, "output/tables/closers_summary.csv", row.names = FALSE, na = "")
  # orientation check against HP's legacy count (uncorrected file, legacy rat_type 1,
  # without the twelve reclassified instruments, completed = every pivotal dyad dated)
  TWELVE <- c("61.10", "61.12", "61.13", "61.14", "61.16", "61.17",
              "61", "61.20", "61.22", "61.23", "61.25", "61.26")
  rt_leg <- if ("rat_type_orig" %in% names(fin)) fin$rat_type_orig else fin$rat_type
  leg <- fin %>%
    mutate(rt_leg = rt_leg) %>%
    filter(rt_leg == 1, !instrument_id %in% TWELVE, accession_membership == 0) %>%
    group_by(instrument_id) %>%
    filter(all(!is.na(d_rat_orig))) %>%
    summarise(last = paste(member[d_rat_orig == max(d_rat_orig)], collapse = "/"), .groups = "drop")
  leg_tab <- sort(table(unlist(strsplit(leg$last, "/"))), decreasing = TRUE)
  top_gap <- cl1 %>% filter(!is.na(gap_to_previous_deposit_months)) %>%
    arrange(desc(gap_to_previous_deposit_months)) %>% head(8)
  summ <- c(summ, "",
    sprintf("F5. Closers -> output/tables/closers.csv (%d rows), closers_summary.csv", nrow(closers)),
    sprintf("    Unanimity, in force: %d instruments (%d with an ASEAN-internal pool; %d with external pivots shown but not tallied; %d closed by a same-day tie; %d with the closing deposit or EIF after the cutoff).",
            nrow(cl1), nrow(c1_int), sum(cl1$external_pivots == 1), sum(cl1$n_tied > 1), sum(cl1$within_window == 0)),
    sprintf("    On %d of them a pool member has no deposit on record, so the member shown may not be the closer: %s. The as-recorded tally counts them; the in-window tally leaves out those whose EIF is after the cutoff.",
            sum(!is.na(cl1$note)),
            if (any(!is.na(cl1$note))) paste(sprintf("%s (shown: %s; no record: %s)", cl1$instrument_id[!is.na(cl1$note)], cl1$member[!is.na(cl1$note)],
                                                       sub("^closing deposit not on file: (.*?) has no deposit.*$", "\\1", cl1$note[!is.na(cl1$note)])), collapse = "; ") else "none"),
    sprintf("    Not in the table: %d unanimity instrument(s) with an EIF date on file of which no pool deposit on file is dated at or before that date%s",
            nrow(cl1_out),
            if (nrow(cl1_out)) paste0(": ", paste(sprintf("%s (EIF on file %s; %d of %d pool deposits on file, all later; no record: %s)", cl1_out$instrument_id,
                                                          cl1_out$d_eif, cl1_out$n_dep, cl1_out$n_pool, ifelse(cl1_out$n_none > 0, cl1_out$none, "none")), collapse = "; "),
                                      ". They are on the review list (deposits after the EIF under unanimity).") else "."),
    sprintf("    Subset rule: %d instruments with an activating (kth) depositor; %d post-activation deposits.",
            nrow(cl2_act), nrow(cl2_post)),
    "    By member (ties counted for each tied member):",
    paste0("    ", capture.output(print(cs, row.names = FALSE))),
    "    Longest waits for the last depositor (months after the previous deposit):",
    paste0("    ", capture.output(print(as.data.frame(top_gap %>% select(instrument_id, member, d_rat,
                                                                         gap_to_previous_deposit_months, d_eif)),
                                    row.names = FALSE))),
    sprintf("    Orientation check (legacy dates, legacy rat_type 1, without the twelve reclassified instruments, every pivotal dyad dated): %d completed instruments; last depositor %s. HP's figure for orientation: IDN 13 of 54, THA 9, PHL 7, MYS 6.",
            nrow(leg), paste(sprintf("%s %d", names(leg_tab), as.integer(leg_tab)), collapse = ", ")))
  cat(sprintf("Closers saved (%d unanimity closers, %d activating, %d post-activation).\n",
              nrow(cl1), nrow(cl2_act), nrow(cl2_post)))

  # --- F6. deposit batches ---------------------------------------------------------
  bt <- fin %>%
    filter(!is.na(deposit_batch_id)) %>%
    group_by(deposit_batch_id) %>%
    arrange(d_adopt, num_id(instrument_id), .by_group = TRUE) %>%
    summarise(member = first(member), d_rat = first(d_rat), n_instruments = n(),
              instruments = paste(instrument_id, collapse = "; "),
              n_families = n_distinct(parent_family),
              families = paste(sort(unique(parent_family)), collapse = "; "),
              single_family = n_distinct(parent_family) == 1,
              n_in_estimation_sample = sum(in_estimation_sample == 1 & pivotal),
              joint_instrument = max(joint_instrument),
              earliest_adopted = first(instrument_id),
              after_cutoff = as.integer(first(d_rat) > CUT), .groups = "drop") %>%
    arrange(desc(n_instruments), d_rat)
  write.csv(bt, "output/tables/deposit_batches.csv", row.names = FALSE, na = "")
  n_dated <- sum(!is.na(fin$d_rat))
  est_dep <- fin %>% filter(in_estimation_sample == 1, pivotal, flag_r5 == 0, status == 1)
  summ <- c(summ, "",
    sprintf("F6. Deposit batches (same member, same final date, two or more instruments) -> output/tables/deposit_batches.csv"),
    sprintf("    %d batches cover %d of %d dated dyads (%.0f%%); size distribution %s.",
            nrow(bt), sum(bt$n_instruments), n_dated, 100 * sum(bt$n_instruments) / n_dated,
            paste(sprintf("%dx%d", as.integer(table(bt$n_instruments)), as.integer(names(table(bt$n_instruments)))),
                  collapse = ", ")),
    sprintf("    %d batches stay inside one family, %d span families; %d documented joint instrument(s) (one document, several instruments).",
            sum(bt$single_family), sum(!bt$single_family), sum(bt$joint_instrument)),
    sprintf("    Estimation-sample events: %d of %d (%.0f%%) belong to a batch -- dyads within a family are not independent (04 clusters by family and re-estimates on one dyad per batch).",
            sum(!is.na(est_dep$deposit_batch_id)), nrow(est_dep),
            100 * mean(!is.na(est_dep$deposit_batch_id))),
    "    Largest batches:",
    paste0("    ", capture.output(print(as.data.frame(bt %>% head(10) %>%
                                                        select(member, d_rat, n_instruments, n_families, instruments)),
                                    row.names = FALSE))))
  cat(sprintf("Deposit batches saved (%d batches).\n", nrow(bt)))

  # --- F7. dormant accessions --------------------------------------------------------
  # accession acts made while the instrument was not in force: by membership
  # (the member joined ASEAN after adoption) or by the act's own type
  da <- fin %>%
    filter(!is.na(d_rat), accession_membership == 1 | accession_act == 1,
           is.na(d_eif) | d_rat < d_eif) %>%
    transmute(member, d_rat, instrument_id, title = title_any, d_adopt,
              act_type = coalesce(act_type, "(untyped; accession by membership)"),
              basis = case_when(flag_other_act == 1 ~ "another legal act: accession protocol to the parent agreement (registry other_act); no event on this instrument",
                                accession_membership == 1 & accession_act == 1 ~ "member joined after adoption; act typed accession",
                                accession_membership == 1 ~ "member joined after adoption",
                                TRUE ~ "act typed accession (member already in ASEAN at adoption)"),
              d_eif, inst_status,
              outcome = if_else(is.na(d_eif), "still not in force",
                                paste("entered into force", d_eif)),
              months_dormant = round(mon(coalesce(d_eif, CUT), d_rat), 1),
              pre_accession = if ("pre_accession" %in% names(fin)) pre_accession else 0L) %>%
    arrange(member, d_rat)
  write.csv(da, "output/tables/dormant_accessions.csv", row.names = FALSE, na = "")
  da_m <- da %>% group_by(member) %>%
    summarise(n = n(), still_not_in_force = sum(is.na(d_eif)),
              first = min(d_rat), last = max(d_rat),
              instruments = paste(instrument_id, collapse = " "), .groups = "drop")
  summ <- c(summ, "",
    sprintf("F7. Dormant accessions (accession acts on instruments not in force at the time) -> output/tables/dormant_accessions.csv"),
    sprintf("    %d act(s) by %d member(s) on %d instrument(s); %d on instruments that are still not in force.",
            nrow(da), n_distinct(da$member), n_distinct(da$instrument_id), sum(is.na(da$d_eif))),
    paste0("    ", capture.output(print(as.data.frame(da_m), row.names = FALSE))))
  cat(sprintf("Dormant accessions saved (%d acts).\n", nrow(da)))

  # --- F8. medians by activation rule (for the instalment report) ---------------------
  km_med <- function(df) {
    f <- survfit(Surv(dur, event) ~ 1, data = df)
    unname(summary(f)$table["median"])
  }
  dur_tab <- main %>%
    group_by(rat_type) %>%
    group_modify(~ tibble(instruments = n_distinct(.x$instrument_id), dyads = nrow(.x),
                          events = sum(.x$event),
                          median_months_events = round(median(.x$dur[.x$event == 1]), 1),
                          km_median_months = round(km_med(.x), 1))) %>%
    ungroup() %>%
    mutate(rule = RULE_LAB[rat_type]) %>%
    select(rat_type, rule, everything())
  write.csv(dur_tab, "output/tables/duration_by_rat_type.csv", row.names = FALSE, na = "")
  summ <- c(summ, "",
    "F8. Duration by activation rule, estimation sample (pivotal set; open-club joiners in; medians in months from adoption):",
    paste0("    ", capture.output(print(as.data.frame(dur_tab), row.names = FALSE))),
    sprintf("    Free-riding share (rat_type 2/3, within the analysis window): %.0f%% of pivotal-set members ratify after collective EIF.",
            100 * headline))
  write(summ, file = "output/descriptives_summary.txt", append = TRUE)
  cat("Part F summary appended to output/descriptives_summary.txt.\n")
} else {
  write(c("", "R9 addendum 16 Part F: data/ratification_final.rds not found -- run 00c first."),
        file = "output/descriptives_summary.txt", append = TRUE)
}

# --- Structurally ineligible dyads (R9 addenda 11A / 12) --------------------
inel_f <- "data/ineligible_dyads.rds"
inel <- if (file.exists(inel_f)) readRDS(inel_f) else NULL
cat(sprintf("Ineligible dyads (addenda 11A/12): %d excluded from the risk set (not censored laggards).\n",
            if (is.null(inel)) 0L else nrow(inel)))
write(if (!is.null(inel) && nrow(inel) > 0) c(
  "",
  sprintf("Structurally ineligible dyads (addenda 11A/12): %d -- gated instruments where the member never ratified the parent (ineligible = 1) or entered at/after the endpoint (= 2); participants-only clubs where the member never joined (= 3, addendum 12). Excluded from the risk set; NOT censored laggards:",
          nrow(inel)),
  capture.output(print(inel %>% count(instrument_id, ineligible) %>%
                         as.data.frame(), row.names = FALSE))
) else c("", "Structurally ineligible dyads (addenda 11A/12): none."),
  file = "output/descriptives_summary.txt", append = TRUE)

# --- Censoring classes (R9 addendum 12) -------------------------------------
# Cutoff-censored dyads are 'still pending'; window-closed dyads sit on
# terminated instruments where ratification became legally impossible at
# d_terminated -- reported separately so the two are never conflated.
if ("censor_class" %in% names(dyads)) {
  cens <- dyads %>% filter(event == 0) %>% count(censor_class)
  n_win <- sum(cens$n[cens$censor_class %in% "window_closed"])
  cat(sprintf("Censoring classes (addendum 12): %d cutoff / %d window-closed.\n",
              sum(cens$n[cens$censor_class %in% "cutoff"]), n_win))
  write(c(
    "",
    sprintf("Censoring classes (addendum 12): %d cutoff-censored ('still pending') / %d window-closed (terminated instrument; administratively censored at d_terminated -- 'window closed', not still pending).%s",
            sum(cens$n[cens$censor_class %in% "cutoff"]), n_win,
            if (n_win == 0) " No termination dates coded yet (32.1's supersession date pending portal/CIL; wholesale status harvest = R10 portal scrape)." else "")),
    file = "output/descriptives_summary.txt", append = TRUE)
}

# --- Accession footnote (R6 descriptive) ------------------------------------
acc <- dyads %>% filter(accession == 1)
writeLines(c(
  "Descriptive footnote: accession dyads (member joined ASEAN after adoption)",
  sprintf("N = %d dyads across %d instruments; excluded from all models (R6).",
          nrow(acc), n_distinct(acc$instrument_id)),
  capture.output(print(acc %>% count(member, name = "dyads") %>% as.data.frame(),
                       row.names = FALSE)),
  sprintf("Of these, %d deposited an instrument of accession/ratification by the cutoff (median %.1f months after ASEAN entry).",
          sum(acc$event), median((acc %>% filter(event == 1) %>%
            mutate(m = as.numeric(d_end - d_joined) / 30.44))$m))),
  "output/tables/tab_accession_footnote.txt")
cat("Accession footnote saved.\n")
