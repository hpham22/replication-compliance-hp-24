# R9 addendum 15 — crosswalk anchors, polcat verification, validator tolerance, and coding-memo rules

Recorded verbatim from HP's instruction (2026-10-24). Series order: base
task, addenda 1–2, 3 consolidated, 4–14, 15 (this). Clears the parked
ledger in full.

---

R9 addendum 15 — crosswalk anchors, polcat verification, validator tolerance, and coding-memo rules.
Part A — `portal_id` column.

* Add `portal_id` (integer, HP input, instruments sheet): the instrument's number on the official agreements portal. Opportunistic fill during HP's verification pass; blank = not yet matched.
* Extrapolation rule for R10: the portal's numbering is not globally monotonic against the corpus. Known anchors: 54→57, 55→58, 56→59 (offset +3); 60→62 (+2); 61→20 (break); 65→66 (new run). CC may propose extrapolated values only within runs bounded by two confirmed anchors with a constant offset; never across a break; each break starts a new run requiring a fresh anchor pair. Proposed values go in `portal_id_proposed` (derived), promoted to `portal_id` only on HP confirmation.
* Review item: the offset change between corpus 56–60 brackets a coverage discrepancy — a corpus instrument the portal lacks, or a numbering divergence — inside corpus 57–59. List those rows for HP's one-look check; an instrument absent from the portal will not receive scraped dates, and the R10 mismatch report should mark it as CIL-or-manual in advance.

Part B — `polcat` verified pair.

* Add `polcat_verified` + `polcat_verify_flag` to the instruments sheet, same semantics as the `d_eif` pair (flag = checked, not changed; confirmed-correct still gets flag 1 and the same value). Legacy `polcat` is never overwritten by hand.
* Derivation: `polcat_final = coalesce(polcat_verified, polcat)`; `polcat_conflict` derived (legacy ≠ verified), never hand-entered; conflict count and list in the repair log.
* Retrofit: the direct ATIC fix (legacy → 20) was made in the template before this column existed — restore the legacy value from `data/template_snapshots/`, enter 20 in `polcat_verified`, flag 1.
* Sweep: list all legacy-20 rows for HP review against the organ-founding rule (Part E); seed conflict is the 1986 Contractors Agreement (legacy 20, verified 15) — suggests the original pass read "ASEAN contractors" as organ-related, so other Governance-coded trade instruments are plausible.

