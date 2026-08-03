# =============================================================================
# 02_cox_main.R
# Main time-varying Cox models on the counting-process panel (pivotal set).
#   Model 1: preferences only (draft continuity)
#   Model 2: + rat_type dummies (participating-only reference)
#   Model 3: + preferences x rat_type (H2 headline)
#   Model 4: + full controls (capacity, democracy, W4, GDP pc, trade
#            openness) + polcat and decade FE
#   Model 4f: Model 4 with shared frailty by member (gamma), reported
#            alongside (coxph cannot combine frailty with cluster-robust SEs)
# Cluster-robust SEs by instrument in Models 1-4. Grambsch-Therneau tests;
# ln(t) interaction added where the preferences term violates PH (the panel
# is episode-split by year, so x * ln(t_stop) is the draft's handling).
# Outputs: output/tables/tab_cox_main.txt/.tex, output/tables/tab_cox_zph.txt
# =============================================================================

suppressMessages({
  library(dplyr)
  library(survival)
})
source("_helpers.R")

panel <- load_main_panel() %>%
  mutate(ln_gdppc = log(e_gdppc),
         # coarse CAP groups (as in 01) so FE cells stay populated once
         # listwise deletion (WGI >= 1996 etc.) trims the sample
         polcat_f = factor(case_when(polcat == 15 ~ "commerce_finance",
                                     polcat == 10 ~ "transport",
                                     polcat == 20 ~ "gov_ops",
                                     is.na(polcat) ~ "missing",
                                     TRUE ~ "other")))

S <- Surv(panel$t_start, panel$t_stop, panel$event_ivl)

f1 <- event_ivl ~ zkofecgi_adopt
f2 <- update(f1, . ~ . + rat_type_f)
f3 <- update(f2, . ~ . + zkofecgi_adopt:rat_type_f)
f4 <- update(f3, . ~ . + ge_wgi + polity2 + W4 + ln_gdppc + trade_open +
               polcat_f + decade)
# addendum 9A: consent_act as an instrument-level control once HP codes it
# (notification-type consent plausibly accelerates timing through
# executive-only completion -- an H2 confound if it clusters by rule or era)
consent_avail <- "consent_act" %in% names(panel) &&
  n_distinct(na.omit(panel$consent_act)) > 1
if (consent_avail) {
  panel <- panel %>% mutate(consent_f = relevel(factor(consent_act),
                                                ref = "ratification"))
  f4 <- update(f4, . ~ . + consent_f)
}
surv_lhs <- function(f) update(f, Surv(t_start, t_stop, event_ivl) ~ .)

# complete-case frame for Model 4 with unsupported factor levels dropped,
# so no NA coefficients appear
vars4 <- c("t_start", "t_stop", "event_ivl", "zkofecgi_adopt", "rat_type_f",
           "ge_wgi", "polity2", "W4", "ln_gdppc", "trade_open", "polcat_f",
           "decade", "member", "instrument_id",
           if (consent_avail) "consent_f")
panel4 <- panel %>% select(all_of(vars4)) %>% na.omit() %>% droplevels()

m1 <- coxph(surv_lhs(f1), data = panel, cluster = instrument_id)
m2 <- coxph(surv_lhs(f2), data = panel, cluster = instrument_id)
m3 <- coxph(surv_lhs(f3), data = panel, cluster = instrument_id)
m4 <- coxph(surv_lhs(f4), data = panel4, cluster = instrument_id)

# --- Grambsch-Therneau proportional-hazards tests --------------------------
zph3 <- cox.zph(coxph(surv_lhs(f3), data = panel))
zph4 <- cox.zph(coxph(surv_lhs(f4), data = panel4))
zph_out <- c("Grambsch-Therneau PH tests (on unclustered refits)",
             "", "Model 3:", capture.output(print(zph3$table)),
             "", "Model 4:", capture.output(print(zph4$table)))
