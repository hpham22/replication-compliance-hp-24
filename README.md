# data-replication-hp-23
Replication Data for: State of Compliance in ASEAN

## RIO revision — data repair & panel construction pipeline

All analysis in R. Run scripts in order from the repository root:

| script | purpose | key outputs |
|---|---|---|
| `00a_repair_ratification_data.R` | Repair tasks R0–R9 (ID disambiguation, cutoff-filler cleanup, missing status/dates, accession flag, delms propagation, temporal schema, HP input template) | `data/ratification_repaired.rds/.csv`, `data/hp_time_inputs_template.xlsx`, `data/codebook.md`, `output/repair_log.txt` |
| `00c_merge_hp_inputs.R` | Run when the FILLED HP template returns: merge HP inputs, re-derive durations, run R9 consistency validation (safe on a blank template); 00b then picks up the final file automatically | `data/ratification_final.rds`, `output/hp_merge_log.txt` |
| `00b_construct_panel.R` | Counting-process member×instrument×year panel; lagged member-year covariates; adoption-year KOF divergence; mice MI (m=20, White–Royston) | `data/panel_main.rds`, `data/panel_mi.rds`, `data/dyads.rds`, `output/panel_log.txt` |
| `01_descriptives.R` | KM curves by activation rule; duration table rule×policy area; rat_type selection model; accession footnote; free-riding exhibit (post-EIF ratifiers under rat_type 2/3, R9 addendum 3) and `eif_class` scope table over the master corpus | `output/figures/fig_km_rat_type.pdf`, `fig_freeride_dotplot.pdf`, `output/tables/tab_*`, `output/descriptives_summary.txt`, `output/scope_table.txt` |
| `02_cox_main.R` | Models 1–4 (+frailty variant): preferences, rules, preferences×rules (H2), full controls; cluster-robust SEs by instrument; PH tests with ln(t) handling | `output/tables/tab_cox_main.*`, `tab_cox_zph.txt` |
| `03_discretion.R` | H3 delms models on the delegation-coded subsample | `output/tables/tab_cox_discretion.*` |
| `04_robustness.R` | R6/accession sensitivity, time-varying divergence, deadline subset (final rule: `deadline_type == "hard"` only per the R9 addenda, with a presumptive-instruments footnote table; legacy `no_dl` proxy until HP inputs arrive), MI vs listwise, discrete-time cross-check; k-share and signature-anchored variants activate once HP supplies them | `output/tables/tab_robustness*.txt`, `output/robustness_notes.txt` |
| `05_exploratory.R` | Deadline-as-pivotality-patch test (R9 addendum 2): within rat_type 1, hard-deadline vs no-deadline hazards; exploratory only; activates after 00c merges `deadline_type` | `output/tables/tab_exploratory_deadline_rt1.txt`, `output/figures/fig_km_deadline_rt1.pdf` |

`docs/case_illustrations.md` is the case-illustrations log (R9 addendum 8):
manuscript-side vignettes surfaced during the clause pass and repairs, kept
out of `eif_note` and commit messages. Any vignette-grade observation from
repair logs, review-list resolutions, or the clause pass gets an entry at
discovery time, tagged pending until dates are checked. No analysis script
depends on it.

`_helpers.R` holds shared table/figure conventions (stargazer/modelsummary
unavailable in the build environment; hazard-ratio tables are formatted there).

**Blocked on HP inputs** (see the BLOCKED section of `output/repair_log.txt`):
fill and return `data/hp_time_inputs_template.xlsx` — instrument names
(from HP's 2022–23-vintage records), signature-date exceptions, deadline
periods as `deadline_days` + `deadline_anchor` (`sign`/`adopt`/`other`) with
their `deadline_type` coding (`hard` / `presumptive` / `none`); the deadline
DATE is derived in code per addendum 2 (`docs/R9_addendum_deadline_type.md`,
`docs/R9_addendum2_deadline_columns.md`), EIF-lag clauses (blank-vs-zero
rule and verified-column pairs per addendum 4,
`docs/R9_addendum4_template_conventions.md`: legacy dates never overwritten;
`*_verified` + `*_flag` pairs with coalesced `*_final` working columns),
`eif_class` over the full master corpus and rat_type 4 recodes (individual
activation, addendum 5, `docs/R9_addendum5_rat_type4.md`; the fixed-date
variant via `eif_trigger` and the `consent_act` coding per addendum 9,
`docs/R9_addendum9_consent_act.md`),
k thresholds, EIF verification for flagged instruments, corrected
ratification dates for the anomalous dyads, adoption-date and polcat
disagreements between the primary file and `data/legal_instrument_data.xlsx`
(instrument master), `accession_open` for every rat_type 3/4 instrument (addendum 13A,
`docs/R9_addendum13_open_clubs.md`: open/closed/staged from the accession
article; open clubs put ALL members at risk with joiner deposits as events
— the R6 inversion — while closed clubs need named-party rosters; the
Second Pilot 32.2 was entered from Part E with IDN/PHL/LAO deposit dates
and its EIF pending CIL, and the dyad-level `act_type` harvest is an R10
item), instrument status and termination dates (addendum 12,
`docs/R9_addendum12_termination_censoring.md`: `inst_status` /
`d_terminated` — wholesale harvest from the agreements portal is the R10
scrape; HP overrides via the `term_verify_flag` pair; both pilots'
termination dates supplied by addendum 13 Part E — 2020-09-20 — with CIL
confirmation on the review list; unratified dyads on terminated
instruments are administratively censored at `d_terminated`, tallied as
"window closed" separately from cutoff-censored),
the lifecycle layer (addendum 14, `docs/R9_addendum14_lifecycle.md`:
`sunset_years` with derived `expired` status closing windows at
EIF + validity — TAGP candidate 47 seeds it, Art VIII.4 reading pending;
`not_yet_in_force` precedence forcing `d_eif_final = NA` — e-ASEAN
candidate 49 seeded, Flight Crew Licensing MRA ID wanted; presumptive ×
rat_type 4 legitimized — Tourism MRA candidate 52.10 seeded, Art 9.2
pending; optional `deadline_modality` and `parent_club_auth` tags),
the crosswalk-and-verification layer (addendum 15,
`docs/R9_addendum15_crosswalk.md`: `portal_id` with anchor-bounded
extrapolation into `portal_id_proposed` for R10; the `polcat` verified
pair with the 65/16 retrofits and the legacy-20 sweep against
`docs/coding_memo.md`; the one-directional 14-day boundary tolerance on
thirty-day clauses; `pre_accession` and the accession-package deposits
entered through the anomalous-dyads channel — 67's EIF/PHL contradiction
is the standing verified-columns example, Secretariat tiebreaker at R10),
and the refreshed censoring cutoff. **Template
continuity (addendum 10B,** `docs/R9_addendum10_late_lag_template_continuity.md`**):**
the repo's template copy is authoritative and is only ever modified in
place (snapshots in `data/template_snapshots/`, cell-level diff guard;
`code_baseline.xlsx` lets `00c` distinguish HP work from code prefills) —
never regenerated. The master resolves the R4 polcat fills, confirms document
types (`type`: 1 = Agreement, 2 = Protocol, 3 = other), and independently
confirms the truncated-ID relabels (61.10, 61.20, 52.10).

Dependencies: R ≥ 4.3 with readxl, openxlsx, dplyr, tidyr, purrr, lubridate,
ggplot2, survival, mice, nnet, broom (installed via apt `r-cran-*` packages or
`pak::pak()` where CRAN is reachable).
