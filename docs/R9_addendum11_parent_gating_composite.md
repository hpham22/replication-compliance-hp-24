# Addendum 11 to `data_repair_panel_construction_plan.md`, task R9 (HP, 2026-07-23) — verbatim

R9 addendum 11 — parent-conditioned eligibility, composite thresholds, and the MAAS family.
Part A — `parent_instrument` linkage and conditional risk entry.

* Add `parent_instrument` (instrument ID, HP input) to the instruments sheet: the parent whose ratification is a precondition for consenting to this instrument, where the clause says so (e.g., "subject to ratification by the Contracting Parties who have ratified the Agreement"). Blank where no precondition exists — mere family membership (a protocol amending or implementing a parent, open to all members) does not fill this column; only clause-stated eligibility gating does.
* Panel-construction rule (`00b`): for dyads on instruments with `parent_instrument` non-missing, the risk interval opens at max(instrument adoption date, that member's parent-ratification date), not at adoption. Members that never ratified the parent are structurally ineligible: no risk interval, excluded from the risk set entirely, tallied separately from censored dyads (`ineligible = 1`), and reported as such in the descriptives — they are not laggards and must not enter the hazard as censored-at-cutoff.
* Validation: `parent_instrument` must reference an in-corpus ID; a member's consent date on a gated instrument must be ≥ its parent-ratification date (violations → review list); parent must not be gated on its own descendant (cycle check).
* This column supersedes ID-prefix inference (R8) for parent-child structure: fractional IDs remain labels; the linkage column is the authoritative dependency graph.

Part B — `threshold_composite` flag.

* Add `threshold_composite` (0/1, HP input) to the instruments sheet: 1 where the activation threshold includes a distribution requirement beyond a count (e.g., "third instrument... from at least two different ASEAN Sub-regions"). Companion free-text `threshold_composite_note` stating the requirement.
* Where 1: exempt from the automatic kth-earliest-deposit `eif_lag_obs` derivation and its validation — the activating deposit is composition-dependent, so `d_eif` is verified manually against the deposit sequence plus the relevant grouping (for MAAS P3/P4: the sub-region mapping — BIMP, CLMV+T groupings per the MAAS annexes; record the mapping used in the note). `k_required` still filled with the count component.
* Validator (informational): recompute the activating deposit under the composite rule where the grouping is machine-readable; compare to `d_eif`; discrepancies → review list.

Part C — MAAS family entries (adopted together; IDs per HP's file).

* Parent (MAAS): rat_type 2, k=3, `eif_lag_clause` 0, inter se, `eif_lag_late` blank (silent), `consent_act` ratification.
* P1, P2: rat_type 4, `eif_trigger = deposit_individual`, `parent_instrument` = MAAS ID, no threshold fields, inter se; note: eligibility gated on parent ratification.
* P3, P4: rat_type 2, k=3, `threshold_composite` = 1 (≥2 sub-regions), `eif_lag_clause` 0, inter se, `eif_lag_late` blank; `parent_instrument` = MAAS ID only if the full texts contain P1/P2-style eligibility language (the excerpts shown don't — verify before filling; if absent, leave blank and note family membership only).
* P5, P6: rat_type 2, k=3, `eif_lag_clause` 0, inter se, `eif_lag_late` blank; same parent-linkage verification caveat as P3/P4.
* Case-illustrations entry (append to `docs/case_illustrations.md`): "MAAS family: one signing day, three activation designs" — individual activation for intra-sub-region rights (no coordination needed), composite threshold for inter-sub-region rights (the rule encodes the geography that makes the good valuable), plain k=3 for capital-city and parent instruments (mass without composition). Activation design tracks the network structure of the traffic rights within a single family — the strongest rules-are-chosen exhibit in the corpus, surpassing the Bali contrast. Slot: theory (selection discussion) and the selection-model interpretation. Pending: adoption date and IDs from HP's file; P3/P4 EIF verification under the composite rule; confirmation of eligibility language in P3–P6 full texts.

## Implementation note (this repo)
The MAAS family is the **30-family** in this ID vintage: 30 (Agreement) + 30.1–30.6 (Protocols), all adopted 2009-05-20 (Manila, matching the MAAS signing), polcat 10 (transportation). Prefills are applied on the ordering assumption 30.x = Protocol x, flagged in the notes cells for HP confirmation against their file.
