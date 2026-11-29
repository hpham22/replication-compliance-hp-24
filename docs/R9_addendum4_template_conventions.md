# Addendum 4 to `data_repair_panel_construction_plan.md`, task R9 (HP, 2026-07-22) — verbatim

R9 addendum 4 — template conventions: not-applicable blanks and verified-column pairs.
Blank-vs-zero rule:

* HP-input fields are filled only where the clause makes them meaningful; blank means not applicable, and is informative. No zeros as placeholders, no "N/A" strings (R would coerce the column to text).
* Zero is a substantive value: e.g., `eif_lag_clause = 0` for clauses where EIF occurs upon the final deposit or notification itself; `= 1` for "the day following"; `= 30` for the thirty-day family.
* New conditional validation: `eif_lag_clause` non-missing iff `eif_class ∈ {deposit_unanimous, deposit_subset, deposit_participating, deposit_individual}` (joins the existing conditionals: `k_required` non-missing iff rat_type 2; `deadline_days` non-missing iff `deadline_type ∈ {hard, presumptive}`).
* Template usability: add conditional formatting that greys out not-applicable cells per row once `eif_class` is chosen, so the sheet's visual state mirrors the validation logic.

Verified-column pairs:

* Add `d_eif_verified` (date) and `eif_verify_flag` (0/1) to the instruments sheet. Legacy `d_eif` is never overwritten by hand.
* Flag semantics: 1 means checked, not changed — when the legacy date is confirmed correct, set the flag and enter the same date in `d_eif_verified`, so "confirmed correct" is distinguishable from "never examined."
* Derivation in `00a`: `d_eif_final = coalesce(d_eif_verified, d_eif)`. All downstream computations, including `eif_lag_obs` and the R6 audit, switch to `d_eif_final`.
* Repair log: coverage line reporting counts of checked-changed / checked-confirmed / unchecked.
* Generalize the pattern to any future verified field; apply it immediately to member ratification dates when HP's Secretariat re-check returns (`d_rat_verified`, `rat_verify_flag`, `d_rat_final = coalesce(...)`), superseding direct correction of `d_rat` under R1/R5.
* Censoring discipline: verified columns record what is true in the world regardless of the cutoff; censoring is applied only in analysis scripts. Outcome updates (new ratifications, new EIFs) are applied in one uniform sweep to a single refreshed cutoff date for all instruments — never selectively for instruments known to have completed, which would build outcome-informed censoring into the data.
