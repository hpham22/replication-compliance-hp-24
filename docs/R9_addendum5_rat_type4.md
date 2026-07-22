# Addendum 5 to `data_repair_panel_construction_plan.md`, task R9 (HP, 2026-07-22) — verbatim

R9 addendum 5 — rat_type 4 (individual activation).
Taxonomy changes:

* `rat_type` gains value 4: entry into force for each state individually upon deposit of its own instrument; no collective trigger, no state pivotal toward any other.
* `eif_class` (master sheet) gains value `deposit_individual`; the dropdown and the pre-fill mapping update accordingly (rat_type 4 ↔ `deposit_individual`).
* Instruments sheet: affected instruments recoded to rat_type 4 by HP during the clause pass; `eif_note` convention for the class: "individual EIF; d_eif = first deposit date."

Validation updates:

* Mapping rule extends: every in-sample instrument must satisfy rat_type 1↔`deposit_unanimous`, 2↔`deposit_subset`, 3↔`deposit_participating`, 4↔`deposit_individual`; mismatches → review list.
* rat_type 4 conditionals: `k_required` blank; `eif_lag_clause = 0` (per-state semantics); exempt from the addendum 3 collective-lag validation (`eif_lag_obs` is undefined — no activating deposit exists); instead assert `d_eif_state == d_rat` for all rows of the instrument, violations → review list.
* `d_eif` for rat_type 4 recorded as the first deposit date (documentation only); excluded from any EIF-based tabulation that assumes collective activation.

Modeling and downstream:

* rat_type enters models as a four-level factor; keep rat_type 4 (or 3) as reference so the unanimity coefficient reads as the flattening against the least-interdependent baseline — final reference choice made at model stage.
* Robustness spec in `04_robustness.R`: pool rat_type 3 and 4; report whether H2 estimates are stable to pooling.
* Free-riding exhibit in `01_descriptives.R`: rat_type 4 shown as a separate column; the post-collective-EIF share is undefined for this class, so display the per-state immediacy fact instead (all deposits self-activating).
* R6 interaction: accession deposits under rat_type 4 are behaviorally identical to ratifications (nobody is pivotal); still flagged per R6 for consistency, but add a robustness spec retaining them for rat_type 4 instruments only.
* `output/scope_table.txt` picks up the new class automatically via the tabulation.
