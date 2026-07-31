# R9 addendum 12 — instrument status and termination censoring

Recorded verbatim from HP's instruction (2026-07-31). Series order: base
task, addenda 1–2, 3 consolidated, 4–11, 12 (this).

---

R9 addendum 12 — instrument status and termination censoring.
Template changes (instruments sheet):

* Add `inst_status` (dropdown): `in_force`, `terminated`, `not_yet_in_force`. Harvest wholesale from the agreements portal's status field during the R10 scrape (`source = portal_scrape` tag); HP overrides via the usual verified-pair pattern only where the portal is wrong or stale.
* Add `d_terminated` (date): termination or supersession-effective date. Non-missing iff `inst_status = terminated` (conditional validation). Where the portal shows status without a date, review-list the instrument for HP's date hunt rather than guessing.
* Supersession counts as termination for risk purposes: where a successor instrument closes the ratification window without formal termination language, code `terminated` with the successor's relevant date and an `eif_note` naming the successor.

Panel-construction rule (`00b`):

* Risk intervals close at min(member ratification date, `d_terminated`, global cutoff). Unratified dyads on terminated instruments are administratively censored at `d_terminated`, tallied separately from cutoff-censored dyads in the descriptives (they are "window closed," not "still pending") — without this, never-ratifiers of dead instruments accumulate at-risk time in which ratification was legally impossible, mechanically deflating hazards.
* Ratified dyads are untouched: deposits predating termination are completed events regardless of the instrument's later status.

Validation:

* No `d_rat` after `d_terminated` (deposit on a dead instrument) → review list as data error or supersession-date error.
* `d_terminated` ≥ `d_eif_final` where both exist (termination before entry into force → review; if genuine, the instrument likely belongs in `not_yet_in_force`-then-abandoned handling — flag for case-by-case decision).
* Scope table gains an `inst_status` count line; the free-riding exhibit annotates terminated instruments so post-EIF shares aren't read as still-accumulating.

Instrument 32.1 (Self-Certification Pilot MoU, Da Nang, 30 Aug 2010):

* rat_type 3, `eif_class` deposit_participating, `eif_lag_clause` 0, `consent_act` ratification (letters of acceptance equivalent), `deadline_type` none, `inst_status` terminated, `d_terminated` = supersession date (2020 ASEAN-wide self-certification scheme; verify exact date from portal/CIL). Participant roster from the text's participating-state definition (original three — BRN/MYS/SGP — plus accessions; dyads for participants only, `n_signatories` = roster at signing with accessions noted).
* Case-illustrations entry 11: "Pilot-to-termination as designed lifecycle (32.1)." Three-state club instrument built to die into a full-membership successor: pilot → accessions → ASEAN-wide scheme → termination. The benign reading of low-threshold design — clubs as sequencing, not fragmentation — counterweight to the k=2/k=3 severability discussion. Slot: theory (club-design discussion) and conclusion. Pending: exact termination date; accession sequence from CIL.

Series order: base task, addenda 1–2, 3 consolidated, 4–11, 12 (this). The `00b` change alters censoring tallies, so CC should expect the gate that reproduces censored-pair counts to shift legitimately and re-baseline it — the repair log should report the reclassification (cutoff-censored → window-closed) instrument by instrument.

---

## Implementation notes (this repo)

* Template (in place, per addendum 10B): `inst_status` (dropdown) +
  `d_terminated` + `inst_status_source` (provenance tag for the R10
  portal scrape: `portal_scrape` / code prefill / HP) + the verified-pair
  columns `term_verify_flag` / `inst_status_verified` /
  `d_terminated_verified`, so HP overrides of scraped values follow the
  usual pattern without another schema migration at R10 time. Working
  values in 00c are the coalesced pair (`coalesce(verified, base)`).
* 00c closes `d_end` at `min(d_rat, d_terminated, cutoff)` for
  UNRATIFIED dyads only (ratified dyads untouched) and derives
  `censor_class` (`cutoff` vs `window_closed`); the merge log reports
  the cutoff-censored → window-closed reclassification instrument by
  instrument. 00b tallies the classes and gates on their partition of
  the censored dyads (the re-baselined censored-pair identity).
* 32.1 participants-only rule: the never-joining members (IDN/LAO/PHL/
  VNM in the data) are structurally outside the club's dyad universe —
  `ineligible = 3`, excluded and tallied with the addendum-11 classes,
  not censored laggards. Roster observed from deposits pending the CIL
  accession sequence (review list).
* 32.1 `d_terminated` deliberately left blank pending the exact 2020
  supersession date (per the "review-list rather than guess" rule); the
  termination-censoring machinery is therefore inert for it this run —
  all six participant dyads are events anyway.
