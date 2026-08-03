# R9 addendum 13 — open-club risk sets, the R6 inversion for rat_type 3, and dyad-level consent acts

Recorded verbatim from HP's instruction (2026-08-03). Series order: base
task, addenda 1–2, 3 consolidated, 4–12, 13 (this).

---

R9 addendum 13 — open-club risk sets, the R6 inversion for rat_type 3, and dyad-level consent acts.
Part A — `accession_open` (new HP-input column, instruments sheet).

* Add `accession_open` (dropdown): `open` (accession article admits non-signatory member states, before or after EIF), `closed` (named parties only, no accession route), `staged` (accession opens at a clause-specified point — record the trigger in `eif_note`). Mandatory for rat_type 3 and 4 instruments; optional elsewhere (blank = not applicable per convention).
* Coded from the accession/participation article, not inferred from observed joining — though a validator flags `closed` instruments with recorded joiner deposits as contradictions → review.

Part B — risk-set construction (`00b`) for rat_type 3 and 4.

* `open`: all member states are at risk from adoption (or from the accession trigger where `staged`); a member's consent act — ratification, acceptance, approval, or accession — is the event, whenever it occurs; non-joiners are censored at min(`d_terminated`, global cutoff) per addendum 12. Do not condition the sample on participation: joiners-only dyads build the hazard exclusively from successes and corrupt the H2 comparison.
* `closed`: non-named members are structurally ineligible (addendum 11 semantics — no dyads, tallied as `ineligible`, never censored).
* Pivotal-set derivations (`eif_lag_obs`, `d_eif_state`, collective EIF) continue to use the participating/signatory roster only — pool membership for activation, full membership for risk, and the two must not be conflated.

Part C — R6 inversion for open clubs (clarifies addenda 3/6 interaction).

