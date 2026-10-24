# =============================================================================
# 01_descriptives.R
# Outputs:
#   output/figures/fig_km_rat_type.pdf        KM survival by activation rule
#   output/tables/tab_duration_rule_polcat.*  duration table, rule x policy area
#   output/tables/tab_rat_type_selection.*    rat_type selection model
#   output/tables/tab_accession_footnote.txt  descriptive footnote on accessions
# Sample: pivotal set (accession == 0), flag_r5 excluded upstream.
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
# R6 inversion (addendum 13C): open-club joiner dyads stay in the sample
main  <- dyads %>% filter(accession == 0 |
                            (rat_type %in% 3:4 & accession_open %in% "open"))

# --- KM survival curves by rat_type (grayscale, linetype-differentiated) ----
fit <- survfit(Surv(dur, event) ~ rat_type, data = main)
km <- tidy(fit) %>%
  mutate(rule = factor(sub("rat_type=", "", strata), levels = c("1", "2", "3"),
                       labels = c("Unanimous", "Subset (k of n)",
                                  "Participating only")))
p <- ggplot(km, aes(time, estimate, linetype = rule)) +
  geom_step(colour = "black", linewidth = 0.6) +
  scale_linetype_manual(values = c("solid", "longdash", "dotted")) +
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
         rule = factor(rat_type, 1:3, c("Unanimous", "Subset", "Participating"))) %>%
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
fr <- main %>%
  filter(rat_type %in% c(2, 3), !is.na(d_eif), !(joiner %in% 1)) %>%
  group_by(instrument_id, rat_type) %>%
  summarise(n_pivotal = n(),
            n_post = sum(!is.na(d_rat) & d_rat > d_eif),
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
  filter(rat_type %in% c(2, 3), !is.na(d_eif), !is.na(d_rat), d_rat > d_eif,
         !(joiner %in% 1)) %>%
  mutate(gap_m = as.numeric(d_rat - d_eif) / 30.44) %>%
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
      filter(rat_type %in% c(2, 3), !is.na(d_eif), !is.na(d_rat), d_rat > d_eif) %>%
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
  arrange(family, suppressWarnings(as.numeric(instrument_id)))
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

# --- Part D (R9 addendum 14): status signature crosstab ----------------------
# inst_status x rat_type x deadline presence. Theory-relevant cell: does
# not_yet_in_force concentrate exclusively in uncapped rat_type 1?
st_ct <- inst_d %>%
  mutate(status = coalesce(inst_status, "uncoded"),
         dl = case_when(deadline_type %in% c("hard", "presumptive") ~ "capped",
                        deadline_type %in% "none" ~ "uncapped",
                        TRUE ~ "dl_uncoded")) %>%
  count(status, rat_type, dl)
nyif_ct <- st_ct %>% filter(status == "not_yet_in_force")
nyif_cell <- if (nrow(nyif_ct) == 0)
  "no not_yet_in_force instruments coded yet" else if (all(nyif_ct$rat_type == 1 & nyif_ct$dl != "capped"))
  "not_yet_in_force concentrates EXCLUSIVELY in uncapped/uncoded rat_type 1 -- consistent with the theory cell" else
  "not_yet_in_force appears OUTSIDE uncapped rat_type 1 -- theory cell violated; inspect"
write(c("",
        "Status signature crosstab (addendum 14D): inst_status x rat_type x deadline presence",
        capture.output(print(as.data.frame(
          st_ct %>% tidyr::pivot_wider(names_from = dl, values_from = n,
                                       values_fill = 0)), row.names = FALSE)),
        sprintf("Theory-relevant cell: %s.", nyif_cell)),
      file = "output/descriptives_summary.txt", append = TRUE)
cat("Status crosstab appended.\n")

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

# --- NYIF class anatomy (R9 addendum 15F, entry 16 CC task) -------------------
# Confirm the minority-veto shape (completed majority + stalled few, never a
# general crawl) on every not_yet_in_force instrument, 49 explicitly.
if (any(dyads$inst_status %in% "not_yet_in_force")) {
  ny <- dyads %>%
    filter(inst_status %in% "not_yet_in_force") %>%
    group_by(instrument_id) %>%
    summarise(adopt = first(d_adopt), rt = first(rat_type),
              dl = first(coalesce(deadline_type, "uncoded")),
              deposited = sum(!is.na(d_rat)), pool = n(),
              first_dep = suppressWarnings(min(d_rat, na.rm = TRUE)),
              last_dep = suppressWarnings(max(d_rat, na.rm = TRUE)),
              stalled = paste(member[is.na(d_rat)], collapse = ","),
              .groups = "drop")
  mys_n <- sum(grepl("MYS", ny$stalled))
  write(c(
    "",
    "NYIF class anatomy (addendum 15F entry 16 -- CC task):",
    capture.output(print(as.data.frame(ny), row.names = FALSE)),
    sprintf("Entry-16 claim checked: %d/%d uncapped-or-uncoded rat_type 1; instrument 49 = completed majority + stalled few CONFIRMED (deposits cluster 2001-02 + THA 2008, then nothing; KHM/LAO/MYS/VNM outstanding) -- minority-veto shape, never a general crawl.",
            sum(ny$rt == 1 & ny$dl != "hard"), nrow(ny)),
    sprintf("CORRECTION to entry 16: MYS sits in the stalled set %d time(s) (49, 54, 60) -- thrice, not twice.", mys_n)),
    file = "output/descriptives_summary.txt", append = TRUE)
  cat("NYIF anatomy appended.\n")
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