Part C — validator tolerance (amends addendum 3's k-deposits-before-activation check).

* Widen the tolerance from 7 to 14 days where `eif_lag_clause ≥ 30`: CIL's execution-vs-receipt caveat has more room to bite on thirty-day clauses.
* The tolerance is one-directional: it applies only to pivotal deposits recorded earlier than the implied activation date (slippage makes deposits look early, never late). A pivotal-set deposit recorded after `d_eif_final` is never tolerated and always goes to review.
* Live case: Contractors Agreement 1986 — CIL EIF 19/06/1988 vs PHL (sixth) ratification 22/06/1988; one date is wrong (20/05 misread as 22/06, or EIF should be 22/07). `d_eif_verified` entered as CIL-reported, not derived; Secretariat record is the tiebreaker, R10 to pull.

Part D — `pre_accession` flag extension.

* The flag (SEANWFZ discussion) extends to accessions deposited before the depositor's ASEAN admission date on in-force instruments (KHM accession to the Contractors Agreement 13/04/1999, admission 30/04/1999). Such rows are non-pivotal R6 cases, retained descriptively; the membership-table validator must not throw a deposit-before-membership error where the flag is set.
* Descriptives note: accession packages were curated and partly pre-executed (ATIC skipped by all CLMV; Contractors Agreement included, with VNM 1997, LAO/MMR Oct 1997, KHM pre-admission). Add an `accession_package` tabulation: for each pre-1995 instrument, which later members acceded and the lag from admission.

Part E — coding memo (`docs/coding_memo.md`, create if absent).

* Organ-founding instruments (centres, secretariat, institutional terms of reference) → 20/2016 regardless of the organ's sector. Precedents: DSM Protocol, ACE, ATIC.
* Person-credential MRAs (engineers, nurses, accountants, tourism professionals, flight crew) → 15 as a family, regardless of employing sector.
* Thing-certificate recognition (vehicle inspection, conformity assessment, product standards) → the sector.
* Soft-titled instruments (MoU, Arrangement) with deposit-based activation → in sample on mechanics, not nomenclature.

Part F — case-illustrations entries (append to `docs/case_illustrations.md`).

* 13. Protocol on Notification Procedures (54): 7/9 signatory deposits, NYIF ~27 years (VNM/MYS outstanding); KHM admission-day accession legally dormant since 1999 (pre-EIF accession waits for EIF). Transparency instrument stalled by ratification politics.
* 14. IP Cooperation Framework 1995 (60): 6/7 deposits, Malaysia 30-year holdout; LAO/MMR/KHM dormant accessions pending verification. Most consent suspended in amber in the corpus.
* 15. ATISA 2020 (61): auto_deferral flagship in force within a year — era-learning contrast: 2020 drafters decline the veto 1995–98 drafters granted routinely.
* 16. NYIF class anatomy: 4/4 uncapped rat_type 1, all minority-veto type, never general crawl; MYS appears twice. CC task: confirm on instrument 49's deposit pattern (completed majority + stalled few?) and report in the descriptives summary.
* 17. Contractors Agreement 1986: brisk six-member unanimity (20 months), pool-size point for the era comparison; the EIF/PHL date contradiction as the standing example of why verified columns record sources rather than derivations.

Series order: base task, addenda 1–2, 3 consolidated, 4–14, 15 (this). Part B's retrofit and Part C's tolerance change will move review-list counts; CC should report the delta rather than treating it as regression.

---

## Implementation notes (this repo)

* **Identifications from the data** (adoption dates / names / legacies;
  HP confirms): ATIC = **65** (named on the template; live polcat 20 vs
  legacy 15 = the direct fix — retrofitted); a SECOND undocumented direct
  edit found on **16** (E-Commerce: live 15 vs legacy 10) and retrofitted
  the same way, review-listed for confirmation; Contractors Agreement =
  **67** (adopted 1986-10-20, six members, legacy polcat 20, EIF
  1988-06-19 = CIL's date, PHL sixth deposit 1988-06-22 = the live
  contradiction); the NYIF class = {49, 52.12, 54, 60} (54/60 statuses
  entered by HP in instalment 6).
* **Part A.** The corpus has NO instruments 57–59 — the ratification file
  jumps 56 → 60; the master carries 57, 58, 58.1, 59, 59.1–59.8 as
  out-of-sample rows. The one-look review therefore lists master 57/58/59:
  between portal 59 (corpus 56) and portal 62 (corpus 60) sit only two
  portal numbers for three master integer IDs — one lacks a portal entry
  (pre-marked CIL-or-manual for R10). `portal_id_proposed` is derived
  from the anchor runs; the current anchor set bounds exactly one run
  (corpus 54–56, offset +3) whose integer members are all themselves
  anchors, so this run proposes nothing — the machinery waits for R10
  anchor pairs.
* **Part B retrofit** restores both directly-edited polcat cells from the
  code baseline (= the legacy values from the repaired file) via a
  snapshotted surgical edit, with the fixes re-entered through the pair
  (65 → verified 20; 16 → verified 15; both flag 1); the Contractors seed
  (67 → verified 15, flag 1) and the CIL-reported `d_eif_verified` for 67
  (1988-06-19, flag 1) ride the same prefill channel. The template's
  existing `polcat_conflict` column (R4b primary-vs-master comparison) is
  distinct from the Part-B derived conflict, which lives in the working
  data and the merge log.
* **Part D.** `pre_accession` is derived (d_rat < d_joined), never
  hand-entered: SEANWFZ's three CLMV rows carry it, and the
  accession-package deposits MISSING from the raw file are entered through
  the anomalous-dyads verified-pair channel — KHM/67 1999-04-13 and
  KHM/54 1999-04-30 (admission day) with addendum-stated dates; VNM/LAO/
  MMR on 67 (month precision only) and LAO/54 (entry 13 implies a deposit)
  as pending rows for HP's dates. No deposit-before-membership error
  exists in this pipeline to suppress; the flag is informational and
  feeds the Part-D tabulation.
* **Entry 16 CC task** answered in the descriptives summary, including
  one correction to the entry: MYS is outstanding on 49, 54 AND 60 —
  thrice, not twice.
* **Entry 15 tension flagged for review**: 61 (ATISA) sits in the
  ratification sample as rat_type 1 / deposit_unanimous (prefill), but
  the entry calls it the auto_deferral flagship — an eif_class/scope
  decision only HP can make.
