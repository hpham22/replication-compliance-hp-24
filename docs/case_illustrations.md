# Case-illustrations log (R9 addendum 8)

Single home for substantive vignettes surfaced during the clause pass and
repairs — manuscript raw material. Kept out of `eif_note` (reserved for
coding decisions) and out of commit messages (where they get lost).

**Entry format:** instrument ID(s) · vignette (one paragraph) · intended
manuscript slot (theory / design / results / scope / conclusion) ·
verification status (verified / pending, with what's pending) · source.

**Convention:** any vignette-grade observation arising in repair logs,
review-list resolutions, or HP's clause pass gets an entry at discovery
time, tagged *pending* until dates are checked. `01_descriptives.R` has no
dependency on this file — it is manuscript-side only. Where this repo's own
data corroborates a vignette, a *dataset cross-check* line records the
numbers so the manuscript can cite them without re-derivation.

---

## 1. SEANWFZ — subset-rule incentives performed in one instrument

**Instrument:** 11 (Treaty, adopted 1995-12-15, rat_type 2, k = 7/10, EIF 1997-03-27).
Pre-accession Myanmar ratifying within seven months; founding-member
Philippines free-riding four years post-EIF at zero cost — subset-rule
incentives performed in one instrument.
**Slot:** theory. **Status:** verified (CIL/UNODA).
*Dataset cross-check:* MMR deposit 1996-07-11 (7 months after adoption,
pre-ASEAN-accession); PHL deposit 2001-06-21 (4.2 years after EIF); the 7th
deposit (KHM/SGP, 1997-03-27) falls exactly on `d_eif` — the k = 7
activation is visible in the raw dates.

## 2. TAC protocol escalation — external vetoes under an unchanged clause

**Instruments:** 12.1, 12.2, 12.3 (TAC First/Second/Third Protocols, 1987 /
1998 / 2010; cited as 14.1–14.3 in addendum 7, mapping confirmed).
Activating pool 6 → 11 → 27; `asean_share` 1.0 → 0.91 → 0.37; external
vetoes absent → incipient → dominant under an unchanged unanimity clause;
declining amendability endogenous to the 1987 protocol's own accession door.
**Slot:** theory (amendment-rules gap). **Status:** verified (texts + CIL);
12.3 pool count (~27–28, Canada/Turkey same-day edge case) pending HP's
signature-block reading for the exact figure.
*Dataset cross-check:* with the interim 12.3 pool of 28, `asean_share` =
1.0 / 0.909 / 0.357.

## 3. Bali same-day design contrast — activation matched to function

**Instruments:** 12 (TAC) and 13 (Agreement Establishing the ASEAN
Secretariat), both adopted 24 Feb 1976 at Bali.
TAC amendments locked behind unanimous HCP ratification vs Secretariat
Agreement Art XII amendments effective on a specified date with no
ratification — same drafters, same summit, opposite activation designs
matched to instrument function.
**Slot:** theory, selection discussion. **Status:** verified (texts).

## 4. Secretariat Agreement Art XV — textual grounding for the pivotal-set rule

**Instrument:** 13.
Accession instruments deposited pre-EIF take effect only at EIF — accedents
excluded from the activating set by the instrument's own terms; textual
grounding for the R6 pivotal-set rule.
**Slot:** design. **Status:** verified (text).

## 5. Second TAC Protocol — the external pivot in one number

**Instrument:** 12.2.
PNG as activating ratifier, +287-day ASEAN-side gap — external pivot
phenomenon in one number.
**Slot:** scope/design. **Status:** verified (CC audit; the +287-day gap is
reproduced by `00c`'s addendum-7 informational check, `output/hp_merge_log.txt`).

## 6. E-Commerce Agreement — within-instrument preview of H3 and H1

**Instrument:** 16 (Agreement, adopted 2019-01-22, rat_type 1, EIF 2021-12-02).
CLM (not V) five-year carve-outs in Art 7 paired with prompt CLM
ratification; last deposit from carve-out-free Indonesia amid its
data-localization conflict — within-instrument preview of H3 and H1.
**Slot:** results/discussion. **Status:** pending — deposit-order
verification against CIL; Indonesia-laggard confirmation.
*Dataset cross-check (supports, does not close, the pending items):* deposit
order MMR (2019-06-10, first), THA, SGP, VNM, KHM, LAO, MYS, BRN, PHL, IDN
(2021-12-02, last — depositing exactly on `d_eif`, i.e. Indonesia was the
activating tenth ratifier under the unanimity clause).

## 7. AATHP — the twelve-year delay as intro puzzle

**Instrument:** 81 (Agreement, adopted 2002-06-10, rat_type 2, EIF 2003-11-25).
Indonesia's twelve-year ratification delay as the introduction's puzzle,
set against subset-rule instruments activating in months.
**Slot:** introduction. **Status:** verified (Lee 2021 + record).
*Dataset cross-check:* the 6th deposit (THA, 2003-09-26) precedes EIF by
exactly 60 days — consistent with k = 6 and a 60-day clause lag (feeds R7's
`k_required` and `eif_lag_clause` for this instrument); IDN deposits
2015-01-20, 12.6 years after adoption, last of ten.

## 8. Extension idea — member-differentiated carve-outs (horizon)

**Instruments:** cross-cutting (e.g. 16).
Dyad-level `transition_exempt` dummy for member-differentiated carve-outs —
within-instrument discretion test; instrument-level confounders drop out.
**Slot:** future-research note; record only. **Status:** not for this round.

## 9. Hard-capped unanimity, cap blown

**Instrument:** TBC — adopted 19 Nov 2012, Phnom Penh; likely ASEAN Agreement
on the Movement of Natural Persons. *(Dataset candidate: instrument 23 — see
cross-check.)*
Clause requires all ten members to notify or deposit within 180 days of
signing (deadline ≈ 18 May 2013; `consent_act = mixed`, the addendum 9 anchor
case). Entry into force came approximately three years past the cap (mid-2016
if MNP — confirm from `d_eif`). Starkest instance of imperfect obligation in
the corpus: a drafted deadline inside a unanimous-activation clause,
collectively missed by ~30 months with no consequence. Direct evidence for
the deadline-as-pivotality-patch exploratory test (addendum 2): the patch
failed here, suggesting deadlines restore little of the hazard unanimity
suppresses when nothing enforces the cap — the exploratory comparison across
rat_type 1 instruments can quantify this beyond the anecdote.
**Slot:** theory (imperfect obligation; deadline-patch discussion) and
exploratory results.
**Pending:** instrument identity confirmation; `d_eif` verification;
per-member deposit order — the overshoot's anatomy matters: one laggard
holding nine ready states hostage versus a general crawl are different
stories about where the waiting equilibrium bites, and the deposit sequence
distinguishes them.
**Source:** clause text (HP pass); EIF and deposit order via CIL/R10.
*Dataset cross-check (supports all three pending items, CIL confirmation
still owed):* instrument **23** matches — adopted 2012-11-19, rat_type 1,
polcat 9 (immigration, consistent with MNP). Its recorded `d_eif` is
**2013-05-18 = signing + 180 days exactly**: the file stored the clause cap
as the EIF, not the actual entry into force — which is why 23 was the
extreme case in the R6 audit (zero deposits at or before its recorded EIF;
`eif_review_flag` pre-filled 1). All ten deposits postdate the cap: MYS
2013-06-17 (one month over), then THA, SGP, MMR, VNM, BRN by Sep 2013 —
six members within ~4 months of the cap — KHM 2014-02, IDN 2015-07,
LAO 2016-01, PHL 2016-06-14 (last; implies actual EIF ≈ mid-2016,
~37 months past the cap). Anatomy: not a single holdout — a general crawl
past the cap with a straggling three-member tail (IDN/LAO/PHL, 2–3 years
over), i.e. the waiting equilibrium bites in the tail, not at one veto
point.

## 10. MAAS family: one signing day, three activation designs

**Instruments:** MAAS parent + P1–P6; dataset candidates 30 and 30.1–30.6
(all adopted 2009-05-20, Manila; polcat 10; mapping 30.x = Px assumed,
pending HP's file).
Individual activation for intra-sub-region rights (no coordination needed),
composite threshold for inter-sub-region rights (the rule encodes the
geography that makes the good valuable), plain k = 3 for capital-city and
parent instruments (mass without composition). Activation design tracks the
network structure of the traffic rights within a single family — the
strongest rules-are-chosen exhibit in the corpus, surpassing the Bali
contrast.
**Slot:** theory (selection discussion) and the selection-model
interpretation.
**Pending:** adoption date and IDs from HP's file; P3/P4 EIF verification
under the composite rule; confirmation of eligibility language in P3–P6
full texts.
**Source:** clause texts (HP pass).
*Dataset cross-check:* the 30-family is the only seven-instrument family
adopted on one day (2009-05-20, matching the MAAS signing at Manila), all
transportation (polcat 10) — Agreement + six Protocols. Current file coding
already differentiates within the family (rat_type 2 vs 3 mix), consistent
with heterogeneous activation designs; prefills per addendum 11C staged on
these IDs with the mapping caveat in every notes cell.

## 11. Pilot-to-termination as designed lifecycle (32.1)

**Instrument:** Self-Certification Pilot MoU, Da Nang, 30 Aug 2010; dataset
candidate 32.1 (MoU, adopted 2010-08-30, polcat 15 — matches).
Three-state club instrument built to die into a full-membership successor:
pilot → accessions → ASEAN-wide scheme → termination. The benign reading of
low-threshold design — clubs as sequencing, not fragmentation —
counterweight to the k=2/k=3 severability discussion.
**Slot:** theory (club-design discussion) and conclusion.
**Pending:** exact termination date (2020 ASEAN-wide self-certification
scheme supersession; portal/CIL); accession sequence from CIL.
**Source:** clause text (HP pass); portal status field at R10.
*Dataset cross-check:* instrument **32.1** matches the lifecycle exactly —
rat_type 3 (participating only), adopted 2010-08-30. The original three are
visible as the launch club: MYS 2010-09-17, SGP 2010-10-11, BRN 2010-10-25,
with recorded `d_eif` = 2010-10-25 = the third pilot state's letter of
acceptance (56 days after signature; `eif_lag_clause` 0 consistent). The
accession phase follows in the data: THA 2011-10-25, KHM 2015-07-07,
MMR 2016-02-24 — six of ten members in, then the 2019 protocol family
(32.4, adopted 2019-01-22, ratified by all ten in 2019–20) arrives as the
full-membership successor track before the 2020 scheme. IDN/LAO/PHL/VNM
never joined the pilot — under addendum 12 they are outside the club's dyad
universe (participants only, `ineligible = 3`), not censored laggards.

**Update (addendum 13E) — upgraded: two rival pilots, one straddler, a
blown hortatory deadline, dual termination. Verified end to end (HP).**
The First Pilot (32.1: BRN/MYS/SGP, Da Nang 2010) had a rival: the Second
Pilot (dataset candidate **32.2**, MoU adopted 2012-08-29 — the adjacent
ID, absent from the ratification file until entered per Part E), launched
by IDN/PHL (ratification) + LAO (acceptance) — the two projects split the
membership into competing self-certification regimes. **THA is the sole
straddler**, joining both: the First by accession 2011-10-25, the Second
by accession 2015-05-01 (VNM chose only the Second, acceptance
2014-12-19; KHM/MMR only the First, 2015/2016). Both clubs are
`accession_open = open`: joiner deposits are events, club growth is not
free-riding (addendum 13C), and the four/five never-joiners per pilot are
window-closed at the **dual termination 2020-09-20**, when both pilots
died by supersession into the ASEAN-wide scheme. The successor is the
unanimous 32.4 (2019-01-22, all ten ratifying 2019-10-28..2020-08-21) —
whose recorded d_eif (2019-07-21) is **exactly adoption + 180 days with
every deposit after it**: the "blown hortatory deadline," the same
clause-cap-recorded-as-EIF anatomy as instrument 23 (review-listed).
Full arc for the theory slot: rival three-state clubs → cross-accessions
→ unanimous successor whose hortatory deadline everyone blew → both
pilots terminated as designed. Remaining CIL items: 32.2 ID confirmation,
IDN/PHL/LAO pivotal deposit dates, 32.2 collective EIF (third pivotal
deposit), 32.1 EIF date confirmation.

## 12. Deadline patches: boilerplate caps vs the uncapped mixed-consent block

**Instruments:** capped-180 family {23 (MNP), 24 (Customs), 32 (ATIGA),
38.3 (Single Window Protocol)} + 32.4 (hortatory cap, blown by all ten);
uncapped mixed-consent block {33.5–33.8, 32.3}. **Status: pending** —
fed by `output/tables/tab_deadline_families.txt` (addendum 14 Part D);
family-matched gaps only, never pooled. The capped family's EIF-minus-
deadline gaps show where the 180-day boilerplate binds or breaks
(instrument 23's general crawl, entry 9, is the anatomy); the uncapped
block's adoption-to-EIF pace is its own benchmark. `deadline_modality`
({shall, should}) tags attach as HP records them.
**Slot:** deadline-as-pivotality-patch discussion (with the 05
exploratory) and the design-evolution paragraph.
**Pending:** HP's modality tags; 32.4 actual-EIF verification (the
hortatory call); 33.8's recorded EIF at the censoring cutoff needs the
same filler check instrument 49 got.
**Source:** clause texts (HP pass); addendum 14 Part D.

## 13. Protocol on Notification Procedures (54): transparency stalled by ratification politics

**Instrument:** 54, adopted 1998-10-07; rat_type 1, uncapped. 7/9
signatory deposits, NYIF ~27 years (VNM/MYS outstanding); KHM
admission-day accession legally dormant since 1999 (pre-EIF accession
waits for EIF).
**Slot:** NYIF class discussion (with entries 14/16); the
minority-veto mechanism in its purest form — a transparency instrument
nobody opposes and two members simply never ratify.
**Source:** addendum 15 Part F; portal anchor 54→57.
*Dataset cross-check:* 54 matches — adopted 1998-10-07, rt1, recorded
d_eif = the censoring cutoff (filler; NYIF per HP's instalment-6
status). The raw file carries only **6** signatory deposits (THA 1998-11,
MMR 1999-05, PHL 1999-10, SGP/BRN 2002, IDN 2003); the seventh (LAO, per
the 7/9 count) and KHM's 1999-04-30 admission-day accession are MISSING
from the raw file — entered through the anomalous-dyads verified-pair
channel (KHM's date addendum-stated; LAO's pending HP).

## 14. IP Cooperation Framework 1995 (60): most consent suspended in amber

**Instrument:** 60, adopted 1995-12-15; rat_type 1, uncapped. 6/7
member deposits, Malaysia 30-year holdout; LAO/MMR/KHM dormant
accessions pending verification.
**Slot:** NYIF class discussion; the holdout anatomy (one member,
three decades) against instrument 23's general crawl.
**Source:** addendum 15 Part F; portal anchor 60→62.
*Dataset cross-check:* 60 matches — adopted 1995-12-15, 7 members at
adoption (VNM joined 1995-07-28), 6/7 deposited (five within four months
of signing, VNM 1997-01, BRN 1999-06 post-admission... BRN was a member;
sequence: IDN/SGP/THA Dec 1995, PHL Mar 1996, VNM Jan 1997, BRN Jun
1999), MYS outstanding; recorded d_eif = cutoff filler (NYIF).
LAO/MMR/KHM accession rows are undated in the raw file — pending HP's
verification per the entry.

## 15. ATISA 2020 (61): the auto_deferral flagship

**Instrument:** 61 (ATISA), adopted 2020-10-07, in force 2021-04-05 —
within six months, with deposits continuing after EIF (7/10 by cutoff).
Era-learning contrast: 2020 drafters decline the veto 1995–98 drafters
granted routinely (54, 60, 49 all uncapped unanimity from that era, all
NYIF decades later).
**Slot:** theory (design evolution) and conclusion.
**Pending / review:** 61 sits in the ratification sample as rat_type 1
with the deposit_unanimous prefill, but auto_deferral is a scope-table
EXCLUSION class — the eif_class/scope decision is HP's (review row).
**Source:** addendum 15 Part F; portal anchor 61→20 (the break).
*Dataset cross-check:* consistent — d_eif 2021-04-05 precedes most
deposits (BRN/VNM/LAO/MMR all later), exactly the auto-EIF-with-
deferred-commencement shape; no deposit-based activation fits the
recorded dates.

## 16. NYIF class anatomy: minority veto, never general crawl

**Instruments:** the not_yet_in_force class = 49 (e-ASEAN), 52.12, 54,
60 — 4/4 uncapped rat_type 1. All minority-veto type: a completed
majority and a stalled few, never instrument 23's general crawl.
**CC task (answered in output/descriptives_summary.txt):** instrument
49's pattern confirmed — 6/10 deposited, five clustered 2001–02 plus
THA 2008, then nothing for 15+ years; outstanding KHM/LAO/MYS/VNM.
**Correction to the entry:** MYS appears in the stalled set **three**
times (49, 54, 60), not twice.
**Slot:** the deadline-as-pivotality-patch discussion (what uncapped
unanimity costs) and the status-signature crosstab (addendum 14D),
whose theory cell this class is.
**Source:** addendum 15 Part F + dataset.

## 17. Contractors Agreement 1986 (67): brisk six-member unanimity

**Instrument:** 67 (Preferential Short Listing of ASEAN Contractors),
adopted 1986-10-20; rat_type 1 over six members; all six deposited
within 20 months (THA 1986-11 → PHL 1988-06) — the pool-size point for
the era comparison: unanimity was cheap at n = 6.
**The standing verified-columns example:** CIL reports EIF 19/06/1988;
PHL's sixth ratification is recorded 22/06/1988 — three days AFTER the
EIF it was supposed to trigger. One date is wrong (20/05 misread as
22/06, or EIF should be 22/07). `d_eif_verified` is entered as
CIL-REPORTED, not derived from deposits — verified columns record
sources, not derivations; the Secretariat record is the tiebreaker
(R10 to pull).
**Also:** polcat seed conflict (legacy 20 → verified 15, coding memo
rule 1 misapplied by the original pass); KHM's pre-admission accession
13/04/1999 (admission 30/04/1999) — the Part-D `pre_accession` case;
VNM 1997 and LAO/MMR Oct 1997 accessions in the curated package,
missing from the raw file (anomalous-dyads channel).
**Source:** addendum 15 Parts B/C/D/F; CIL.
