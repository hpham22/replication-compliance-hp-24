# Addendum 9 to `data_repair_panel_construction_plan.md`, task R9 (HP, 2026-07-23) — verbatim

R9 addendum 9 — consent-act coding and the fixed-date variant of rat_type 4.
Part A — `consent_act` (new HP-input column, instruments sheet).

* Add `consent_act` (dropdown): `ratification` (ratification/approval/acceptance instruments), `notification` (notification of completed internal procedures, no ratification instrument), `mixed` (clause permits either, e.g., "have notified or, where necessary, deposited instruments of ratification"). Coded from the same EIF/ratification sentence as the rest of the schema; explicit value for all in-sample instruments per the blank-vs-zero convention.
* R10 ingestion rule: date-matching must accept either record type — instruments of ratification/approval/acceptance and notifications of fulfilment — when hunting deposit dates. `d_rat` semantics generalize to "date of the consent act the clause requires." Flag in the mismatch report any instrument whose `consent_act` says notification but whose scraped record shows a ratification instrument, or vice versa (possible source-side mislabeling, informational only).
* Model side: `consent_act` enters `02_cox_main.R` as an instrument-level control (notification-type consent plausibly accelerates timing through executive-only completion, independent of activation incentives — a confound for H2 if it clusters by rule or era). Add to `01_descriptives.R` a cross-tabulation of `consent_act` × rat_type × decade to check for that clustering.
* Exploratory (parked in `05_exploratory.R`, not hypothesis-testing): veto-player proxy × `consent_act` interaction — domestic ratification hurdles should bind under ratification-type consent and not under notification-type (Haftel–Thompson mechanism, scope-conditioned).

Part B — fixed-date variant of rat_type 4.

* New instrument-level field `eif_trigger` (dropdown, applies to rat_type 4 only for now): `deposit_individual` (EIF for each state on its own deposit; the existing class) vs `fixed_date_individual` (EIF on a clause-specified calendar date for states that have deposited by then; on deposit thereafter; explicit inter se scope). Blank for rat_type 1–3.
* For `fixed_date_individual`: `d_eif` = the clause-fixed date, recorded with `eif_note` marking it clause-fixed rather than first-deposit-derived; `eif_lag_clause` blank and exempt from lag validation like the rest of rat_type 4; `deadline_type = none` — the date is a commencement floor with self-borne cost only, not a ratification obligation (do not code `deadline_days` off it).
* Derivation: `d_eif_state = max(d_rat, d_eif)` for this variant (vs `d_rat` for `deposit_individual`). Validator: no dyad bound before the floor date; dyads with `d_rat` ≤ floor form the launch cohort, reported per instrument in the repair log.
* Descriptive addition: for `fixed_date_individual` instruments, `01_descriptives.R` reports the launch-cohort size and a deposit-timing histogram around the floor date (coordination-focal-point check: expect pre-date clustering among willing states). Feeds `docs/case_illustrations.md` if the clustering materializes.
