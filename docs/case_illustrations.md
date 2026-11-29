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

---

*Entries 18-33 are recorded from R9 addendum 16, Part I. The vignette text is
HP's, verbatim; the slot is a proposal; the cross-check lines are computed from
the dataset as it stands after instalment 7 (analysis cutoff 2022-05-31).*

## 18. Conservation of Nature agreement, 1985 (70; portal 71)

Sixth-of-six unanimity with a 30-day lag, not in force after 41 years. Indonesia, the Philippines and Thailand ratified in 1986; Brunei, Malaysia and Singapore never did. This is a three-three split, not a minority veto. Viet Nam, Myanmar and Cambodia acceded in 1997–99; Laos did not. With six instruments on deposit the Secretariat still lists it as not in force, so accessions do not count toward the "sixth instrument of ratification". Depositary practice confirms the R6 pivotal-set rule. Admission packages were assembled member by member.
**Slot (proposed):** theory (what counts toward the threshold) and design (the R6 pivotal-set rule).
**Pending:** none on the dates; the Secretariat's reasoning is inferred from the status it lists.
**Source:** addendum 16 Part I; HP's portal reads (backlog, addendum 16 Appendix B).
*Dataset cross-check:* consistent. 70 is rat_type 1 over six signatories with a 30-day lag; deposits
THA 1986-05-19, IDN 1986-07-10, PHL 1986-09-04 (backlog); BRN, MYS, SGP have
no record (verified-absent). Accessions VNM 1997-07-03, MMR 1997-10-16,
KHM 1999-04-30; no record for LAO. Six instruments on deposit, three of them
accessions, and the instrument is not in force: `nyif_anatomy.csv` classes it
`split` (3 of 6 missing), 36.9 years open at the 2022 cutoff.

## 19. Industrial cooperation pair: BAAIC 1981 (71; portal 72) and AIP 1980 (72; portal 73)

Same clause (fifth-of-five, 30 days), same five members, same drafters. AIP entered into force in 19 months. BAAIC received four ratifications within eight months and has waited on Singapore for 45 years. The rule was identical; the configuration of preferences decided the outcome. Under a subset rule BAAIC would have entered into force within a year, with Singapore outside. AIP's poor implementation record is a reminder that ratification is not implementation.
**Slot (proposed):** theory (same rule, different preference configuration).
**Pending:** 71/MYS: the backlog reads 1981-09-29, the legacy file 1981-11-29 -- on hold for HP's one look.
**Source:** addendum 16 Part I; HP's portal reads (backlog, addendum 16 Appendix B).
*Dataset cross-check:* consistent. 72 (AIP): five deposits Aug 1980 - Sep 1981, last THA 1981-09-16,
EIF 1981-10-16 = last deposit + 30 days, 19.3 months after signing. 71 (BAAIC):
PHL 1981-10-05, IDN 1981-11-13, MYS 1981-11-29 (legacy; hold), THA 1982-02-24
-- four within 8.2 months of signing; no record for SGP. `nyif_anatomy.csv`:
`single_holdout` (SGP), 41.0 years open at the cutoff.

## 20. Food Security Reserve family (73, 73.1, 73.2; portal 74, 74.1, 74.2)

The 1979 parent entered into force in ten months under five-member unanimity. The 1982 amending protocol drew one approval (Indonesia, 1983); the other four signatories never acted. Laos, Myanmar and Cambodia nonetheless acceded to it in 1997–99 as part of their admission packages, which shows accession was administrative. The 1997 second protocol entered into force on signature: ratification was dropped. The parent was later absorbed into APTERR, an ASEAN+3 instrument outside the corpus.
**Slot (proposed):** design (patch by removal) and the accession-package discussion.
**Pending:** 73.2 is a master row with no rows in the dyad file and a blank class; EIF on signature is from HP's note.
**Source:** addendum 16 Part I; HP's portal reads (backlog, addendum 16 Appendix B).
*Dataset cross-check:* consistent. 73: five deposits Nov 1979 - Jun 1980, EIF 1980-07-24, 9.7 months.
73.1: one act on record (IDN 1983-09-19, typed approval); MYS, PHL, SGP, THA
verified-absent; accessions LAO and MMR 1997-07-23, KHM 1999-04-30 -- three
dormant accessions to an instrument with one of five pivotal deposits
(`neglect`).

