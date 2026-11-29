# Addendum 3 to `data_repair_panel_construction_plan.md`, task R9 (HP, 2026-07-21) — verbatim

**R9 addendum 3 — rolling-EIF handling and `eif_class` annotation.**

*Part A — rolling-EIF derivations for subset rules (amends the `eif_lag_obs` derivation; adds one derived column; no new HP inputs).*

Derivation changes (in `00a_repair_ratification_data.R`):
- `eif_lag_obs` is computed against the *activating deposit only*: for rat_type 1, `d_eif` minus the last pivotal-set deposit; for rat_type 2, `d_eif` minus the kth deposit (`k_required`-th earliest `d_rat` among the pivotal set). Post-EIF deposits under rat_type 2 and 3 enter into force for that member immediately upon deposit with zero lag by clause design — they are **not** lag discrepancies and must not be sent to the R6 review list.
- New derived column `d_eif_state` (dyad level): the date the instrument enters into force for that member — collective `d_eif` for members whose `d_rat ≤ d_eif` (including deposits in the window between the kth instrument and collective EIF, which bind on the collective date), and `d_rat` for members depositing after collective EIF. For rat_type 1 on the pivotal set, `d_eif_state = d_eif` for all members by construction — assert as a validation check. `d_eif_state` is documentation and descriptives only; never a DV anchor (same mechanical-entanglement problem as `legacy_n_months`).

Validation:
- rat_type 1 (pivotal set): `d_eif_state == d_eif` for all rows; violations → R6 review list.
- rat_type 2: exactly `k_required` deposits at or before `d_eif − eif_lag_clause` days (± tolerance 7 days for deposit-date recording); more or fewer → review list with counts.

*Part B — `eif_class` annotation on the instrument master (extends the schema to the full 244-instrument corpus; one new HP-input column pair).*

Template changes:
- Add a third sheet to `hp_time_inputs_template.xlsx` covering all 244 instruments from `legal_instrument_data.xlsx` (instrument ID, title/type, adoption year pre-populated), with two HP-input columns:
  - `eif_class` (categorical, dropdown via data validation): `deposit_unanimous`, `deposit_subset`, `deposit_participating`, `auto_lapse` (lapse-of-time EIF, with or without a ratification undertaking), `auto_deferral` (lapse-of-time EIF with individual deferred commencement upon late notification), `designated_state` (EIF upon act of a single named party, e.g., Host Country notification to the Secretary-General), `none_stated` (no EIF clause identified).
  - `eif_note` (free text, optional): clause oddities that resist the categories.
- The 118 in-sample instruments may be pre-filled by mapping rat_type 1/2/3 → the three `deposit_*` values; HP confirms rather than re-enters.

Validation (after template return):
- Every instrument in `asean_rati_factors_tbfixed.xlsx` must carry `eif_class ∈ {deposit_unanimous, deposit_subset, deposit_participating}` consistent with its rat_type; mismatches → review list (supersedes manual cross-checking of sample membership).
- No instrument outside the ratification sample may carry a `deposit_*` class; violations → review list (candidate omissions from the sample, not errors to auto-fix).
- `eif_class` non-missing for all 244; `none_stated` entries listed for HP double-check.

*Downstream additions (both parts):*
- `01_descriptives.R`, free-riding exhibit: per instrument under rat_type 2 and 3, the count and share of pivotal-set members with `d_rat > d_eif` (post-activation ratifiers), summarized by rule and plotted as a grayscale dot plot ordered by share; companion statistic in text output — mean and median months between collective `d_eif` and post-EIF deposits, by rule. The rat_type 1 column is structurally zero and shown as such for contrast. Headline share written to `output/descriptives_summary.txt` for the manuscript's theory section.
- `01_descriptives.R`, scope table: `output/scope_table.txt` tabulating the 244 instruments by `eif_class` (count and share) — the scope-statement footnote decomposition (118 ratification-mandating vs excluded classes) — plus a secondary tabulation of `eif_class` by CAP major topic for the instrument-typology discussion.