* For rat_type 3 (and 4) instruments with `accession_open = open`: accession instruments are excluded from the pivotal set but included as events. This inverts the R6 default (accessions flagged out), which continues to apply to rat_type 1 and 2, where post-EIF accessions by non-pivotal states are not timing observations of the modeled kind. Audit note for CC: re-check prior review-list resolutions and event tallies for rat_type 3/4 instruments — joiner deposits previously classified out under R6 must be reinstated as events (the two pilots alone contain six such: THA 2011, KHM 2015, MMR 2016 on the First; VNM 2014, THA 2015 on the Second... five joiners, six with Laos' pivotal acceptance remaining pivotal — reinstate per the rosters below).
* Expect rt3 dyad and event counts to rise materially; re-baseline the affected gates and report the reclassification in the repair log (this also addresses the rt3-thinness caution from the addendum 11 run — the reference-category decision in `02` should be revisited after re-baselining).

Part D — dyad-level `act_type` (R10 harvest; no HP entry).

* During R10 ingestion, harvest the deposit-record label per dyad: `act_type ∈ {ratification, approval, acceptance, accession, notification}`, `source = portal/CIL`. Instrument-level `consent_act` (clause-permitted) is unchanged; `act_type` records procedure actually used.
* Rewire the veto-player exploratory (`05_exploratory.R`) to `act_type`: domestic ratification hurdles should bind for `act_type = ratification` dyads and not for acceptance/notification dyads — within-instrument variation (e.g., Second Pilot: LAO acceptance vs IDN/PHL ratification) identifies this more cleanly than the clause-level scope condition. Cross-tab `act_type` × member × decade in descriptives (standing executive-vs-legislative procedure patterns by state are themselves reportable).

Part E — pilot-project rows (enter/verify).

* 32.1 (First Pilot): rat_type 3, `accession_open = open`, pivotal roster BRN/MYS/SGP (all ratification); events THA 2011-10-25 (accession), KHM 2015-07-07 (acceptance), MMR 2016-02-24 (accession); censored-at-termination IDN/LAO/PHL/VNM (2020-09-20); collective EIF from the third pivotal deposit — verify date on CIL.
* Second Pilot (ID adjacent, confirm): rat_type 3, `accession_open = open`, pivotal roster IDN/PHL (ratification) + LAO (acceptance); events VNM 2014-12-19 (acceptance), THA 2015-05-01 (accession); censored-at-termination BRN/MYS/SGP/KHM/MMR; terminated 2020-09-20, successor 32.4, reciprocal notes.
* Case-illustrations entry 11 upgrade: two rival pilots (THA the sole straddler, 2011 and 2015) → unanimous successor with blown hortatory deadline → dual termination. Verified end to end.

Series order: base task, addenda 1–2, 3 consolidated, 4–12, 13 (this). Part C's re-baselining touches the same gates addendum 12 moved, so CC should sequence the two re-baselines in one pass rather than serially.

---

## Implementation notes (this repo)

* **Supersession of addendum 12's 32.1 treatment.** 32.1 is `open`, so
  the participants-only exclusion (ineligible = 3) is lifted: all ten
  members are at risk from adoption; IDN/LAO/PHL/VNM return to the risk
  set as window-closed censored at `d_terminated = 2020-09-20` (Part E
  supplies the date both pilots' review items were waiting on). The
  `ineligible = 3` machinery is retained for `closed` clubs (addendum 11
  semantics), where it now requires a named-party roster — none coded
  yet. The 32.1 `notes` cell on the template still carries the
  addendum-12 "participants only" text: it is a filled cell and the 10B
  guard forbids code from rewriting it — superseded by this addendum
  (README row records the supersession; HP may edit the cell).
* **Second Pilot = instrument 32.2** (ID adjacent to 32.1; MoU, master
  adoption 2012-08-29 — matches the pilot sequence; HP confirms the ID).
  32.2 was absent from the ratification dyad file (a candidate omission
  of exactly the kind the 3B stray check anticipates) — entered in 00a
  (flag_a13e = 1): events VNM 2014-12-19 / THA 2015-05-01; pivotal
  roster IDN/PHL/LAO recorded ratified with deposit dates pending CIL →
  R1-style interim (flag_r1, censored — here window-closed at
  termination) and routed to the anomalous-dyads sheet for the verified
  pair; BRN/MYS/SGP/KHM/MMR censored-at-termination; d_eif blank (=
  third pivotal deposit, pending the CIL dates → verified pair).
* **R6 inversion audit (Part C).** The repo's R6 `accession` flag is
  membership-based (member joined ASEAN after adoption); zero rat_type
  3/4 dyads carry it, so no joiner deposit was ever excluded from the
  event set by R6 here — the five joiner deposits were retained as
  events all along (THA/KHM/MMR on 32.1 sat on the review list as
  "candidate accession cases"; resolved by Part E as genuine club
  accessions). The inversion is still implemented as a standing carve-out
  (`accession == 1` dyads on open rat_type 3/4 instruments stay in the
  model sample) so future membership-accession joiners on open clubs are
  never dropped. Pivotal-set derivations and the free-riding exhibit now
  exclude `joiner` dyads (roster-based for the pilots, post-EIF proxy
  elsewhere): club growth is not free-riding.
* **act_type** is a dyad-level column in the repaired data (R10 harvest
  channel; no HP template entry). The Part-E act labels are staged on
  the pilots' dyads. 05's veto-player exploratory is rewired to act_type
  with the clause-level consent_act version retained as fallback until
  R10 coverage arrives.
* **Re-baselined gates (one pass with addendum 12's).** The pre-R6
  medians gate and the R1/template row-count pins exclude flag_a13e
  entries (plan-baseline facts predate the entry); the censoring
  partition gate absorbs the twelve window-closed dyads (4 + 8 across
  the pilots); reclassification reported instrument by instrument in
  the merge log.
* **32.4 flag.** The successor's recorded d_eif (2019-07-21) is exactly
  adoption + 180 days and every deposit postdates it — the same
  clause-cap-recorded-as-EIF anatomy as instrument 23; review-listed
  ("blown hortatory deadline" per Part E).
