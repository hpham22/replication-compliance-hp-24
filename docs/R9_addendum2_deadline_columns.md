# Addendum 2 to `data_repair_panel_construction_plan.md`, task R9 (HP, 2026-07-21) — verbatim

R9 addendum 2 — deadline columns restructured (supersedes the `d_deadline` HP-input entry in the temporal schema and amends addendum 1).
Template changes (instrument sheet of `hp_time_inputs_template.xlsx`):

* Remove `d_deadline` from the HP-input columns.
* Add `deadline_days` (integer; the period stipulated in the clause, e.g., 180) and `deadline_anchor` (categorical: `sign`, `adopt`, `other` — with `other` explained in a notes cell).
* `deadline_type` (`hard` / `presumptive` / `none`) retained as per addendum 1.

Derivation (in `00a_repair_ratification_data.R`):

* `d_deadline` moves to the derived class: `d_deadline = d_sign + deadline_days` where `deadline_anchor = sign`; `d_adopt + deadline_days` where `adopt`; manual review where `other`.
* Compute only after `d_sign` entries pass the R9 consistency validation, so corrections to signature dates propagate automatically.

Validation updates:

* `deadline_days` non-missing iff `deadline_type ∈ {hard, presumptive}`; `deadline_anchor` non-missing iff `deadline_days` non-missing.
* `deadline_type = hard` may co-occur with rat_type 1–3 (confirmed case: unanimous-activation instruments whose clause caps internal procedures at 180 days from signing — these also take `eif_lag_clause = 0` where no lag between final deposit and EIF is specified). Do not flag hard-deadline unanimous instruments as anomalies; only `presumptive` co-occurring with rat_type 1–3 goes to the review list, per addendum 1.

Downstream additions:

* `04_robustness.R` deadline-subset replication filters on `deadline_type == "hard"`, using derived `d_deadline` (unchanged from addendum 1).
* New exploratory check in `03_discretion.R` or a dedicated `05_exploratory.R`: within rat_type 1, compare ratification hazards of deadline-bearing (`deadline_type == "hard"`) vs non-deadline instruments — the deadline-as-pivotality-patch test. Report as exploratory, not hypothesis-testing.