pref_viol <- zph4$table["zkofecgi_adopt", "p"] < 0.05
f4_final <- f4
if (pref_viol) {
  panel4$ln_t <- log(panel4$t_stop)
  f4_final <- update(f4, . ~ . + zkofecgi_adopt:ln_t)
  m4 <- coxph(surv_lhs(f4_final), data = panel4, cluster = instrument_id)
  zph_out <- c(zph_out, "",
               "zkofecgi_adopt violates PH (p < 0.05): Model 4 re-estimated with zkofecgi_adopt x ln(t) (draft's handling; panel is episode-split). Its main effect then reads at ln(t) = 0, i.e. one month after adoption.")
} else {
  zph_out <- c(zph_out, "",
               "Preferences term does not violate PH at 5%; no ln(t) interaction added.")
}
writeLines(zph_out, "output/tables/tab_cox_zph.txt")

# frailty spec mirrors the final Model 4 formula for comparability.
# frailty.brent can fail on a flat profile likelihood ("Ties for max(y)");
# the frailty variant is then dropped from the table with a note rather
# than crashing the script.
m4f <- tryCatch(
  coxph(update(surv_lhs(f4_final),
               . ~ . + frailty(member, distribution = "gamma")),
        data = panel4),
  error = function(e) {
    cat(sprintf("NOTE: gamma-frailty variant failed to converge (%s); column omitted.\n",
                conditionMessage(e)))
    NULL
  })

term_labels <- c(
  zkofecgi_adopt = "KOF econ. divergence (adoption yr)",
  "rat_type_funanimous" = "Unanimous rule",
  "rat_type_fsubset" = "Subset rule (k of n)",
  "zkofecgi_adopt:rat_type_funanimous" = "Divergence x unanimous",
  "zkofecgi_adopt:rat_type_fsubset" = "Divergence x subset",
  consent_fnotification = "Consent by notification",
  consent_fmixed = "Consent mixed (either)",
  ge_wgi = "Govt effectiveness (WGI)",
  polity2 = "Polity2", W4 = "Winning coalition (W4)",
  ln_gdppc = "ln GDP per capita", trade_open = "Trade openness",
  "zkofecgi_adopt:ln_t" = "Divergence x ln(t)")
main_models <- list(m1, m2, m3, m4)
main_labels <- c("(1)", "(2)", "(3) H2", "(4)")
if (!is.null(m4f)) { main_models <- c(main_models, list(m4f)); main_labels <- c(main_labels, "(4f) frailty") }
write_hr_table(
  main_models, main_labels,
  "output/tables/tab_cox_main",
  "Time-varying Cox models of ratification hazard (pivotal set)",
  notes = c(
    "Counting-process panel, yearly episodes; covariates lagged one year.",
    "Reference activation rule: participating-only, so unanimity coefficients read as the flattening (H2).",
    if (!is.null(m4f)) "Models 1-4: cluster-robust SEs by instrument. Model 4f: gamma shared frailty by member, model-based SEs."
    else "Models 1-4: cluster-robust SEs by instrument. The gamma-frailty variant failed to converge on this sample and is omitted.",
    "Models 4/4f include polcat and decade FE (coefficients suppressed in text table; full dump below).",
    if (consent_avail) "Models 4/4f control for consent_act (addendum 9A; reference: ratification-type consent)." else "consent_act control (addendum 9A) enters Models 4/4f once HP codes it; not yet available.",
    "Estimation sample excludes accession dyads (R6) -- except open-club joiner dyads on rat_type 3/4 instruments, which are events per the R6 inversion (addendum 13C) -- plus flag_r5 rows and rows missing merged covariates (listwise); MI comparison in 04_robustness.",
    "Reference-category note (addendum 13C): rat_type 3 remains the thinnest category even after the open-club re-baselining; if its event count stays low as HP inputs arrive, prefer the pooled participating+individual reference (04's pooled-rt3+4 column) for the headline read."),
  term_labels = term_labels)

# full coefficient dump for the appendix
writeLines(c("Full Model 4 summary (incl. polcat/decade FE):", "",
             capture.output(print(summary(m4))),
             "",
             if (!is.null(m4f)) c("Full Model 4f (frailty) summary:", "",
                                  capture.output(print(summary(m4f))))
             else "Gamma-frailty variant failed to converge on this sample; omitted."),
           "output/tables/tab_cox_main_full.txt")

cat("Cox main table saved. Headline (Model 3) interaction terms:\n")
b <- cox_block(m3)
print(as.data.frame(b[grep(":", b$term), ]), row.names = FALSE)
cat(sprintf("PH violation on preferences term (Model 4): %s\n",
            ifelse(pref_viol, "YES -> ln(t) interaction added", "no")))