## 21. Search-and-rescue siblings: aircraft 1972 (76; portal 77) and ships 1975 (75; portal 76)

The two oldest instruments in the corpus, both fifth-of-five, both never in force. Indonesia and the Philippines ratified the aircraft agreement on the same day in 1977. Indonesia ratified the ships agreement in 1976 and Thailand in 1994; that deposit, 18 years late on a dormant instrument, is genuine and should not be "corrected". Global regimes (ICAO Annex 12; SOLAS and the 1979 Hamburg Convention) made both redundant: external substitution as a cause of permanent non-entry. The depositary for each was a member's foreign ministry, and Singapore never ratified the instrument it holds.
**Slot (proposed):** scope / conclusion (external substitution as a cause of permanent non-entry).
**Pending:** none on the dates.
**Source:** addendum 16 Part I; HP's portal reads (backlog, addendum 16 Appendix B).
*Dataset cross-check:* consistent. 76 (aircraft, 1972): IDN and PHL both 1977-03-02; MYS, SGP, THA no
record. 75 (ships, 1975): IDN 1976-08-10, THA 1994-08-02 (18.0 years after
Indonesia); MYS, PHL, SGP no record. Each carries five dormant accessions
(BRN 1996, VNM/LAO/MMR 1997, KHM 1999-04-30). Both `split` in
`nyif_anatomy.csv` (2 of 5 deposited); 50.1 and 47.0 years open at the cutoff.

## 22. Organ-founding pair: AHA Centre 2011 (78; portal 82) and Centre for Biodiversity 2005 (79; portal 83)

Opposite rules for the same kind of instrument. The AHA Centre agreement required all ten notifications and entered into force in 29 months. The Biodiversity Centre agreement required six of ten ratifications and took 46 months. Both centres were operating before their agreements entered into force. The rule does not set the pace.
**Slot (proposed):** results caveat (the rule does not set the pace).
**Pending:** none.
**Source:** addendum 16 Part I; HP's portal reads (backlog, addendum 16 Appendix B).
*Dataset cross-check:* consistent. 78 (AHA Centre): rat_type 1, ten deposits, last KHM 2014-04-07 =
EIF, 28.6 months; Cambodia arrived 15.3 months after the ninth. 79 (ACB):
rat_type 2 with k = 6, sixth deposit MMR 2009-07-23 = EIF, 45.8 months; four
post-activation deposits (THA and MYS 2013, KHM 2016, IDN 2017-12-18).

## 23. AADMER 2005 (80; portal 84)

Tenth-of-ten with a 60-day lag, in force 2009-12-24 after 53 months. The clause counts accession toward the tenth instrument, so the R6 exclusion depends on the clause in principle. It is the parent of the AHA Centre agreement (Art 20). The last deposit in the legacy file is the Philippines on 2009-10-26; confirm against the portal.
**Slot (proposed):** design (the R6 exclusion depends on the clause in principle).
**Pending:** the last deposit: confirm against the portal. HP's master note names Indonesia in Oct 2009; the legacy file has IDN 2008-07-16 and PHL 2009-10-26 last.
**Source:** addendum 16 Part I; HP's portal reads (backlog, addendum 16 Appendix B).
*Dataset cross-check:* consistent with the entry as written. 80: rat_type 1, 60-day lag, ten deposits,
last PHL 2009-10-26, EIF 2009-12-24 (= last deposit + 59 days), 53.0 months.
`closers.csv` records the Philippines as the last pivotal depositor.

## 24. AATHP 2002 (81; portal 85)

