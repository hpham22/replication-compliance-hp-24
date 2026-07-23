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


# --- PARKED exploratory (R9 addendum 9A): veto-player proxy x consent_act ---
# Haftel-Thompson mechanism, scope-conditioned: domestic ratification hurdles
# should bind under ratification-type consent and not under notification-type.
# polity2 (lagged) stands in for a dedicated veto-player measure until one is
# merged; EXPLORATORY, not hypothesis-testing.
panel_c <- panel
if ("consent_act" %in% names(panel_c) &&
    n_distinct(na.omit(panel_c$consent_act)) > 1) {
  panel_c <- panel_c %>%
    mutate(consent_f = relevel(factor(consent_act), ref = "ratification"))
  m_vp <- coxph(Surv(t_start, t_stop, event_ivl) ~
                  polity2 * consent_f + zkofecgi_adopt,
                data = panel_c, cluster = instrument_id)
  writeLines(c(
    "PARKED exploratory (addendum 9A): veto-player proxy x consent_act",
    "Hurdle-binding test: polity2 (rough veto-player stand-in; lagged) should",
    "dampen hazards under ratification-type consent, not under notification.",
    "EXPLORATORY -- consent type is drafted with the instrument.",
    "",
    capture.output(print(summary(m_vp)$coefficients))),
    "output/tables/tab_exploratory_veto_consent.txt")
  cat("Veto-proxy x consent_act exploratory saved.\n")
} else {
  writeLines(c("PARKED exploratory (addendum 9A): veto-player proxy x consent_act",
               "consent_act not yet coded by HP (template pending); activates after 00c merges it."),
             "output/tables/tab_exploratory_veto_consent.txt")
  cat("Veto-consent exploratory: placeholder written.\n")
}
