# =============================================================================
# 05_exploratory.R
# R9 addendum 2, downstream addition: the deadline-as-pivotality-patch test.
# Within rat_type 1 (unanimous activation), compare ratification hazards of
# deadline-bearing (deadline_type == "hard") vs non-deadline
# (deadline_type == "none") instruments. Presumptive instruments are excluded
# from the contrast (not compliance deadlines; reviewed separately).
#
# EXPLORATORY, NOT HYPOTHESIS-TESTING: deadline clauses are drafted with the
# instrument, so assignment is endogenous to anticipated ratification
# frictions; this is a descriptive pattern check for the theory discussion.
#
# Activates only once HP's deadline_type coding is merged (00c); before that
# it writes a placeholder note and exits cleanly.
# Outputs: output/tables/tab_exploratory_deadline_rt1.txt
#          output/figures/fig_km_deadline_rt1.pdf (when active)
# =============================================================================

suppressMessages({
  library(dplyr)
  library(ggplot2)
  library(survival)
  library(broom)
})
source("_helpers.R")

OUT <- "output/tables/tab_exploratory_deadline_rt1.txt"
panel <- load_main_panel()

dl_supplied <- "deadline_type" %in% names(panel) &&
  any(!is.na(panel$deadline_type))
rt1 <- if (dl_supplied) {
  panel %>%
    filter(rat_type == 1, deadline_type %in% c("hard", "none")) %>%
    mutate(hard_dl = as.integer(deadline_type == "hard"))
} else panel[0, ]
n_hard <- if (nrow(rt1)) n_distinct(rt1$instrument_id[rt1$hard_dl == 1]) else 0
n_none <- if (nrow(rt1)) n_distinct(rt1$instrument_id[rt1$hard_dl == 0]) else 0

if (!dl_supplied || n_hard == 0 || n_none == 0) {
  writeLines(c(
    "Exploratory: deadline-as-pivotality-patch test (R9 addendum 2) -- NOT YET ACTIVE",
    if (!dl_supplied)
      "deadline_type not yet supplied by HP (template pending)."
    else
      sprintf("No estimable contrast within rat_type 1: %d hard vs %d none instruments.",
              n_hard, n_none),
    "The check activates automatically after 00c merges the filled template."),
    OUT)
  cat("Exploratory deadline test: not yet active; placeholder written.\n")
} else {
  # dyad-level frame for KM + descriptives
  dd <- rt1 %>%
    group_by(instrument_id, member) %>% slice(n()) %>% ungroup() %>%
    mutate(dur = t_stop, event = event_ivl)
  km <- tidy(survfit(Surv(dur, event) ~ hard_dl, data = dd)) %>%
    mutate(grp = factor(sub("hard_dl=", "", strata), levels = c("1", "0"),
                        labels = c("Hard deadline", "No deadline")))
  p <- ggplot(km, aes(time, estimate, linetype = grp)) +
    geom_step(colour = "black", linewidth = 0.6) +
    scale_linetype_manual(values = c("solid", "dotted")) +
    coord_cartesian(xlim = c(0, 120)) +
    labs(x = "Months since adoption", y = "Share not yet ratified",
         linetype = NULL,
         caption = "Unanimous-activation instruments only; presumptive excluded. Exploratory.") +
    theme_paper()
  ggsave("output/figures/fig_km_deadline_rt1.pdf", p, width = 6.5, height = 4.5,
         device = pdf)
  lr <- survdiff(Surv(dur, event) ~ hard_dl, data = dd)
  med <- dd %>%
    filter(event == 1) %>%
    group_by(hard_dl) %>%
    summarise(median_months = round(median(dur), 1), n_ratified = n(),
              .groups = "drop")

  # counting-process Cox on the yearly panel; divergence held as control
  m_e <- coxph(Surv(t_start, t_stop, event_ivl) ~ hard_dl + zkofecgi_adopt,
               data = rt1, cluster = instrument_id)
  writeLines(c(
    "Exploratory: deadline-as-pivotality-patch test (R9 addendum 2)",
    "Within unanimous-activation (rat_type 1) instruments: does a hard ratification",
    "deadline substitute for the missing pivotality pressure? EXPLORATORY -- deadline",
    "clauses are drafted with the instrument (assignment endogenous); descriptive",
    "pattern check only, not hypothesis-testing.",
    "",
    sprintf("Instruments: %d hard-deadline vs %d no-deadline (presumptive excluded).",
            n_hard, n_none),
    capture.output(print(as.data.frame(med), row.names = FALSE)),
    sprintf("Log-rank chi2 = %.1f, p = %.3f.",
            lr$chisq, pchisq(lr$chisq, 1, lower.tail = FALSE)),
    "",
    "Cox (counting process, cluster-robust by instrument; divergence as control):",
    capture.output(print(summary(m_e)$coefficients)),
    "",
    "KM figure: output/figures/fig_km_deadline_rt1.pdf"),
    OUT)
  cat(sprintf("Exploratory deadline test: %d hard vs %d none instruments; table + figure written.\n",
              n_hard, n_none))
}


