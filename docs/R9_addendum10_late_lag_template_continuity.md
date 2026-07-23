# Addendum 10 to `data_repair_panel_construction_plan.md`, task R9 (HP, 2026-07-23) — verbatim

R9 addendum 10 — late-ratifier lag column and template continuity.
Part A — `eif_lag_late` (new column, instruments sheet).

* Add `eif_lag_late` (integer, HP input, conditional): days between a post-threshold deposit and entry into force for that depositor, where the clause specifies it. Applies to rat_type 2 and 3 only; blank for rat_type 1 and 4 and wherever the clause is silent (blank = unspecified, per the blank-vs-zero convention — 0 is the substantive value for clauses specifying immediate effect on deposit).
* Known settings in the corpus so far: immediate (counter-terrorism convention family — enter 0); unspecified (the earlier k = 2 and k = 3 instruments — leave blank); 30 days (the new k = 2 clause: each late ratifier's EIF = own deposit + 30).
* Derivation change: `d_eif_state` for post-collective-EIF depositors = `d_rat + eif_lag_late` where non-missing; = `d_rat` where blank, marked convention-based (new flag `eif_state_basis ∈ {clause, convention}` on the derived output, not the template). Re-derive the two silent-clause instruments so their existing values carry `convention` rather than passing as clause-based — relevant wherever the free-riding exhibit's post-EIF timing statistics are quoted.
* Validation: `eif_lag_late` non-missing only where rat_type ∈ {2, 3}; violations → review list. No effect on `eif_lag_obs`, which anchors on the activating (kth) deposit per addendum 3.

Part B — template continuity.

* The authoritative template is now the copy in the repo, uploaded by HP with fills to date. All addendum-10 changes (and any future template modifications) are applied in place to that file: add columns, dropdowns, and conditional formatting without regenerating the workbook or touching existing filled cells. Never emit a fresh template that would require re-entry.
* Guard: before modifying, snapshot the current file to `data/template_snapshots/` with a timestamp; after modifying, run a cell-level diff confirming zero changes to previously filled HP-input values, and report the diff summary in the repair log. A modification that would alter any filled cell hard-fails instead.
* Same continuity rule applies retroactively: if any earlier addendum's mechanics were implemented against a generated template rather than HP's filled copy, reconcile toward HP's copy as the source of truth.

## Implementation note (this repo)
No HP-uploaded template exists on the remote as of 2026-07-23 (origin/main is unchanged since the master-file upload); the branch's current template copy — code-generated with prefills to date — is adopted as the authoritative baseline. Retroactive reconciliation is therefore a no-op. The continuity work ALSO fixed a latent governance bug it exposed: since the addendum-7 prefills, `00c`'s "any filled cell" blank-detection counted code prefills as HP work, so repo runs wrote (and committed) a premature `data/ratification_final.*` that `00b` then auto-preferred. Contentwise identical to the repaired data (no dates/status differ), but wrong by design. Fixed by the Part B baseline: HP work is now detected as divergence from the code-emitted baseline snapshot (`data/template_snapshots/code_baseline.xlsx`), premature final files are removed, and `00c` deletes stale final files whenever it decides not to write.
