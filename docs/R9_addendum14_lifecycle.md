# R9 addendum 14 — lifecycle layer completion and parked descriptives items

Recorded verbatim from HP's instruction (2026-08-04). Series order: base
task, addenda 1–2, 3 consolidated, 4–13, 14 (this). This addendum clears
the parked ledger (items 1–4) plus the validator amendment.

---

R9 addendum 14 — lifecycle layer completion and parked descriptives items.
Part A — sunset clauses (from TAGP MoU 2002, Art VIII.4).

* Add `sunset_years` (integer, HP input, instruments sheet): validity period where the text stipulates one; blank = indefinite.
* `inst_status` gains value `expired`. Derivation: where `sunset_years` non-missing and no extension or early-termination is documented, `d_terminated = d_eif_final + sunset_years` and `inst_status = expired`; a documented extension overrides (extension date and source in `eif_note`), early termination overrides per addendum 12.
* Review hook: every `sunset_years` instrument gets an extension-verification review row (AMEM/sectoral-body records are the likely sources; TAGP is the seed case — EIF from CIL, extension status pending).
* Censoring: `expired` behaves as `terminated` in `00b` (window closes at derived `d_terminated`).

Part B — not_yet_in_force status precedence (from e-ASEAN 2000).

* Add `inst_status_source` (free text/URL, instruments sheet) recording the basis for any status entry, generalizing addendum 12's scrape tag to HP-entered statuses.
* Precedence rule in `00a`: where `inst_status = not_yet_in_force`, force `d_eif_final = NA` regardless of legacy `d_eif` — coalesce cannot encode verified-absent. Validator: legacy `d_eif` non-missing on a not_yet_in_force instrument → contradiction, review list.
* Risk sets: open window — non-depositors censor at the global cutoff (not administratively); existing deposits are full events (ratification is the DV; EIF never occurring demotes nothing). Seed cases: e-ASEAN Framework Agreement (partial deposits since 2000), Flight Crew Licensing MRA.

Part C — presumptive deadlines under rat_type 4 (amends addendum 1's co-occurrence rule).

* Addendum 1's rule predates rat_type 4; amended reading: `deadline_type = presumptive` is legitimate with rat_type 4 (per-state deferral is that class's structure) and remains review-flagged for rat_type 1–3. Seed case: Tourism Professionals MRA — rat_type 4, `consent_act` notification (body-establishment milestone; act-character tag in `eif_note`), `deadline_type` presumptive, `deadline_days` 180, `deadline_anchor` sign, collective `d_eif` per the rat_type 4 convention with ambiguity noted, Art 9.2 verification pending.

Part D — descriptives additions (`01_descriptives.R`; clears parked items 1–2 and the status crosstab).

* Family-tagged deadline-patch comparison: tag the capped 180d boilerplate family + 32.4 (hortatory) versus the uncapped mixed-consent block (33.5–33.8, 32.3); report deadline-vs-EIF gaps family-matched, not pooled. Add `deadline_modality` note-level tagging ({shall, should}) where HP has recorded it. Feeds case-illustrations entry 12.
* ASEAN-minus-X authorization tag: instrument-level `parent_club_auth` (0/1, HP input, optional): 1 where a parent instrument contains explicit club-sequencing authorization (earliest instance e-ASEAN 2000 Art 3(g); then Tourism Agreement 2002 Art 9(1); Charter Art 21(2) generalizes). Descriptives line linking low-k instruments (`k_share` bottom tercile) to authorized parents where the linkage is known.
* Status signature crosstab: `inst_status` × rat_type × deadline presence. The theory-relevant cell: whether not_yet_in_force concentrates exclusively in uncapped rat_type 1. Output to `output/descriptives_summary.txt`.

Sequencing note for CC: Parts A–B touch `00a`/`00b` and re-baseline the same censoring gates addenda 12–13 moved — fold all three re-baselines into one pass if addendum 13's is still pending. Part D is read-only downstream and can run last.

Series order: base task, addenda 1–2, 3 consolidated, 4–13, 14 (this). Clearing the stored ledger now — the four items live in the addendum, and the memory slot resets for whatever accumulates next.

---

## Implementation notes (this repo)

* **Column placement.** `inst_status_source` already existed here since the
  addendum-12 implementation (as the scrape-tag column Part B generalizes);
  its README instruction now covers HP-entered statuses via the new
  addendum-14 row. New columns: `sunset_years` (integer), `deadline_modality`
  (dropdown shall/should — implemented as a template column so the Part-D
  tagging has a machine-readable home; fill only where the clause modality
  was actually read), `parent_club_auth` (0/1, optional-fill: blank =
  unexamined, NOT unauthorized — the descriptives line conditions on known
  linkages only).
* **`expired` in the dropdown.** The spec/bootstrap workbook carries the
  4-value list and the widened d_terminated greying. On HP's live copy the
  stored 3-value validation XML is rewritten in place (a validation rule is
  workbook metadata, not cell content — the 10B guard governs cell values);
  if the rewrite cannot find the stored rule the update logs a warning and
  HP types/pastes the value (validators accept it regardless).
* **Part A derivation (00c).** Runs on the working values before window
  closure: `inst_status` blank + `sunset_years` + known `d_eif_final` →
  derived `expired` with `d_terminated = d_eif_final %m+% years(sunset_years)`
  (flagged `flag_expired_derived`); an HP-entered `expired` without a date
  gets the same derivation; `terminated` (early termination, addendum 12)
  and `in_force` (documented extension, eif_note) override — never
  overwritten. Underivable (no EIF) → review. Every sunset instrument gets
  the extension-verification review row.
* **Part B precedence** is implemented in 00c (where `inst_status` is
  ingested — the addendum says 00a, but this pipeline's status channel is
  the template merge): `d_eif_final` forced NA on `not_yet_in_force`,
  contradiction review row where a legacy `d_eif` existed. Non-depositors
  censor at the global cutoff automatically (no `d_terminated` → no window
  closure), deposits stay events.
* **Seed-case candidates identified from the data** (prefilled with
  mapping-candidate caveats; HP confirms): TAGP = **47** (MoU adopted
  2002-07-05 = the Bali signing date, energy, EIF 2004-05-21 — notes-cell
  flag only; `sunset_years` itself comes from HP's Art VIII.4 reading,
  never guessed); e-ASEAN = **49** (Agreement adopted 2000-11-24 =
  Singapore signing date, ICT, 6 of 10 deposits, and its recorded d_eif is
  the censoring cutoff itself — a filler artifact, so the Part-B
  contradiction validator fires on it by design); Tourism Professionals
  MRA = **52.10** (adopted 2012-11-09 = the Bangkok signing date; the R0d
  relabel), entered per Part C's seed coding in the same run as the
  validator amendment, so no spurious flag. Flight Crew Licensing MRA has
  no confident date match — review row asks HP for the ID.
* **Part C amendment** narrows the addendum-1 co-occurrence flag to
  rat_type 1–3 and logs presumptive × rat_type 4 as legitimate structure.
* **Re-baselining** folds into the addendum-12/13 pass: the censoring
  partition gate absorbs expired-derived window closures unchanged (they
  are just more `window_closed` dyads once dates derive); no new pinned
  counts introduced.