# --- Veto-player exploratory, rewired to act_type (R9 addendum 13D) ----------
# Haftel-Thompson mechanism at the DYAD level: domestic ratification hurdles
# should bind for dyads whose deposit record is an instrument of ratification
# (act_type = ratification) and not for acceptance/notification-type acts --
# within-instrument variation (e.g. the Second Pilot: LAO acceptance vs
# IDN/PHL ratification) identifies this more cleanly than the clause-level
# consent_act scope condition, which stays as the fallback until the R10
# portal/CIL harvest fills act_type. polity2 (lagged) stands in for a
# dedicated veto-player measure; EXPLORATORY, not hypothesis-testing.
OUT_VP <- "output/tables/tab_exploratory_veto_consent.txt"
panel_c <- panel
if (!"act_type" %in% names(panel_c)) panel_c$act_type <- NA_character_
at_rows <- panel_c %>% filter(!is.na(act_type))
at_dyads <- at_rows %>% distinct(instrument_id, member, act_type, event)
act_ok <- nrow(at_dyads) >= 30 &&
  sum(at_dyads$act_type == "ratification") >= 10 &&
  sum(at_dyads$act_type != "ratification") >= 10
if (act_ok) {
  panel_a <- at_rows %>%
    mutate(hurdle = factor(if_else(act_type == "ratification",
                                   "ratification", "other_act"),
                           levels = c("ratification", "other_act")))
  m_vp <- coxph(Surv(t_start, t_stop, event_ivl) ~
                  polity2 * hurdle + zkofecgi_adopt,
                data = panel_a, cluster = instrument_id)
  writeLines(c(
    "Exploratory (addendum 13D): veto-player proxy x act_type",
    "Hurdle-binding test on the procedure ACTUALLY USED per deposit record:",
    "polity2 (rough veto-player stand-in; lagged) should dampen hazards for",
    "act_type = ratification dyads, not for acceptance/accession/notification.",
    "",
    capture.output(print(summary(m_vp)$coefficients))),
    OUT_VP)
  cat("Veto-proxy x act_type exploratory saved.\n")
} else if ("consent_act" %in% names(panel_c) &&
           n_distinct(na.omit(panel_c$consent_act)) > 1) {
  panel_c <- panel_c %>%
    mutate(consent_f = relevel(factor(consent_act), ref = "ratification"))
  m_vp <- coxph(Surv(t_start, t_stop, event_ivl) ~
                  polity2 * consent_f + zkofecgi_adopt,
                data = panel_c, cluster = instrument_id)
  writeLines(c(
    "Exploratory (addendum 9A fallback; addendum 13D rewires this to act_type",
    sprintf("once the R10 harvest supplies coverage -- currently %d act-typed dyad(s), staged from the pilots): veto-player proxy x consent_act",
            nrow(at_dyads)),
    "Hurdle-binding test: polity2 (rough veto-player stand-in; lagged) should",
    "dampen hazards under ratification-type consent, not under notification.",
    "EXPLORATORY -- consent type is drafted with the instrument.",
    "",
    if (nrow(at_dyads) > 0) c(
      "Staged act_type codings (addendum 13 Part E; dyad level):",
      capture.output(print(as.data.frame(
        at_dyads %>% count(instrument_id, act_type, event)), row.names = FALSE)),
      ""),
    capture.output(print(summary(m_vp)$coefficients))),
    OUT_VP)
  cat("Veto-proxy exploratory saved (consent_act fallback; act_type coverage pending R10).\n")
} else {
  writeLines(c("PARKED exploratory (addenda 9A/13D): veto-player proxy x consent/act type",
               "Neither act_type coverage (R10 harvest) nor consent_act coding available yet."),
             OUT_VP)
  cat("Veto exploratory: placeholder written.\n")
}
