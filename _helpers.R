# =============================================================================
# _helpers.R -- shared table/figure conventions for analysis scripts 01-04.
# stargazer/modelsummary are unavailable in this environment (CRAN blocked by
# network policy), so hazard-ratio tables are formatted here to the draft's
# conventions: HRs, clustered SEs, stars, N, events, log-likelihood, Wald.
# Each writer emits a plain-text table and a LaTeX version side by side.
# =============================================================================

# Outputs are written as UTF-8 whatever the session locale: the cloud
# container runs in the "C" locale, where write.csv() escapes every non-ASCII
# character as <U+XXXX>.
if (!isTRUE(l10n_info()[["UTF-8"]]))
  invisible(suppressWarnings(try(Sys.setlocale("LC_CTYPE", "C.UTF-8"), silent = TRUE)))

suppressMessages({
  library(survival)
  library(dplyr)
})

theme_paper <- function() {
  ggplot2::theme_bw(base_size = 11) +
    ggplot2::theme(
      panel.grid.minor = ggplot2::element_blank(),
      panel.grid.major = ggplot2::element_line(colour = "grey85", linewidth = 0.3),
      legend.position = "bottom",
      strip.background = ggplot2::element_rect(fill = "grey92", colour = "black")
    )
}

stars_for <- function(p) {
  dplyr::case_when(p < 0.01 ~ "***", p < 0.05 ~ "**", p < 0.10 ~ "*",
                   TRUE ~ "")
}

# Extract one coxph model into a coef block (HR, clustered/robust SE of log-HR)
cox_block <- function(m) {
  s <- summary(m)
  co <- s$coefficients
  se_col <- if ("robust se" %in% colnames(co)) "robust se" else "se(coef)"
  p_col  <- c(grep("^Pr", colnames(co), value = TRUE),
              intersect("p", colnames(co)))[1]
  frailty <- grepl("frailty", rownames(co))
  # coxpenal summaries truncate rownames; names(coef()) carries the full
  # term names for the non-frailty rows
  terms <- rownames(co)[!frailty]
  cf <- names(coef(m))
  if (!is.null(cf) && length(cf) == length(terms)) terms <- cf
  tibble(
    term = terms,
    hr   = exp(co[!frailty, "coef"]),
    se   = co[!frailty, se_col],
    p    = co[!frailty, p_col]
  ) %>% filter(is.finite(hr), se > 0)
}

cox_stats <- function(m) {
  s <- summary(m)
  grab <- function(expr) tryCatch({
    v <- expr
    if (is.null(v) || length(v) == 0) "--" else v
  }, error = function(e) "--")
  wald <- grab(sprintf("%.1f", s$waldtest[["test"]]))
  ll   <- grab(sprintf("%.1f", m$loglik[length(m$loglik)]))
  n    <- grab(format(m$n, big.mark = ","))
  nev  <- grab(format(m$nevent, big.mark = ","))
  c(N = n, Events = nev, `Log-likelihood` = ll, `Wald chi2` = wald)
}