Sixth-of-ten with a 60-day lag, in force 2003-11-25, 17.5 months after signing. Indonesia, the main source of the haze, has a legacy deposit date of 2015-01-20, more than eleven years after entry into force. The subset rule prevented a veto and activated the agreement without the state whose participation mattered most. Pair it with BAAIC: under unanimity one divergent state blocks everyone; under a subset rule it stays outside. Each rule moves the divergent state's leverage.
**Slot (proposed):** introduction puzzle; theory (each rule moves the divergent state's leverage).
**Pending:** IDN 2015-01-20 is a legacy date, not yet read on the portal.
**Source:** addendum 16 Part I; HP's portal reads (backlog, addendum 16 Appendix B).
*Dataset cross-check:* consistent. 81: rat_type 2, k = 6, 60-day lag; sixth deposit THA 2003-09-26,
EIF 2003-11-25 (= + 60 days), 17.5 months after signing. Post-activation:
LAO 2005, KHM 2006, PHL 2010, IDN 2015-01-20 -- 133.8 months (11.2 years)
after entry into force.

## 25. AFAFGIT family (53 and 53.1–53.9; portal 56 and 56.1–56.9)

A 1998 parent (in force in 22 months) and nine protocols signed between 1999 and 2018 that took between 17 and 180 months to enter into force. Seven use all-parties unanimity. Protocol 1 (53.6, 2007) and Protocol 2 (53.9, 2018) use sixth-of-ten with a 60-day lag. The two fast unanimity protocols, insurance (53.4, 30 months) and customs transit (53.8, 48 months), were the operationally indispensable ones; the slow ones were technical. The two threshold protocols cover designations (routes, frontier posts) that early movers can operate among themselves. Protocols 3 and 4 share a signing date and an entry-into-force date. On Protocol 6 (53.7) nine members were in by July 2020 and Indonesia closed on 2022-12-06. Timor-Leste's accession to Protocol 6 is dated 2025-11-24.
**Slot (proposed):** design (a family that never made the threshold its default) and results (salience, not rule, sorts fast from slow).
**Pending:** the Timor-Leste record (2025-11-24) is not in the data: no Timor-Leste dyad enters any risk set (00b gate); R10 harvests it for a footnote.
**Source:** addendum 16 Part I; HP's portal reads (backlog, addendum 16 Appendix B).
*Dataset cross-check:* consistent (`family_rule_sequences.csv`, in adoption order). Parent 53: 21.9
months. Protocols: 53.1 and 53.2 127.1 (same signing day 1999-09-15, same
EIF), 53.3 122.5, 53.4 30.3, 53.5 179.8, 53.6 54.4 (k = 6), 53.7 131.7, 53.8
47.8, 53.9 17.1 (k = 6) -- 17.1 to 179.8 months; seven unanimity, two
thresholds. 53.7: ninth deposit BRN 2020-07-09, tenth IDN 2022-12-06 = EIF.
That date is after the analysis cutoff, so inside the window 53.7 counts as
not yet in force and Indonesia's dyad is censored.

## 26. AFAS: three tracks, three responses to stalls (61.1–61.27; portal 20.1–20.27)

All packages began under one clause: deposit by all signatory governments by a calendar date.

- General packages missed that date by 6, 7 and 21 months (61.2, 61.3, 61.4); the fourth (61.7, 2004) never entered into force. From the fifth (61.10, 2006) they enter into force 90 days after signature with no ratification trigger, and from the ninth (61.22, 2015) by deferral.
- Financial-services packages: the second (61.5, 2002) never entered into force and the third (61.9, 2005) was 32 months late. The fourth (61.13, 2008) dropped ratification; it was signed while the third was still waiting and entered into force two months before it. Deferral follows from the sixth (61.20, 2015).
- Air-transport packages: the fourth (61.8, 2004) was 31 months late. From the fifth (61.11, 2007) the rule is a threshold of six, from the eighth (61.19, 2013) seven.
- The protocol signed on 2003-09-02 (61.6, by its date the Protocol to Amend AFAS) entered into force on a fixed date, 2004-12-31, with no ratification.

**Slot (proposed):** design section centrepiece (three responses to the same stall inside one family).
**Pending:** 61.6 is not in the dyad file; its title is inferred from its date. 61.5 and 61.7 rest on unverified legacy deposit blocks (registry).
**Source:** addendum 16 Part I; HP's portal reads (backlog, addendum 16 Appendix B).
*Dataset cross-check:* consistent; all thirteen fixtures of addendum 16F reproduce. Overshoots against
the calendar deadline (`deadline_outcomes.csv`): 61.2 +5.7 months, 61.3 +7.3,
61.4 +21.0, 61.8 +31.4, 61.9 +32.3; 61.5 and 61.7 never. Transitions:
`ratification_removed` at 61.10 (general) and 61.13 (finance);
`threshold_introduced` at 61.11 (k = 6), `threshold_changed` at 61.19 (k = 7).
61.13 entered into force 2008-07-04, 61.9 on 2008-09-08. The step from lapse of
time to deferral (61.20, 61.22) has no label in the transition vocabulary and
is shown in the table's `class_change` column.

## 27. Never-in-force instruments, updated

Twelve instruments, all unanimity. Nine have no deadline; three had hard deadlines (61.5, 61.7, 63.1). The anatomies differ: a single holdout (71 Singapore; 60 and 63.1 Malaysia), a small minority (61.7 Malaysia and Myanmar, to be re-confirmed), splits (70), neglect (73.1), and substitution by a global regime (75, 76). Non-entry is confined to unanimity. It is not confined to instruments without a deadline.
**Slot (proposed):** theory (what unanimity costs; replaces the addendum-14D cell).
**Pending:** 61.5 and 61.7: holdouts to be re-confirmed after HP re-reads portal 20.5 and 20.7.
**Source:** addendum 16 Part I; HP's portal reads (backlog, addendum 16 Appendix B).
*Dataset cross-check:* consistent. `nyif_anatomy.csv`: twelve instruments, all effective rat_type 1;
nine without a deadline, three hard (61.5, 61.7, 63.1). Classes by the
table's arithmetic: single_holdout 3 (71 SGP; 60 and 63.1 MYS), minority 3
(54, 61.7, 52.12), split 5 (76, 75, 70, 49, 61.5), neglect 1 (73.1). 75 and
76 fall under `split` on the deposit count (2 of 5); substitution by a global
regime is the explanation, not a class the table can compute. Malaysia is a
holdout on 9 of the 12.

## 28. Clause and practice diverge (61.15, 61.18)

Both clauses say entry into force follows the sixth instrument. In both, the Secretariat held six stamped instruments (by 2011-01-06 and by 2013-03-06) and computed entry into force from the seventh, 61 and 60 days later. Receipt stamps on the sixth and seventh instruments and on Viet Nam's match the portal dates, so late receipt does not explain it. The next protocol (61.19) writes "seventh" into the clause. Unexplained by any document on the portal; a question for the Treaty Division.
**Slot (proposed):** design / data section (clause coded from the text; practice recorded in the registry).
**Pending:** unexplained by any document on the portal; a question for the Treaty Division.
**Source:** addendum 16 Part I; HP's portal reads (backlog, addendum 16 Appendix B).
*Dataset cross-check:* consistent. 61.15: sixth deposit IDN 2011-01-06, seventh BRN 2011-11-14, EIF
2012-01-14 = seventh + 61 days. 61.18: sixth BRN 2013-03-06, seventh PHL
2013-11-12, EIF 2014-01-11 = seventh + 60 days. Both carry k = 6 from the
clause; the lag validator fails on both by design (registry:
`practice_differs`; k and dates stand as sourced). 61.19 carries k = 7.

## 29. One document, several deposits

Brunei's instrument received on 2019-11-20 ratifies both 61.19 and 61.21. It arrived three years after the first had entered into force and was the pivotal seventh deposit on the second. Same-day deposits by one member across instruments are common: Indonesia on 2024-07-31 (61.21, 61.24, 61.27); Cambodia on 2021-02-16 (61.21, 61.24) and 2016-10-17 (61.18, 61.19); the Philippines on 2022-06-23 (61.24, 61.27) and 2012-04-17 (61.11, 61.15). The 1995 Bangkok instruments (60, 61.1, 63.1) share Singapore 1995-12-29, Indonesia 1995-12-30 and the Philippines 1996-03-18. Dyads within a family are not independent.
**Slot (proposed):** methods (dependence within families: family-clustered errors and the one-per-batch column).
**Pending:** none; R10 will find further joint instruments where one PDF sits under two instruments.
**Source:** addendum 16 Part I; HP's portal reads (backlog, addendum 16 Appendix B).
*Dataset cross-check:* consistent, with two additions (`deposit_batches.csv`). BRN 2019-11-20: 61.19
and 61.21; 61.19 had been in force since 2016-12-16 and on 61.21 it is the
seventh deposit (EIF 2020-01-19 = + 60 days). IDN 2024-07-31: 61.21, 61.24,
61.27. KHM 2021-02-16: 61.21 and 61.24 -- and also 26.3 and 26.4. KHM
2016-10-17: 61.18, 61.19. PHL 2022-06-23: 61.24, 61.27. PHL 2012-04-17:
61.11 and 61.15 -- and also 78. Bangkok instruments: SGP 1995-12-29, IDN
1995-12-30 and PHL 1996-03-18 each on 60, 61.1 and 63.1. Overall 121 batches
cover 361 of 1,050 dated dyads (34%).

## 30. What a deposit date is

The chain runs from national issuance to a note from the Permanent Mission to the Secretariat's receipt stamp. Brunei on 61.18: issued 2013-02-20, notified 2013-03-05, stamped 2013-03-06. The Philippines on 61.18: 2013-10-14, 2013-11-07, 2013-11-12. Viet Nam on 61.18: 2012-10-12, 2012-10-24, 2012-10-29. The portal shows the stamp date on these. On an older record (Malaysia, 61.9) it shows the date written on the instrument. The recorded date therefore trails domestic completion by a few weeks, which is small against durations measured in months.
**Slot (proposed):** data section (what the dependent variable measures).
**Pending:** three full chains read so far; more will come with R10 (upload_ts bounds receipt for files uploaded after 2014).
**Source:** addendum 16 Part I; HP's portal reads (backlog, addendum 16 Appendix B).
*Dataset cross-check:* the stamp dates match the data: on 61.18 BRN 2013-03-06, PHL 2013-11-12, VNM
2012-10-29. 61.9/MYS is 2005-06-02 (backlog).

## 31. Removing ratification moves the delay (61.14)

The seventh package enters into force 90 days after signature for all signatories and lets a member submit its commitments later, with effect on submission. The drafters removed the consent step where members had been stalling; the lateness reappears at the next step, in the schedules.
**Slot (proposed):** design (where the delay goes when the consent step is removed).
**Pending:** the late submission of schedules is from the clause; no schedule dates are in the data.
**Source:** addendum 16 Part I; HP's portal reads (backlog, addendum 16 Appendix B).
*Dataset cross-check:* consistent. 61.14 is `auto_lapse` and outside the estimation sample; EIF
2009-05-26 is three calendar months (89 days) after signing on 2009-02-26.
The legacy file nonetheless carries six dated records on it (2009-04-02 to
2018-01-31) -- the same block that sits on 61.5 (duplicate-block validator).

## 32. The 1995 Bangkok package

At least five economic instruments were signed on 1995-12-15 under the same all-signatories clause: AFAS (61.1), the IP Framework (60), the protocol amending the Framework Agreement (63.1), and the protocols amending the CEPT and PTA agreements (62.1, 74.2). The last three set a deadline of 1996-01-01, 17 days after signing. Malaysia has no record on 60 or 63.1, both still not in force, and a notification dated 2002-03-22 on 61.1, which has been listed as in force since 1998-08-12. The legacy file recorded 1996-01-01 as the EIF of 63.1; it is the clause deadline. Viet Nam's "accession" on 63.1 is its protocol of accession to the parent agreement as amended, effective 1996-01-01: a new member bound itself to an amendment that has never entered into force for the original parties. Pending: what the Secretariat treated as the last instrument for AFAS in August 1998.
**Slot (proposed):** theory (a package signed on one day under one clause, with different fates).
**Pending:** what the Secretariat treated as the last instrument for AFAS in August 1998; 62.1 and 74.2 are master rows with no dyads (R10 targets).
**Source:** addendum 16 Part I; HP's portal reads (backlog, addendum 16 Appendix B).
*Dataset cross-check:* consistent. 60, 61.1 and 63.1 are all adopted 1995-12-15. 63.1: deadline 17
days -> 1996-01-01, which is the legacy `d_eif` (validator 1); status
not_yet_in_force; no record for MYS. 60: no record for MYS. 61.1: EIF
1998-08-12 = BRN's deposit date; MYS 2002-03-22 typed notification (registry:
unresolved). VNM on 63.1 (1995-12-15) is typed accession and resolved
`other_act`: the date stays on record, the dyad carries no event and sits
outside the pivotal set, so the pool reconciles (6 = 7 members at adoption
minus one).

