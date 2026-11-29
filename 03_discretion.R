# =============================================================================
# 03_discretion.R
# H3: member-state discretion (delms) on the delegation-coded subsample
# (~35 instruments; 349 dyads pre-exclusion). delms main effect, plus
# exploratory delms x rat_type. Explicit subsample caveat in output notes.
# Output: output/tables/tab_cox_discretion.txt/.tex
# =============================================================================

suppressMessages({
  library(dplyr)
  library(survival)
})
source("_helpers.R")

panel <- load_main_panel() %>%
  filter(!is.na(delms)) %>%
  mutate(ln_gdppc = log(e_gdppc))

n_inst <- n_distinct(panel$instrument_id)
n_dyad <- nrow(distinct(panel, instrument_id, member))

fS <- function(f) update(f, Surv(t_start, t_stop, event_ivl) ~ .)
mA <- coxph(fS(event_ivl ~ delms + zkofecgi_adopt + rat_type_f),
            data = panel, cluster = instrument_id)
mB <- coxph(fS(event_ivl ~ delms + avzcomplex + zkofecgi_adopt + rat_type_f +
                 polity2 + ln_gdppc), data = panel, cluster = instrument_id)
mC <- coxph(fS(event_ivl ~ delms * rat_type_f + zkofecgi_adopt),
            data = panel, cluster = instrument_id)

term_labels <- c(
  delms = "Discretion share (delms)",
  avzcomplex = "Complexity (avzcomplex)",
  zkofecgi_adopt = "KOF econ. divergence (adoption yr)",
  "rat_type_funanimous" = "Unanimous rule",
  "rat_type_fsubset" = "Subset rule (k of n)",
  polity2 = "Polity2", ln_gdppc = "ln GDP per capita",
  "delms:rat_type_funanimous" = "Discretion x unanimous",
  "delms:rat_type_fsubset" = "Discretion x subset")
write_hr_table(
  list(mA, mB, mC), c("(A)", "(B)", "(C) expl."),
  "output/tables/tab_cox_discretion",
  "H3: discretion and ratification hazard (delegation-coded subsample)",
  notes = c(
    sprintf("SUBSAMPLE CAVEAT: delms/avzcomplex exist for %d instruments (%d dyads in the pivotal set) coded in the delegation dataset;", n_inst, n_dyad),
    "these instruments are not a random sample of the 120 -- results are conditional on selection into delegation coding.",
    "Column (C) is exploratory (delms x rat_type); cells are thin, read directionally only."),
  term_labels = term_labels)

cat(sprintf("Discretion table saved (%d instruments, %d dyads).\n", n_inst, n_dyad))
b <- cox_block(mA)
print(as.data.frame(b[b$term == "delms", ]), row.names = FALSE)