# Write a multi-model HR table (text + LaTeX) with aligned rows.
write_hr_table <- function(models, labels, file_stub, title, notes = character(0),
                           term_labels = NULL) {
  blocks <- lapply(models, cox_block)
  terms <- unique(unlist(lapply(blocks, `[[`, "term")))
  fmt_cell <- function(b, tm) {
    r <- b[b$term == tm, ]
    if (nrow(r) == 0) return(c("", ""))
    c(sprintf("%.3f%s", r$hr, stars_for(r$p)), sprintf("(%.3f)", r$se))
  }
  pretty <- function(tm) {
    if (!is.null(term_labels) && tm %in% names(term_labels)) term_labels[[tm]] else tm
  }
  txt <- c(title, strrep("=", 78), paste0(format("", width = 34),
                                          paste(format(labels, width = 14), collapse = " ")))
  tex <- c("\\begin{table}[!htbp]\\centering",
           sprintf("\\caption{%s}", title),
           sprintf("\\begin{tabular}{l%s}", strrep("c", length(models))),
           "\\hline\\hline",
           paste0(" & ", paste(labels, collapse = " & "), " \\\\ \\hline"))
  for (tm in terms) {
    cells <- lapply(blocks, fmt_cell, tm = tm)
    txt <- c(txt,
             paste0(format(pretty(tm), width = 34),
                    paste(format(sapply(cells, `[`, 1), width = 14), collapse = " ")),
             paste0(format("", width = 34),
                    paste(format(sapply(cells, `[`, 2), width = 14), collapse = " ")))
    tex <- c(tex,
             paste0(gsub("_", "\\\\_", pretty(tm)), " & ",
                    paste(gsub("[*]", "$^{*}$", sapply(cells, `[`, 1)),
                          collapse = " & "), " \\\\"),
             paste0(" & ", paste(sapply(cells, `[`, 2), collapse = " & "), " \\\\"))
  }
  txt <- c(txt, strrep("-", 78))
  tex <- c(tex, "\\hline")
  stat_names <- c("N", "Events", "Log-likelihood", "Wald chi2")
  stats <- sapply(models, cox_stats)
  for (sn in stat_names) {
    txt <- c(txt, paste0(format(sn, width = 34),
                         paste(format(stats[sn, ], width = 14), collapse = " ")))
    tex <- c(tex, paste0(sn, " & ", paste(stats[sn, ], collapse = " & "), " \\\\"))
  }
  txt <- c(txt, strrep("=", 78),
           "Hazard ratios; SEs of log-hazard in parentheses (cluster-robust by instrument unless noted).",
           "* p<0.10, ** p<0.05, *** p<0.01.", notes)
  tex <- c(tex, "\\hline\\hline", "\\end{tabular}",
           "\\begin{minipage}{0.95\\linewidth}\\footnotesize",
           "Hazard ratios; SEs of log-hazard in parentheses (cluster-robust by instrument unless noted). $^{*}$p$<$0.10, $^{**}$p$<$0.05, $^{***}$p$<$0.01.",
           gsub("_", "\\\\_", notes), "\\end{minipage}", "\\end{table}")
  writeLines(txt, paste0(file_stub, ".txt"))
  writeLines(tex, paste0(file_stub, ".tex"))
  invisible(txt)
}

# Load main estimation sample. R6 excludes membership-accession dyads,
# EXCEPT on open-club rat_type 3/4 instruments, where joiner deposits are
# events in the risk set (the R6 inversion, R9 addendum 13C).
# R9 addendum 16B: `include_deferral_extension` (default FALSE, and FALSE in
# every headline model) brings the six auto_deferral instruments back as
# rat_type 4 / fixed_date_individual. The pipeline-level switch is the option
# asean.include_deferral_extension or the environment variable
# INCLUDE_DEFERRAL_EXTENSION=1; 04 passes TRUE explicitly for one robustness
# column.
deferral_extension_on <- function() {
  isTRUE(getOption("asean.include_deferral_extension")) ||
    identical(Sys.getenv("INCLUDE_DEFERRAL_EXTENSION"), "1")
}
load_main_panel <- function(include_deferral_extension = deferral_extension_on()) {
  p <- readRDS("data/panel_main.rds")
  if (!"accession_open" %in% names(p)) p$accession_open <- NA_character_
  if (!"deferral_ext" %in% names(p)) p$deferral_ext <- 0L
  if (!isTRUE(include_deferral_extension)) p <- p %>% filter(deferral_ext == 0)
  p %>% filter(accession == 0 |
                 (rat_type %in% 3:4 & accession_open %in% "open")) %>%
    mutate(rat_type_f = droplevels(rat_type_f))
}
# the full panel (accession dyads included), estimation sample only
load_full_panel <- function() {
  p <- readRDS("data/panel_main.rds")
  if (!"deferral_ext" %in% names(p)) p$deferral_ext <- 0L
  p %>% filter(deferral_ext == 0)
}
