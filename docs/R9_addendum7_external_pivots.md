# Addendum 7 to `data_repair_panel_construction_plan.md`, task R9 (HP, 2026-07-22) — verbatim

**R9 addendum 7 — externally-pivotal instruments.**

Template changes (instruments sheet):
- Add `external_pivots` (0/1, HP input): 1 where the activating pool defined by the EIF clause includes states outside the dyad universe (non-ASEAN parties, e.g., protocols activating on "the last instrument of ratification of the High Contracting Parties" where the HCP roster exceeds ASEAN membership). Explicit 0/1 for all in-sample instruments per the blank-vs-zero convention.
- Add `n_external` (integer, HP input, conditional): count of non-ASEAN states in the activating pool; non-missing iff `external_pivots = 1`.

Semantics and derivation:
- Where `external_pivots = 1`, `activating_set_n` = full pool including external states; derived `asean_share = (activating_set_n − n_external) / activating_set_n`.
- Known cases from the TAC protocol texts: instrument 14.1 (1987) pool = 6, all ASEAN → `external_pivots = 0`; 14.2 (1998) pool = 11 (10 + PNG) → `external_pivots = 1`, `n_external = 1`; 14.3 (2010) pool ≈ 27–28 → `external_pivots = 1`, `n_external` pending HP verification from the signature block (note the Canada/Turkey same-day-accession edge case; resolve from the block, `eif_note` the decision).

Validation updates:
- `external_pivots = 1` instruments are **exempt** from the `eif_lag_obs` vs `eif_lag_clause` cross-check and from the addendum 3 collective-lag assertions: the activating deposit may belong to a non-ASEAN state generating no dyad, so an apparent post-last-ASEAN-deposit gap is correct data, not a discrepancy. Report the ASEAN-side gap informationally in the repair log instead.
- Non-party dyad check extends: for pool-defined instruments, ASEAN members outside the pool at signature (e.g., CLMV for instrument 14.1 — later TAC accedents join the treaty as amended and never deposit for the protocol) must not generate dyads; existing rows → review list as phantom entries. Run this check on 14.1 immediately.

Downstream:
- `04_robustness.R`: new specification excluding `external_pivots = 1` instruments — the mutual-pivotality environment the theory models is diluted by actors outside the dyad universe; report H2 stability to their exclusion.
- `output/scope_table.txt`: add an `external_pivots` count line.

## Implementation note (this repo)
The instrument IDs 14.1/14.2/14.3 cited in the addendum do not exist in either data file (the master's "14" is a 1967 Declaration). The described instruments — TAC First/Second/Third Protocols, adopted 1987-12-15, 1998-07-25, 2010-07-23 — are **12.1, 12.2, 12.3** in this dataset's ID vintage (12 = the TAC itself, Treaty, 1976-02-24; the family's polcat was master-filled as CAP 20 and doc types are Protocol). All addendum-7 handling is implemented against 12.1/12.2/12.3, flagged for HP confirmation of the mapping.
