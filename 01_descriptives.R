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
main  <- dyads %>% filter(accession == 0)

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
