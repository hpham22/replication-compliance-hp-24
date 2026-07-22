# Addendum 6 to `data_repair_panel_construction_plan.md`, task R9 (HP, 2026-07-22) — verbatim

R9 addendum 6 — signatory-denominator handling.
Template changes (instruments sheet):

* Add `n_signatories` (integer, HP input): count of states in the signature block of the instrument text.
* Applies to all in-sample instruments where feasible, but mandatory for instruments whose EIF clause defines the activating set by signature ("all signatory governments/States", "the signatory States that have deposited...") rather than by membership.

Classification rule:

* Signatory-unanimous clauses ("EIF upon deposit by all signatory governments"): rat_type 1 iff `n_signatories == members_at_adoption`; rat_type 3 otherwise (unanimity within the participating club). `eif_lag_clause` per clause text as usual (0 for "upon deposit").
* The pre-existing rat_type 2 definition is unaffected: subset thresholds ("at least six signatory States") remain rat_type 2 regardless of `n_signatories`, but `k_share` should be computed against `n_signatories` rather than `members_at_adoption` where the clause counts signatories.

Validation updates:

* `n_signatories ≤ members_at_adoption`; violations → review list.
* For signatory-defined clauses: the pivotal set for `eif_lag_obs`, the R6 audit, and `d_eif_state` derivations is the signatory list, not the membership roll. A member with no signature and no accession record should generate no dyad; existing dyads for non-signatories → review list (candidate accession cases or data errors).
* Where `n_signatories < members_at_adoption` and rat_type resolves to 3, dyads for non-signatory members carry the existing non-participant handling.
