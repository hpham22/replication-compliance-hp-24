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