## 33. State patterns

Indonesia is the last depositor on 61.3, 61.4, 61.8 and 61.9 and deposited after activation on six of the seven air-transport threshold protocols (all but 61.15). Malaysia is the holdout on 60 and 63.1 and, with Myanmar, on 61.7 (to be re-confirmed), and is the pivotal depositor on 61.11 and 61.27. Myanmar has no record on the last three air packages (61.21, 61.24, 61.27); its last deposit in that series is dated 2015-07-08. Replace these with the counts from `closers.csv` once it exists.
**Slot (proposed):** results (state-level patterns; hand to the member frailty discussion).
**Pending:** 61.7 holdouts to be re-confirmed; the counts below move with every instalment.
**Source:** addendum 16 Part I; HP's portal reads (backlog, addendum 16 Appendix B).
*Dataset cross-check:* counts from `closers.csv` (dates as recorded; ties counted for each member).
Last pivotal depositor on in-force unanimity instruments: IDN 14 (13 inside
the analysis window), THA 7, BRN 6, PHL 6, KHM 5, MYS 5, SGP 4, LAO 3, MMR 2,
VNM 2 -- 54 instruments with an ASEAN-internal pool. Activating (kth)
depositor on subset instruments: THA 8, MYS 5, MMR 4, BRN 3, PHL 3, VNM 3,
KHM 2, IDN 1, LAO 1, SGP 0. Post-activation deposits: IDN 25 (median 24.7
months after EIF), KHM 22, LAO 19, BRN 17, PHL 17, VNM 14, MYS 11, MMR 10,
THA 6, SGP 3. Against the entry: Indonesia closes 61.4, 61.8 and 61.9 (its
deposit date is the EIF date on each); on 61.3 its deposit (1999-12-07) is the
last in date order but falls after the listed EIF (1999-11-08), so
`closers.csv` names BRN (1999-08-02) there and the registry holds the dyad as
unresolved. Indonesia deposits after activation on 61.11, 61.18, 61.19,
61.21, 61.24 and 61.27 and is the sixth depositor on 61.15. Malaysia is the
kth depositor on 61.11 (sixth, 2010-01-06) and 61.27 (seventh, 2022-07-04,
after the cutoff). Myanmar has no record on 61.21, 61.24 or 61.27; its last
air-package deposit is 61.19 on 2015-07-08.
