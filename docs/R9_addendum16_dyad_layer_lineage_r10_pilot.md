# R9 addendum 16 — dyad layer, lineage, anomaly registry, family descriptives, a full run, and the R10 pilot

Addendum to `data_repair_panel_construction_plan.md`, task R9. Paste as-is. Series order: base task, addenda 1–2, 3 consolidated, 4–15, 16 (this). Record it verbatim under `docs/` as with earlier addenda. Where it conflicts with an earlier addendum, this one governs; say so in the report.

**Context.** HP has pushed the template with the `instruments` sheet complete and `anomalous_dyads` and `eif_class_master` nearly complete. This addendum clears everything parked since addendum 15, asks for a full run on the new template, and asks for a status report and a small R10 pilot.

**IDs.** Every instrument ID in this document is a corpus ID (`instrument_id`) unless it is labelled "portal". Dates are ISO (YYYY-MM-DD). The template displays dates as month/day/year.

## Part 0 — Order of work

1. Snapshot and merge the template HP just pushed (continuity rules, addendum 10). Accept either `notes` or `dyad_note` as the header of column J on `anomalous_dyads` and normalise it to `dyad_note` in place.
2. Implement Parts A–I. Commit per part.
3. Run end to end: `00a` → `00c` → `00b` → `01`–`05`. Run the model scripts only if all hard gates are green. Model output is preliminary. Do not change the censoring cutoff (Part J).
4. Report as set out in Part K.
5. Then run the R10 pilot (Part L) and report it separately.

## Part A — ID discipline and note pointers

- Instrument keys are corpus IDs. Portal numbers belong only in `portal_id`. Appendix A lists the corpus-to-portal pairs confirmed so far. Save it as `data/crosswalk/portal_seed.csv` and check it against HP's `portal_id` cells: a disagreement is a review row and is never overwritten. Add `portal_detail_id` (the number in the portal's `/agreement/detail/<n>.html` URL) as a derived crosswalk field. It is the portal's stable key.
- Confirm the R0a relabel still holds: in the legacy file the 2006-12-08 block under "61.1" is 61.10 and the 2015-03-20 block under "61.2" is 61.20.
- HP's free-text notes contain pointers such as "Same as <ID>", "As <ID> but …", "Sibling of <ID>" and "Amends <ID>". In some families the number in the note is the portal number:
  - "56" and "56.1"–"56.9" on AFAFGIT rows and on AFAS rows mean corpus 53 and 53.1–53.9. Corpus 56 is the ASEAN Centre for Energy agreement.
  - "71"–"77", "74.1" and "74.2" mean corpus 70–76, 73.1 and 73.2.
  - "82"–"85" mean corpus 78–81.
  - Pointers in the 12.x, 32.x, 33.x, 52.x, 61.x and 63.x families are corpus IDs.
- Do not resolve a pointer by string match alone. Write `output/review/note_pointers.csv` with the row, the token, the target and title under the corpus reading, the target and title under the portal reading, and the resolution proposed by the rule above. Treat it as informational until HP confirms. "Same as" pointers are documentation; they never copy cell values.

## Part B — Class, sample composition and the template

- `eif_class` is read from the `eif_class_master` sheet only. For excluded rows HP also writes the class word in the notes column of `instruments`; that text is a human marker and is never parsed as the class. Consistency check: note text containing `auto_lapse` or `auto_deferral` on an instrument whose master class is blank or different goes to the review list.
- Twelve instruments should leave the estimation sample in this instalment. All are coded rat_type 1 in the legacy file.
  - `auto_lapse`: 61.10, 61.12, 61.13, 61.14, 61.16, 61.17.
  - `auto_deferral`: 61, 61.20, 61.22, 61.23, 61.25, 61.26.
  - 61.6 is also `auto_lapse` (fixed date) but was never in the dyad file.
- Report the composition before and after (instruments, dyads and events by effective rat_type) and the change in the rat_type 1 median duration. This is a reclassification, not a regression.
- Deferral extension. The decision is pending with HP; implement the switch with the default off. A pipeline option `include_deferral_extension` brings the six `auto_deferral` instruments back as rat_type 4 with `eif_trigger = fixed_date_individual`: the collective date is `d_sign + deadline_days`, a member's own notification or deposit is its event, and nobody is pivotal. It stays off in every headline model. With it on, re-estimate the main specification as one robustness column. Report how many dated dyads these six instruments carry.
- Reverse check: list master rows whose class is `deposit_*` but which have no rows in the dyad data, in `output/review/master_without_dyads.csv`. Known cases are 62.1 (Protocol to Amend the CEPT Agreement, 1995) and 74.2 (Protocol to Amend the PTA Agreement, 1995), both "Terminated" on the portal. These are R10 targets, not HP entry.
- Template fix. On row 99 (61.27) the `k_required` cell would not take the value 7. The legacy `rat_type` there is 3 and HP recodes it through `rat_type_corrected = 2`. Make sure the greying of `k_required` follows the effective type, `coalesce(rat_type_corrected, rat_type)`, and that no HP-input cell anywhere is protection-locked (addendum 4: conditional formatting only). Re-check the rows for 61.11, 61.15, 61.18, 61.19, 61.21, 61.24 and 61.27.

## Part C — The dyad layer

**Verified-absent precedence.** This mirrors addendum 14 Part B at dyad level. `rat_verify_flag = 1` with a blank `d_rat_verified` forces `d_rat_final = NA`. It never coalesces to the legacy date or to the cutoff placeholder. Guard: where the legacy value being overridden is a real date (not missing and not the placeholder), apply the override and also list the dyad on the review list as "verified-absent overrides a legacy deposit date".

**HP-added rows.** HP may append rows to `anomalous_dyads` for dyads the validator never flagged. Accept any instrument × member that exists in the panel. `issue` is free text on those rows.

**Backlog of HP's portal reads.** Appendix B holds 161 dyad records on 23 instruments that HP read from the Secretariat portal during the clause pass.
- Save it as `data/hp_inputs/dyad_backlog.csv` and ingest it as a second verified source.
- Precedence for `d_rat_final`: template entry (a row where HP has set `rat_verify_flag` or entered `d_rat_verified`), then backlog, then (later) an accepted R10 scrape, then legacy.
- Rows with `absent = 1` are verified-absent.
- Rows with `hold = 1` are not applied. They go to the review list for HP's one look.
- Where the template and the backlog disagree, the template wins and the pair is listed.
- Never write backlog values into HP-input cells.
- List every case where an applied backlog value differs from the legacy value.

**Resolved view.** Write `output/dyads_resolved.csv`: one row per dyad with the legacy, template and backlog values, the final value, the source that won, and the act type. HP uses it to spot-check. It replaces the earlier idea of a full dyads sheet in the workbook.

**Act type, interim.** Parse the text of `dyad_note` before the first ";": ratified → ratification, acceded → accession, notified → notification, approved → approval, accepted → acceptance. Backlog rows carry `act_type` directly. Notes that do not parse go on an informational list. When R10 runs, compare with the harvested "Document Type" and list disagreements.

**Accession-typed acts and the pool.** A dyad whose act is `accession` is outside the pivotal set under R6, even if the member had joined ASEAN before the adoption date. The open-club exception of addendum 13 is unchanged.
- Seed case 63.1: Viet Nam's record is its protocol of accession to the parent Agreement "as amended", dated the signing day. It is not a ratification of 63.1 and must not appear as a zero-duration event.
- Where `signatory_defined = 1` and `n_signatories` equals members at adoption minus the members whose act is an accession, treat the pool as reconciled. Print an informational line in place of the "should be rat_type 3" suggestion.

**Signing-day dates.** `d_rat_final = d_sign` is a review row with resolution values `default_suspected`, `other_act` and `genuine`. Seeds: 61.2/MMR and 61.4/MYS (not yet read), 63.1/VNM (`other_act`, resolved above).

**Deposit batches.** Derive `deposit_batch_id` for the same member depositing on the same `d_rat_final` on two or more instruments. No HP entry. Report the size distribution and the largest batches. A `joint_instrument` is the documented subset where one document covers several instruments. Seed: Brunei's instrument received 2019-11-20 covers 61.19 and 61.21.

## Part D — Anomaly registry, resolution codes and validators

- Create `data/anomaly_registry.csv` with columns `instrument_id`, `member` (blank for an instrument-level entry), `type`, `resolution`, `note`, `with_without`.
- Resolution codes: `source_error` (a source was wrong and has been corrected), `wrong_eif` (the recorded EIF was wrong and has been corrected), `practice_differs` (the depositary's practice departs from the clause; dates stand as sourced), `other_act` (the date belongs to a different legal act), `unresolved`.
- Carry existing review-list resolutions into the registry where they fit these codes.
- Seed rows:

| instrument | member | what | resolution | with_without |
|---|---|---|---|---|
| 61.1 | MYS | Instrument of Notification dated 2002-03-22, after EIF 1998-08-12; no document on the portal | unresolved | 1 |
| 61.3 | IDN | Deposit 1999-12-07, after the listed EIF 1999-11-08. No deposit in the legacy file is dated 1999-11-08, so the EIF date may be the wrong element | unresolved | 1 |
| 61.15 | | Clause says sixth instrument. EIF 2012-01-14 is the seventh stamped deposit (BRN 2011-11-14) plus 61 days; the sixth was IDN 2011-01-06. Receipt stamps checked on BRN, IDN, VNM | practice_differs | 1 |
| 61.18 | | Clause says sixth instrument. EIF 2014-01-11 is the seventh stamped deposit (PHL 2013-11-12) plus 60 days; the sixth was BRN 2013-03-06. Receipt stamps checked on BRN, PHL, VNM | practice_differs | 1 |
| 61.2 | MMR | Date equals the signing day (1997-12-15); no document on the portal | unresolved | 1 |
| 61.4 | MYS | Date equals the signing day (2001-12-31) | unresolved | 1 |
| 61.5 | | The legacy deposit block is identical to that of 61.14 (signed 2009) on all six dated dyads. HP's portal read differs: no record for LAO, MYS, MMR, SGP. Awaiting HP's re-read of portal 20.5 | unresolved | 1 |
| 61.7 | | The legacy deposit block matches that of 61.16 (signed 2010) on seven of eight dated dyads; the dates run 2011–2018 for a 2004 protocol. HP's portal read: no record for MYS and MMR. Awaiting HP's re-read of portal 20.7 | unresolved | 1 |
| 63.1 | VNM | Accession protocol to the parent agreement, dated the signing day | other_act | 0 |
| 67 | | CIL gives EIF 1988-06-19; the Secretariat gives 1988-07-22, which is PHL 1988-06-22 plus 30 days | wrong_eif | 0 |

- `04_robustness.R`: re-estimate the main specification excluding every instrument or dyad with `with_without = 1`.
- The threshold check will fail on 61.15 and 61.18 by design. Do not adjust `k_required` or any date. Pre- and post-activation status is always derived from `d_eif_final`.
- New validators:
  1. `legacy_eif_equals_deadline` (informational): legacy `d_eif` equals `d_sign + deadline_days` on a hard-deadline instrument. Expected on 61.2, 61.3, 61.4, 61.5, 61.7, 61.8, 61.9 and 63.1. For this clause family ("… which shall be done not later than <date>") the legacy file recorded the deadline as the EIF date, which is why `legacy_n_months` is negative there.
  2. Day-month swap test: for every review row caused by date ordering, test whether swapping day and month in either date resolves it, and say so in the review text. Known case: legacy `d_adopt` for 53.4 is 2001-08-04; the signing date is 2001-04-08.
  3. Every template date cell must be date-typed. A text-typed date is an error for that cell only: list the cell addresses, read nothing from those cells, and continue the merge with them treated as blank.
  4. Lapse arithmetic on excluded rows is informational only and must accept either N days or N/30 calendar months from signature. The Secretariat lists three calendar months on 61.12, 61.13, 61.14, 61.16 and 61.17.
  5. Duplicate deposit blocks: two instruments whose dated dyads coincide on five or more members, or on all of them. Where the two were signed within a year of each other this is informational (siblings ratified together; see batches in Part C). Where they were signed more than a year apart it is a review row. Known cases in the legacy file: 61.5 (2002) against 61.14 (2009), and 61.7 (2004) against 61.16 (2010). The dates fit the later instruments, so treat the legacy deposit dates on 61.5 and 61.7 as unverified until HP re-reads the portal.

## Part E — Lineage and source hierarchy

- Add `related_instrument` and `relation_type` to the `instruments` sheet, in place. They are optional HP input. Vocabulary: `amends`, `implements`, `succeeded_by`, `preceded_by`, `rival_to`, `sibling_of`, `pursuant_to`, `absorbed_into_external`. Separate multiple links with ";".
- Migration: parse lineage phrases in the notes ("Amends", "Implements", "Sibling of", "pursuant to", "successor", "Absorbed into … outside corpus") into proposed values in `output/review/lineage_proposed.csv`, resolving IDs under Part A. Promote them to the HP columns only when HP confirms. "Same as" is not lineage.
- Known lineages to check the parse against:
  - 12.1, 12.2, 12.3 amend 12.
  - 32.1 and 32.2 are `rival_to` each other and both are `succeeded_by` 32.4 (see case-illustrations entry 11).
  - 53.1–53.9 implement 53.
  - 61.2–61.5 and 61.7–61.27 implement 61.1; 61.6 amends 61.1 (if 61.6 is the 2003 Protocol to Amend AFAS, as its date suggests); 61.1 is `succeeded_by` 61.
  - 62.1 amends 62; 63.1 amends 63; 74.2 amends 74.
  - 73.1 and 73.2 amend 73; 73 is `absorbed_into_external` (APTERR 2011, outside the corpus).
  - 76 is `sibling_of` 75.
  - 78 is `pursuant_to` 80 (AADMER Art 20).
  - 71 is `succeeded_by` the 1983 AIJV and 1996 AICO agreements if they are in the corpus (resolve by title).
- Source hierarchy for every merge, now and in R10: Secretariat portal, then CIL, then the legacy file. CIL copies Secretariat records and occasionally introduces errors (see instrument 67).

## Part F — Descriptives (`01_descriptives.R`)

- Order every family table by `d_adopt`, never by ID. Instrument 61 is the 2020 successor and 61.1 is the 1995 founding agreement.
- AFAS track tag, derived from the title: `air` ("Air Transport Services"), `finance` ("Financial Services"), `general` otherwise.
- `output/tables/family_rule_sequences.csv`. For each `parent_family` with three or more instruments, in adoption order: ID, title, `d_adopt`, effective rat_type, `eif_class`, `k_required`, `eif_lag_clause`, `deadline_type`, `deadline_days`, `consent_act`, `inst_status`, months from adoption to EIF (or "never"), and a transition label against the previous instrument on the same track: `same`, `deadline_added`, `deadline_dropped`, `threshold_introduced`, `threshold_changed`, `threshold_dropped`, `ratification_removed`, `ratification_restored`. Fixtures to reproduce:
  - AFAS general track: unanimity with a hard deadline on 61.2, 61.3, 61.4, 61.7; `ratification_removed` at 61.10; lapse of time on 61.12, 61.14, 61.16; deferral on 61.22 and 61.25.
  - AFAS finance track: unanimity with a hard deadline on 61.5 and 61.9; `ratification_removed` at 61.13; lapse on 61.17; deferral on 61.20, 61.23, 61.26.
  - AFAS air track: unanimity with a hard deadline on 61.8; `threshold_introduced` at 61.11 (k = 6); `threshold_changed` at 61.19 (k = 7); k = 7 through 61.27.
  - AFAFGIT (53.x): unanimity throughout except 53.6 and 53.9 (k = 6).
- `output/tables/nyif_anatomy.csv`. For each instrument with `inst_status = not_yet_in_force`: size of the pivotal set, deposits within it, holdouts (ISO3 list), dormant accessions, years open at the cutoff, `deadline_type`, `deadline_days`, and an anatomy class: `single_holdout` (one missing), `minority` (two or more missing, at most a third of the pool), `split` (more than a third missing, at least two deposits), `neglect` (at most one deposit). Add a column for whether the instrument was in force at the analysis cutoff. Expected: twelve instruments (49, 52.12, 54, 60, 61.5, 61.7, 63.1, 70, 71, 73.1, 75, 76), all effective rat_type 1, three with a hard deadline (61.5, 61.7, 63.1). Report any departure.
- The theory cell from addendum 14 Part D changes: non-entry is confined to unanimity, but it is no longer confined to instruments without a deadline. Re-run the status crosstab and print both margins.
- `output/tables/deadline_outcomes.csv`. For every instrument with `deadline_type` hard or presumptive: `d_deadline` (anchor plus `deadline_days`), EIF, overshoot in months or "never", effective rat_type, family, track. Expected overshoots for the "not later than <date>" family: 61.2 +5.7 months, 61.3 +7.3, 61.4 +21.0, 61.8 +31.4, 61.9 +32.3; 61.5, 61.7 and 63.1 never.
- `output/tables/closers.csv`. For each in-force rat_type 1 instrument: the last pivotal depositor, its date, and the gap in months to the previous deposit. For each rat_type 2 instrument: the activating (kth) depositor and each post-activation depositor with its lag from EIF. Summarise last-depositor counts by member. For orientation only: in the uncorrected legacy file, without the twelve reclassified instruments, Indonesia is last on 13 of 54 completed unanimity instruments, Thailand on 9, the Philippines on 7, Malaysia on 6.
- Batch summary from Part C.
- Dormant accessions: tabulate accession acts on instruments that were not in force when the accession was made, by member and date.

## Part G — Models

No change to the headline specification. Add to `04_robustness.R`:
1. The anomaly exclusion of Part D.
2. Standard errors clustered by family (`parent_family`) alongside clustering by instrument.
3. A family-level random effect alongside the member frailty, if the model converges. Say so if it does not.
4. Batch sensitivity: keep one dyad per `deposit_batch_id` (the earliest-adopted instrument) and re-estimate.
5. The deferral extension switched on (Part B).
6. `avzcomplex` as a technicality control where it is available. State the subsample size.

## Part H — Coding memo additions (`docs/coding_memo.md`)

- Corpus IDs are the keys. Portal numbers appear only in `portal_id`.
- Protocols that serve a framework take the family's policy code: the SPS, insurance and customs protocols under AFAFGIT are 10; AFAS packages are 15 as a family, including the financial-services and air-transport packages, unless HP's `polcat_verified` says otherwise.
- `auto_lapse` covers entry into force on signature, on a fixed date, or N days after signature, with or without an undertaking to complete internal procedures, and with or without a clause on late submission of commitments. The portal shows these as "Not Required" or with no deposit trigger in the clause.
- `auto_deferral` is lapse of time plus individual deferred commencement for a member that notifies or deposits late. A late member's own act sets when it is bound. Nobody is pivotal.
- A sentence in which members "undertake to complete" internal procedures, with no date and no consequence, is not a deadline.
- The threshold is coded from the clause text even where depositary practice differed (61.15, 61.18).
- A deposit date is the Secretariat's date of record. Where the instrument carries a receipt stamp, that is the receipt date. On older, bulk-entered records it can be the date written on the document (61.9/MYS). The chain is national issuance, a note from the Permanent Mission, then the Secretariat's stamp; the three full chains read so far ran 14, 17 and 29 days.
- A deposit dated on the signing day may be a different legal act filed on the same page (63.1/VNM). Read the scan before calling it a default.
- On a never-in-force instrument, deposits are events, signatories with no record are censored at the cutoff, and accessions are dormant.
- Source hierarchy: Secretariat portal, CIL, legacy file.

## Part I — Case illustrations (append to `docs/case_illustrations.md` as entries 18–33)

18. **Conservation of Nature agreement, 1985 (70; portal 71).** Sixth-of-six unanimity with a 30-day lag, not in force after 41 years. Indonesia, the Philippines and Thailand ratified in 1986; Brunei, Malaysia and Singapore never did. This is a three-three split, not a minority veto. Viet Nam, Myanmar and Cambodia acceded in 1997–99; Laos did not. With six instruments on deposit the Secretariat still lists it as not in force, so accessions do not count toward the "sixth instrument of ratification". Depositary practice confirms the R6 pivotal-set rule. Admission packages were assembled member by member.
19. **Industrial cooperation pair: BAAIC 1981 (71; portal 72) and AIP 1980 (72; portal 73).** Same clause (fifth-of-five, 30 days), same five members, same drafters. AIP entered into force in 19 months. BAAIC received four ratifications within eight months and has waited on Singapore for 45 years. The rule was identical; the configuration of preferences decided the outcome. Under a subset rule BAAIC would have entered into force within a year, with Singapore outside. AIP's poor implementation record is a reminder that ratification is not implementation.
20. **Food Security Reserve family (73, 73.1, 73.2; portal 74, 74.1, 74.2).** The 1979 parent entered into force in ten months under five-member unanimity. The 1982 amending protocol drew one approval (Indonesia, 1983); the other four signatories never acted. Laos, Myanmar and Cambodia nonetheless acceded to it in 1997–99 as part of their admission packages, which shows accession was administrative. The 1997 second protocol entered into force on signature: ratification was dropped. The parent was later absorbed into APTERR, an ASEAN+3 instrument outside the corpus.
21. **Search-and-rescue siblings: aircraft 1972 (76; portal 77) and ships 1975 (75; portal 76).** The two oldest instruments in the corpus, both fifth-of-five, both never in force. Indonesia and the Philippines ratified the aircraft agreement on the same day in 1977. Indonesia ratified the ships agreement in 1976 and Thailand in 1994; that deposit, 18 years late on a dormant instrument, is genuine and should not be "corrected". Global regimes (ICAO Annex 12; SOLAS and the 1979 Hamburg Convention) made both redundant: external substitution as a cause of permanent non-entry. The depositary for each was a member's foreign ministry, and Singapore never ratified the instrument it holds.
22. **Organ-founding pair: AHA Centre 2011 (78; portal 82) and Centre for Biodiversity 2005 (79; portal 83).** Opposite rules for the same kind of instrument. The AHA Centre agreement required all ten notifications and entered into force in 29 months. The Biodiversity Centre agreement required six of ten ratifications and took 46 months. Both centres were operating before their agreements entered into force. The rule does not set the pace.
23. **AADMER 2005 (80; portal 84).** Tenth-of-ten with a 60-day lag, in force 2009-12-24 after 53 months. The clause counts accession toward the tenth instrument, so the R6 exclusion depends on the clause in principle. It is the parent of the AHA Centre agreement (Art 20). The last deposit in the legacy file is the Philippines on 2009-10-26; confirm against the portal.
24. **AATHP 2002 (81; portal 85).** Sixth-of-ten with a 60-day lag, in force 2003-11-25, 17.5 months after signing. Indonesia, the main source of the haze, has a legacy deposit date of 2015-01-20, more than eleven years after entry into force. The subset rule prevented a veto and activated the agreement without the state whose participation mattered most. Pair it with BAAIC: under unanimity one divergent state blocks everyone; under a subset rule it stays outside. Each rule moves the divergent state's leverage.
25. **AFAFGIT family (53 and 53.1–53.9; portal 56 and 56.1–56.9).** A 1998 parent (in force in 22 months) and nine protocols signed between 1999 and 2018 that took between 17 and 180 months to enter into force. Seven use all-parties unanimity. Protocol 1 (53.6, 2007) and Protocol 2 (53.9, 2018) use sixth-of-ten with a 60-day lag. The two fast unanimity protocols, insurance (53.4, 30 months) and customs transit (53.8, 48 months), were the operationally indispensable ones; the slow ones were technical. The two threshold protocols cover designations (routes, frontier posts) that early movers can operate among themselves. Protocols 3 and 4 share a signing date and an entry-into-force date. On Protocol 6 (53.7) nine members were in by July 2020 and Indonesia closed on 2022-12-06. Timor-Leste's accession to Protocol 6 is dated 2025-11-24.
26. **AFAS: three tracks, three responses to stalls (61.1–61.27; portal 20.1–20.27).** All packages began under one clause: deposit by all signatory governments by a calendar date.
    - General packages missed that date by 6, 7 and 21 months (61.2, 61.3, 61.4); the fourth (61.7, 2004) never entered into force. From the fifth (61.10, 2006) they enter into force 90 days after signature with no ratification trigger, and from the ninth (61.22, 2015) by deferral.
    - Financial-services packages: the second (61.5, 2002) never entered into force and the third (61.9, 2005) was 32 months late. The fourth (61.13, 2008) dropped ratification; it was signed while the third was still waiting and entered into force two months before it. Deferral follows from the sixth (61.20, 2015).
    - Air-transport packages: the fourth (61.8, 2004) was 31 months late. From the fifth (61.11, 2007) the rule is a threshold of six, from the eighth (61.19, 2013) seven.
    - The protocol signed on 2003-09-02 (61.6, by its date the Protocol to Amend AFAS) entered into force on a fixed date, 2004-12-31, with no ratification.
27. **Never-in-force instruments, updated.** Twelve instruments, all unanimity. Nine have no deadline; three had hard deadlines (61.5, 61.7, 63.1). The anatomies differ: a single holdout (71 Singapore; 60 and 63.1 Malaysia), a small minority (61.7 Malaysia and Myanmar, to be re-confirmed), splits (70), neglect (73.1), and substitution by a global regime (75, 76). Non-entry is confined to unanimity. It is not confined to instruments without a deadline.
28. **Clause and practice diverge (61.15, 61.18).** Both clauses say entry into force follows the sixth instrument. In both, the Secretariat held six stamped instruments (by 2011-01-06 and by 2013-03-06) and computed entry into force from the seventh, 61 and 60 days later. Receipt stamps on the sixth and seventh instruments and on Viet Nam's match the portal dates, so late receipt does not explain it. The next protocol (61.19) writes "seventh" into the clause. Unexplained by any document on the portal; a question for the Treaty Division.
29. **One document, several deposits.** Brunei's instrument received on 2019-11-20 ratifies both 61.19 and 61.21. It arrived three years after the first had entered into force and was the pivotal seventh deposit on the second. Same-day deposits by one member across instruments are common: Indonesia on 2024-07-31 (61.21, 61.24, 61.27); Cambodia on 2021-02-16 (61.21, 61.24) and 2016-10-17 (61.18, 61.19); the Philippines on 2022-06-23 (61.24, 61.27) and 2012-04-17 (61.11, 61.15). The 1995 Bangkok instruments (60, 61.1, 63.1) share Singapore 1995-12-29, Indonesia 1995-12-30 and the Philippines 1996-03-18. Dyads within a family are not independent.
30. **What a deposit date is.** The chain runs from national issuance to a note from the Permanent Mission to the Secretariat's receipt stamp. Brunei on 61.18: issued 2013-02-20, notified 2013-03-05, stamped 2013-03-06. The Philippines on 61.18: 2013-10-14, 2013-11-07, 2013-11-12. Viet Nam on 61.18: 2012-10-12, 2012-10-24, 2012-10-29. The portal shows the stamp date on these. On an older record (Malaysia, 61.9) it shows the date written on the instrument. The recorded date therefore trails domestic completion by a few weeks, which is small against durations measured in months.
31. **Removing ratification moves the delay (61.14).** The seventh package enters into force 90 days after signature for all signatories and lets a member submit its commitments later, with effect on submission. The drafters removed the consent step where members had been stalling; the lateness reappears at the next step, in the schedules.
32. **The 1995 Bangkok package.** At least five economic instruments were signed on 1995-12-15 under the same all-signatories clause: AFAS (61.1), the IP Framework (60), the protocol amending the Framework Agreement (63.1), and the protocols amending the CEPT and PTA agreements (62.1, 74.2). The last three set a deadline of 1996-01-01, 17 days after signing. Malaysia has no record on 60 or 63.1, both still not in force, and a notification dated 2002-03-22 on 61.1, which has been listed as in force since 1998-08-12. The legacy file recorded 1996-01-01 as the EIF of 63.1; it is the clause deadline. Viet Nam's "accession" on 63.1 is its protocol of accession to the parent agreement as amended, effective 1996-01-01: a new member bound itself to an amendment that has never entered into force for the original parties. Pending: what the Secretariat treated as the last instrument for AFAS in August 1998.
33. **State patterns.** Indonesia is the last depositor on 61.3, 61.4, 61.8 and 61.9 and deposited after activation on six of the seven air-transport threshold protocols (all but 61.15). Malaysia is the holdout on 60 and 63.1 and, with Myanmar, on 61.7 (to be re-confirmed), and is the pivotal depositor on 61.11 and 61.27. Myanmar has no record on the last three air packages (61.21, 61.24, 61.27); its last deposit in that series is dated 2015-07-08. Replace these with the counts from `closers.csv` once it exists.

## Part J — Cutoff

- Keep the analysis cutoff where it is and print its value in the report. The move to a refreshed cutoff happens once, after R10 coverage is declared complete.
- HP's verified columns and the backlog now hold dates later than the legacy cutoff of 2022-05-31. Examples: 53.7 EIF 2022-12-06; 61.27 EIF 2022-09-02 with deposits to 2026-03-27; Indonesia 2024-07-31 on 61.21, 61.24 and 61.27. They stay in the data. In analysis they are masked: a deposit after the cutoff is a censored dyad, and an EIF after the cutoff means the instrument counts as not yet in force within the window. Confirm that this masking exists for both `d_rat_final` and `d_eif_final` and report the counts.
- Timor-Leste has accession records dated 2025-11-24 on at least 53.7 and 61.1. No Timor-Leste dyad enters any risk set. R10 should harvest these records for a descriptive footnote.

## Part K — Report

1. **Template merge.** Snapshot name, cell-level diff summary, hard-gate results, and any HP-input cell that failed validation, with its address.
2. **Composition.** Instruments, dyads and events by effective rat_type before and after this instalment; counts by `eif_class` over all master rows; the list of instruments that moved.
3. **What is left for HP.** For each HP-input column on each sheet: filled, applicable, outstanding. List the outstanding cells by instrument, and separately what remains on `anomalous_dyads` and `eif_class_master`.
4. **Review list.** Counts by type; what is new since instalment 5; what this instalment resolved; a compact table of the items that need HP.
5. **Backlog.** Rows applied, rows that confirmed the legacy value, rows that changed it (table), rows on hold.
6. **Descriptives.** Paths of the new outputs, plus: median duration by rat_type, the free-riding share, the top of `nyif_anatomy`, `deadline_outcomes` and `closers`.
7. **Models.** Whether they ran. If they did: the H2 interaction estimate with instruments, dyads and events, labelled preliminary and under the current cutoff, and the six robustness columns of Part G.
8. **Task ledger.** Status of R0–R10 and of scripts `00a`–`05` (done, partial, blocked on HP, not started), and the next three jobs that need no HP input.
9. **Departures.** Anything in this addendum that could not be implemented as written, and why.

## Part L — R10 pilot

- **Purpose.** Test the scraper and the crosswalk on instruments HP has already read by hand, before any full scrape.
- **Source.** `https://agreement.asean.org`. A listing row carries the portal number, the title (linked to the text PDF under `/media/download/<YYYYMMDDhhmmss>.pdf`), place and date of signature, the entry-into-force clause quoted as text, the status (linked to `/agreement/detail/<n>.html`), and the EIF date. A detail page carries the "Instruments of Ratification" table: member, date, document type (linked to the instrument PDF).
- **Reachability.** Check first that the site can be reached from this environment. If it cannot, stop, say so, and propose the fallback: HP saves the pages locally and the parser runs offline. Do not work around a block.
- **Conduct.** Honour robots.txt. At most one request every two seconds. Cache raw HTML under `data/portal/raw/` with the fetch time. Never fetch a cached page twice in one run.
- **Scope.** The AFAS family (portal 20 and 20.1–20.27; detail IDs for 20.10–20.27 are in Appendix A) and the other instruments in Appendix B.
- **Harvest per instrument.** `portal_id`, `portal_detail_id`, title, text PDF URL, signature place and date, `eif_clause_text`, status text, EIF date.
- **Harvest per deposit.** Member, date, document type (→ `act_type`), PDF URL, and `upload_ts` parsed from the PDF filename.
- **Derive.** `joint_instrument` where one PDF URL appears under two instruments. `upload_lag_days = upload_ts − date`, an upper bound on receipt for files uploaded after 2014; earlier files were uploaded in bulk and are uninformative.
- **Acceptance.**
  1. Every Appendix B row with `basis = table` is reproduced exactly.
  2. Rows with `basis = notes` are compared and the differences listed.
  3. Scraped status and EIF date are compared with HP's `inst_status` and `d_eif_verified`, and the differences listed.
  4. `eif_clause_text` is captured for every pilot instrument.
- **Output.** `data/portal/pilot_instruments.csv`, `data/portal/pilot_deposits.csv`, `output/review/r10_pilot_mismatch.csv`. Nothing from the pilot is written into final values or into the template.
- **After the pilot.** The full scrape and its ingestion wait for HP's go-ahead. When it runs, `eif_clause_text` for every listed instrument lets the blank `eif_class` cells on the master be proposed by pattern, for HP to confirm ("N days after the date of signature" → `auto_lapse`; "the kth Instrument of Ratification" → `deposit_subset` with k; "all signatory governments" → `deposit_unanimous`), and instruments present on the portal but missing from the corpus, or the reverse, can be listed.

## Appendix A — Corpus-to-portal seed (`data/crosswalk/portal_seed.csv`)

`basis` is "HP paste" where HP supplied the portal row and "adoption-date match" where the pair was confirmed by matching the portal's signing date to the corpus adoption date.

```csv
instrument_id,portal_id,portal_detail_id,d_adopt,short_title,basis
53,56,,1998-12-16,ASEAN Framework Agreement on the Facilitation of Goods in Transit (AFAFGIT),adoption-date match
53.1,56.1,,1999-09-15,AFAFGIT Protocol 3 (road vehicle types and quantity),adoption-date match
53.2,56.2,,1999-09-15,AFAFGIT Protocol 4 (technical requirements of vehicles),adoption-date match
53.3,56.3,,2000-10-27,AFAFGIT Protocol 8 (sanitary and phytosanitary measures),adoption-date match
53.4,56.4,,2001-04-08,AFAFGIT Protocol 5 (compulsory motor vehicle insurance); legacy d_adopt 2001-08-04 is day-month swapped,adoption-date match
53.5,56.5,,2002-09-20,AFAFGIT Protocol 9 (dangerous goods),adoption-date match
53.6,56.6,,2007-02-08,AFAFGIT Protocol 1 (transit transport routes and facilities),adoption-date match
53.7,56.7,,2011-12-16,AFAFGIT Protocol 6 (railways border and interchange stations),adoption-date match
53.8,56.8,,2015-02-24,AFAFGIT Protocol 7 (customs transit system),adoption-date match
53.9,56.9,,2018-05-04,AFAFGIT Protocol 2 (frontier posts),adoption-date match
54,57,,1998-10-07,Protocol on Notification Procedures,HP paste
55,58,,1998-09-10,Agreement on the Recognition of Commercial Vehicle Inspection Certificates,HP paste
56,59,,1998-05-22,Agreement on the Establishment of the ASEAN Centre for Energy,HP paste
60,62,,1995-12-15,ASEAN Framework Agreement on Intellectual Property Cooperation,HP paste
61,20,,2020-10-07,ASEAN Trade in Services Agreement (ATISA),HP paste
61.1,20.1,,1995-12-15,ASEAN Framework Agreement on Services (AFAS),HP paste
61.2,20.2,,1997-12-15,Protocol to Implement the Initial Package of Commitments,HP paste
61.3,20.3,,1998-12-16,Protocol to Implement the Second Package,HP paste
61.4,20.4,,2001-12-31,Protocol to Implement the Third Package,HP paste
61.5,20.5,,2002-04-06,Protocol to Implement the Second Package on Financial Services,HP paste
61.6,20.6,,2003-09-02,Protocol to Amend AFAS (title inferred from the date; confirm),HP paste
61.7,20.7,,2004-09-03,Protocol to Implement the Fourth Package,HP paste
61.8,20.8,,2004-11-23,Protocol to Implement the Fourth Package on Air Transport Services,HP paste
61.9,20.9,,2005-04-06,Protocol to Implement the Third Package on Financial Services,HP paste
61.10,20.10,195,2006-12-08,Protocol to Implement the Fifth Package,HP paste
61.11,20.11,204,2007-02-08,Protocol to Implement the Fifth Package on Air Transport Services,HP paste
61.12,20.12,196,2007-11-19,Protocol to Implement the Sixth Package,HP paste
61.13,20.13,201,2008-04-04,Protocol to Implement the Fourth Package on Financial Services,HP paste
61.14,20.14,197,2009-02-26,Protocol to Implement the Seventh Package,HP paste
61.15,20.15,205,2009-12-10,Protocol to Implement the Sixth Package on Air Transport Services,HP paste
61.16,20.16,198,2010-10-28,Protocol to Implement the Eighth Package,HP paste
61.17,20.17,202,2011-05-04,Protocol to Implement the Fifth Package on Financial Services,HP paste
61.18,20.18,206,2011-12-16,Protocol to Implement the Seventh Package on Air Transport Services,HP paste
61.19,20.19,308,2013-12-20,Protocol to Implement the Eighth Package on Air Transport Services,HP paste
61.20,20.20,323,2015-03-20,Protocol to Implement the Sixth Package on Financial Services,HP paste
61.21,20.21,331,2015-11-06,Protocol to Implement the Ninth Package on Air Transport Services,HP paste
61.22,20.22,328,2015-11-27,Protocol to Implement the Ninth Package,HP paste
61.23,20.23,332,2016-06-23,Protocol to Implement the Seventh Package on Financial Services,HP paste
61.24,20.24,359,2017-10-13,Protocol to Implement the Tenth Package on Air Transport Services,HP paste
61.25,20.25,365,2018-11-11,Protocol to Implement the Tenth Package,HP paste
61.26,20.26,369,2019-04-05,Protocol to Implement the Eighth Package on Financial Services,HP paste
61.27,20.27,374,2019-11-15,Protocol to Implement the Eleventh Package on Air Transport Services,HP paste
62,64,,1992-01-28,Agreement on the CEPT Scheme for AFTA (inferred from its protocol series; confirm),adoption-date match
62.1,64.1,,1995-12-15,Protocol to Amend the CEPT Agreement,HP paste
63,63,,1992-01-28,Framework Agreement on Enhancing ASEAN Economic Cooperation,adoption-date match
63.1,63.1,,1995-12-15,Protocol to Amend the Framework Agreement on Enhancing ASEAN Economic Cooperation,HP paste
65,66,,1988-09-26,Agreement for the Establishment of the ASEAN Tourism Information Centre,HP paste
70,71,,1985-07-09,Agreement on the Conservation of Nature and Natural Resources,adoption-date match
71,72,,1981-06-18,Basic Agreement on ASEAN Industrial Complementation,adoption-date match
72,73,,1980-03-06,Basic Agreement on ASEAN Industrial Projects,adoption-date match
73,74,,1979-10-04,Agreement on the ASEAN Food Security Reserve,adoption-date match
73.1,74.1,,1982-10-22,Protocol to Amend the Agreement on the ASEAN Food Security Reserve,adoption-date match
73.2,74.2,,1997-07-23,Second Protocol to Amend the Agreement on the ASEAN Food Security Reserve,adoption-date match
74,75,,1977-02-24,Agreement on ASEAN Preferential Trading Arrangements,adoption-date match
74.2,75.2,,1995-12-15,Protocol to Amend the Agreement on ASEAN Preferential Trading Arrangements,HP paste
75,76,,1975-05-15,Agreement for the Facilitation of Search of Ships in Distress and Rescue of Survivors of Ship Accidents,adoption-date match
76,77,,1972-04-14,Agreement for the Facilitation of Search for Aircraft in Distress and Rescue of Survivors of Aircraft Accidents,adoption-date match
78,82,,2011-11-17,Agreement on the Establishment of the AHA Centre,adoption-date match
79,83,,2005-09-27,Agreement on the Establishment of the ASEAN Centre for Biodiversity,adoption-date match
80,84,,2005-07-26,ASEAN Agreement on Disaster Management and Emergency Response (AADMER),adoption-date match
81,85,,2002-06-10,ASEAN Agreement on Transboundary Haze Pollution (AATHP),adoption-date match
```

## Appendix B — Backlog of HP's portal reads (`data/hp_inputs/dyad_backlog.csv`)

`d_rat` is the portal's date for the member's act. `absent = 1` means the portal shows no record. `hold = 1` means do not apply; list for HP. `basis = table` means the row was transcribed from a portal table HP pasted in full; `basis = notes` means it was recorded from HP's reading during the clause pass.

```csv
instrument_id,portal_id,member,d_rat,act_type,absent,hold,basis,note
70,71,THA,1986-05-19,ratification,0,0,notes,
70,71,IDN,1986-07-10,ratification,0,0,notes,
70,71,PHL,1986-09-04,ratification,0,0,notes,
70,71,BRN,,,1,0,notes,no record; verified-absent
70,71,MYS,,,1,0,notes,no record; verified-absent
70,71,SGP,,,1,0,notes,no record; verified-absent
70,71,VNM,1997-07-03,accession,0,0,notes,dormant (instrument not in force)
70,71,MMR,1997-10-16,accession,0,0,notes,dormant (instrument not in force)
70,71,KHM,1999-04-30,accession,0,0,notes,dormant (instrument not in force)
70,71,LAO,,,1,0,notes,never acceded; no row expected
71,72,MYS,1981-09-29,ratification,0,1,notes,HP read 1981-09-29; legacy file has 1981-11-29; confirm on portal
71,72,PHL,1981-10-05,ratification,0,0,notes,
71,72,IDN,1981-11-13,ratification,0,0,notes,
71,72,THA,1982-02-24,ratification,0,0,notes,
71,72,SGP,,,1,0,notes,no record; verified-absent (sole holdout)
73.1,74.1,IDN,1983-09-19,approval,0,0,notes,sole approval
73.1,74.1,MYS,,,1,0,notes,no record; verified-absent
73.1,74.1,PHL,,,1,0,notes,no record; verified-absent
73.1,74.1,SGP,,,1,0,notes,no record; verified-absent
73.1,74.1,THA,,,1,0,notes,no record; verified-absent
73.1,74.1,LAO,1997-07-23,accession,0,0,notes,dormant
73.1,74.1,MMR,1997-07-23,accession,0,0,notes,dormant
73.1,74.1,KHM,1999-04-30,accession,0,0,notes,dormant
75,76,IDN,1976-08-10,ratification,0,0,notes,
75,76,THA,1994-08-02,ratification,0,0,notes,"18 years after signing; genuine, do not correct"
75,76,MYS,,,1,0,notes,no record; verified-absent
75,76,PHL,,,1,0,notes,no record; verified-absent
75,76,SGP,,,1,0,notes,no record; verified-absent
75,76,BRN,1996-09-11,accession,0,0,notes,dormant
75,76,VNM,1997-02-20,accession,0,0,notes,dormant
75,76,LAO,1997-10-16,accession,0,0,notes,dormant
75,76,MMR,1997-10-16,accession,0,0,notes,dormant
75,76,KHM,1999-04-30,accession,0,0,notes,dormant
76,77,IDN,1977-03-02,ratification,0,0,notes,same day as PHL
76,77,PHL,1977-03-02,ratification,0,0,notes,same day as IDN
76,77,MYS,,,1,0,notes,no record; verified-absent
76,77,SGP,,,1,0,notes,no record; verified-absent
76,77,THA,,,1,0,notes,no record; verified-absent
76,77,BRN,1996-09-16,accession,0,0,notes,dormant
76,77,VNM,1997-03-11,accession,0,0,notes,dormant
76,77,LAO,1997-10-16,accession,0,0,notes,dormant
76,77,MMR,1997-10-16,accession,0,0,notes,dormant
76,77,KHM,1999-04-30,accession,0,0,notes,dormant
53.5,56.5,IDN,2011-11-29,ratification,0,1,notes,HP read 2011-11-29; legacy file has 2003-08-29; confirm on portal
53.7,56.7,THA,2012-09-24,ratification,0,0,notes,
53.7,56.7,VNM,2012-12-12,acceptance,0,0,notes,
53.7,56.7,KHM,2013-10-17,ratification,0,0,notes,
53.7,56.7,MMR,2014-02-25,ratification,0,0,notes,
53.7,56.7,SGP,2016-02-19,ratification,0,0,notes,
53.7,56.7,LAO,2017-01-25,acceptance,0,0,notes,
53.7,56.7,PHL,2017-02-28,ratification,0,0,notes,
53.7,56.7,MYS,2017-08-22,ratification,0,0,notes,
53.7,56.7,BRN,2020-07-09,ratification,0,0,notes,
53.7,56.7,IDN,2022-12-06,ratification,0,0,notes,closer; = EIF
61.1,20.1,SGP,1995-12-29,ratification,0,0,notes,
61.1,20.1,IDN,1995-12-30,ratification,0,0,notes,
61.1,20.1,PHL,1996-03-18,ratification,0,0,notes,
61.1,20.1,VNM,1997-02-20,acceptance,0,0,notes,
61.1,20.1,THA,1997-07-30,ratification,0,0,notes,
61.1,20.1,BRN,1998-08-12,ratification,0,0,notes,= EIF
61.1,20.1,MYS,2002-03-22,notification,0,0,notes,after EIF; no document on portal; PENDING
61.1,20.1,LAO,1997-07-23,accession,0,0,notes,"pre-EIF, dormant to EIF"
61.1,20.1,MMR,1997-07-23,accession,0,0,notes,"pre-EIF, dormant to EIF"
61.1,20.1,KHM,1999-04-30,accession,0,0,notes,
61.2,20.2,MMR,1997-12-15,ratification,0,0,notes,date = signing day; no document on portal
61.2,20.2,MYS,1998-03-17,ratification,0,0,notes,
61.2,20.2,LAO,1998-06-26,ratification,0,0,notes,
61.2,20.2,BRN,1998-09-19,ratification,0,0,notes,closer; = EIF
61.3,20.3,BRN,1999-08-02,ratification,0,0,notes,
61.3,20.3,IDN,1999-12-07,ratification,0,0,notes,after listed EIF 1999-11-08; PENDING
61.4,20.4,MYS,2001-12-31,ratification,0,0,notes,date = signing day
61.4,20.4,IDN,2003-12-31,ratification,0,0,notes,closer; = EIF
61.5,20.5,LAO,,,1,1,notes,HP read: no record; legacy file has 2010-02-01; confirm on portal
61.5,20.5,MYS,,,1,1,notes,HP read: no record; legacy file has 2009-07-16; confirm on portal
61.5,20.5,MMR,,,1,0,notes,no record; verified-absent
61.5,20.5,SGP,,,1,1,notes,HP read: no record; legacy file has 2009-04-02; confirm on portal
61.7,20.7,MYS,,,1,0,notes,no record; verified-absent
61.7,20.7,MMR,,,1,0,notes,no record; verified-absent
61.8,20.8,IDN,2007-11-13,ratification,0,0,notes,closer; = EIF
61.9,20.9,MYS,2005-06-02,ratification,0,0,notes,scan confirms document date
61.9,20.9,IDN,2008-09-08,ratification,0,0,notes,closer; = EIF
61.11,20.11,SGP,2008-05-20,ratification,0,0,table,
61.11,20.11,MMR,2008-06-18,ratification,0,0,table,
61.11,20.11,LAO,2008-10-14,acceptance,0,0,table,
61.11,20.11,KHM,2009-03-25,acceptance,0,0,table,
61.11,20.11,THA,2009-07-24,ratification,0,0,table,
61.11,20.11,MYS,2010-01-06,ratification,0,0,table,sixth; pivotal
61.11,20.11,VNM,2010-06-15,approval,0,0,table,post-EIF
61.11,20.11,IDN,2010-10-26,ratification,0,0,table,post-EIF
61.11,20.11,BRN,2011-11-15,ratification,0,0,table,post-EIF
61.11,20.11,PHL,2012-04-17,ratification,0,0,table,post-EIF
61.15,20.15,MMR,2010-05-07,ratification,0,0,table,
61.15,20.15,MYS,2010-07-19,ratification,0,0,table,
61.15,20.15,VNM,2010-08-16,approval,0,0,table,stamp matches
61.15,20.15,THA,2010-11-20,ratification,0,0,table,
61.15,20.15,SGP,2010-11-22,ratification,0,0,table,
61.15,20.15,IDN,2011-01-06,ratification,0,0,table,sixth listed; stamp matches
61.15,20.15,BRN,2011-11-14,ratification,0,0,table,seventh listed; EIF computed from this; stamp matches
61.15,20.15,PHL,2012-04-17,ratification,0,0,table,post-EIF
61.15,20.15,LAO,2013-07-08,acceptance,0,0,table,post-EIF
61.15,20.15,KHM,2013-09-09,ratification,0,0,table,post-EIF
61.18,20.18,MMR,2012-05-23,ratification,0,0,table,
61.18,20.18,MYS,2012-10-12,ratification,0,0,table,
61.18,20.18,SGP,2012-10-23,ratification,0,0,table,
61.18,20.18,VNM,2012-10-29,acceptance,0,0,table,stamp 29 Oct 2012
61.18,20.18,LAO,2012-12-24,acceptance,0,0,table,
61.18,20.18,BRN,2013-03-06,ratification,0,0,table,sixth listed; stamp 6 Mar 2013
61.18,20.18,PHL,2013-11-12,ratification,0,0,table,seventh listed; EIF computed from this; stamp 12 Nov 2013
61.18,20.18,IDN,2014-06-05,ratification,0,0,table,post-EIF
61.18,20.18,THA,2015-02-06,ratification,0,0,table,post-EIF
61.18,20.18,KHM,2016-10-17,ratification,0,0,table,post-EIF
61.19,20.19,MYS,2015-01-26,ratification,0,0,table,
61.19,20.19,SGP,2015-05-26,ratification,0,0,table,
61.19,20.19,MMR,2015-07-08,ratification,0,0,table,
61.19,20.19,THA,2015-09-18,ratification,0,0,table,
61.19,20.19,VNM,2015-11-16,approval,0,0,table,
61.19,20.19,PHL,2016-10-07,ratification,0,0,table,
61.19,20.19,KHM,2016-10-17,ratification,0,0,table,seventh; pivotal
61.19,20.19,LAO,2017-04-25,acceptance,0,0,table,post-EIF
61.19,20.19,IDN,2019-01-07,ratification,0,0,table,post-EIF
61.19,20.19,BRN,2019-11-20,ratification,0,0,table,"post-EIF; one instrument covers 61.19 and 61.21; note dated 12 Nov 2019, received 20 Nov 2019"
61.21,20.21,SGP,2016-05-31,ratification,0,0,table,
61.21,20.21,MYS,2016-10-11,ratification,0,0,table,
61.21,20.21,VNM,2016-10-20,acceptance,0,0,table,
61.21,20.21,PHL,2017-02-28,ratification,0,0,table,
61.21,20.21,LAO,2017-03-14,acceptance,0,0,table,
61.21,20.21,THA,2017-04-26,ratification,0,0,table,
61.21,20.21,BRN,2019-11-20,ratification,0,0,table,seventh; pivotal; one instrument covers 61.19 and 61.21
61.21,20.21,KHM,2021-02-16,ratification,0,0,table,post-EIF
61.21,20.21,IDN,2024-07-31,ratification,0,0,table,post-EIF
61.21,20.21,MMR,,,1,0,table,no record; verified-absent
61.24,20.24,VNM,2018-11-26,acceptance,0,0,table,
61.24,20.24,SGP,2019-01-03,ratification,0,0,table,
61.24,20.24,MYS,2019-03-15,ratification,0,0,table,
61.24,20.24,THA,2019-06-26,ratification,0,0,table,
61.24,20.24,BRN,2020-08-24,ratification,0,0,table,
61.24,20.24,LAO,2020-12-08,acceptance,0,0,table,
61.24,20.24,KHM,2021-02-16,ratification,0,0,table,seventh; pivotal
61.24,20.24,PHL,2022-06-23,ratification,0,0,table,post-EIF
61.24,20.24,IDN,2024-07-31,ratification,0,0,table,post-EIF
61.24,20.24,MMR,,,1,0,table,no record; verified-absent
61.27,20.27,LAO,2021-01-08,acceptance,0,0,table,
61.27,20.27,SGP,2021-04-22,ratification,0,0,table,
61.27,20.27,VNM,2021-06-11,approval,0,0,table,
61.27,20.27,BRN,2021-10-29,ratification,0,0,table,
61.27,20.27,THA,2022-03-23,ratification,0,0,table,
61.27,20.27,PHL,2022-06-23,ratification,0,0,table,
61.27,20.27,MYS,2022-07-04,ratification,0,0,table,seventh; pivotal
61.27,20.27,IDN,2024-07-31,ratification,0,0,table,post-EIF
61.27,20.27,KHM,2026-03-27,ratification,0,0,table,post-EIF
61.27,20.27,MMR,,,1,0,table,no record; verified-absent
63.1,63.1,THA,1995-12-28,ratification,0,0,table,no document on portal
63.1,63.1,SGP,1995-12-29,ratification,0,0,table,
63.1,63.1,IDN,1995-12-30,ratification,0,0,table,
63.1,63.1,PHL,1996-03-18,ratification,0,0,table,
63.1,63.1,BRN,1999-06-14,ratification,0,0,table,
63.1,63.1,MYS,,,1,0,table,no record; verified-absent (holdout)
63.1,63.1,VNM,1995-12-15,accession,0,0,table,accession protocol to the parent Agreement as amended; not a ratification of 63.1
63.1,63.1,LAO,1997-07-23,accession,0,0,table,dormant
63.1,63.1,MMR,1997-07-23,accession,0,0,table,dormant
63.1,63.1,KHM,1999-04-30,accession,0,0,table,dormant
```

---

## Implementation notes (this repo)

Recorded 2026-11-29 with the merge of HP's seventh template instalment
(upload commit `e882792`). The Part K report is `output/instalment_report.md`
(written by `00d_instalment_report.R`).

### Where this addendum governs over an earlier one

* **Addendum 4, dyad level.** On `anomalous_dyads`, `rat_verify_flag = 1`
  with a blank `d_rat_verified` used to read "examined, nothing to change".
  It now reads verified-absent and forces `d_rat_final = NA`. The
  instrument-level pairs (EIF, termination, polcat) keep the instalment-5
  reading: a flag alone means examined and confirmed.
* **Addendum 4, date entry.** Dates typed as text used to be parsed. Now a
  date cell is read only if it is date-typed; anything else is listed by
  address and treated as blank (validator 3).
* **Addenda 3, 6 and 13, the R6 flag.** The flag was membership-based (the
  member joined ASEAN after adoption). An accession-typed act by a member
  already in ASEAN at adoption now carries it too. The open-club exception
  of addendum 13 is unchanged.
* **Addendum 3B and addendum 15F entry 15.** `eif_class` now decides sample
  membership: an instrument whose master class is not `deposit_*` leaves the
  estimation sample. The ATISA scope item is closed.
* **Addendum 13D.** `act_type` was an R10-only harvest with no HP entry. In
  the interim it is also read from `dyad_note` and from the backlog.
* **Addendum 14D.** The theory cell is replaced: non-entry is confined to
  unanimity, not to instruments without a deadline.
* **Addendum 15A.** `portal_id` was specified as an integer. Portal numbers
  carry decimals (20.10), so the column is a text id and the seed file is
  canonical where a numeric cell has lost its trailing zero.
* **Addendum 15C.** The Contractors Agreement contradiction (67) is resolved
  in the registry as `wrong_eif`.
* **Addendum 10B.** Template continuity is extended: HP's deletions are kept
  as well as HP's fills (`data/template_snapshots/hp_cleared_cells.csv`).
* **Addenda 1 and 14C.** The presumptive-deadline review flag no longer
  fires on the six `auto_deferral` instruments, which are outside the
  estimation sample.

### Departures

1. **Thirteen instruments leave the estimation sample, not twelve.** The
   twelve named ones and instrument 43, whose master class is `auto_lapse`
   (fixed-date EIF 2005-08-31). The class rule is applied uniformly. HP
   confirmed on 2026-11-29 that 43 stays out: "Yes, 43 should stay out of
   sample since it's an "auto_lapse"."
2. **Commit per part.** Parts A-E and J are implemented in one merge script
   and were committed together, with the Part A, C and D input files in
   their own commits. Parts 0, F, G, H and I each have a commit.
3. **Part G item 3.** `coxph()` accepts one frailty term and `coxme` cannot
   be installed here (CRAN is unreachable and there is no system package).
   The family and member random effects are fitted together in discrete time
   (`lme4`, cloglog hazard on the same yearly episodes). That model
   converged. The Cox version waits for `coxme`.
4. **Transition vocabulary.** Two steps have no label among the eight:
   lapse of time to deferral (61.20, 61.22) and participating-only to
   unanimity (32.3). They are labelled `same` and shown in the
   `class_change` column of `family_rule_sequences.csv`.
5. **Reverse check.** 62.1 and 74.2 are not listed in
   `master_without_dyads.csv`: their master class is blank and the check
   keys on a `deposit_*` class, as written. They will list once classed.
6. **71 and its successors.** Neither the 1983 AIJV nor the 1996 AICO
   agreement is among the titled corpus instruments (the master sheet
   carries no titles), so the link stays unresolved.
7. **Threshold check on 61.15 and 61.18.** The count check passes on both
   (the seventh deposit falls inside the tolerance window of the boundary).
   The lag check fails on both, which is the by-design failure the addendum
   describes; the review rows say so and cite the registry.
8. **Date cells.** No text-typed date was found. 115 date cells hold the
   literal text `NA` (114 in `d_adopt_confirmed`, one in `d_eif_verified`);
   these are read as blank and counted, not listed as errors.
9. **Numeric `portal_id` cells.** The cells for 61.10 and 61.20 read 20.1
   and 20.2. The seed's 20.10 and 20.20 are used; two informational rows.
10. **63.1/VNM.** Implemented as a general rule: a dyad-level registry entry
    resolved `other_act` keeps its date on record and carries no event.
11. **Descriptive tables and the cutoff.** Durations, the free-riding share
    and every model use the masked window. `closers.csv`,
    `deposit_batches.csv` and `dormant_accessions.csv` report dates as
    recorded and flag what falls after the cutoff, so that case entry 33 can
    be checked against them.
12. **Estimation sample used by the models.** The models keep rows that have
    the adoption-year divergence score. Counts of instruments, dyads and
    events are reported for those rows, not for the sample before listwise
    deletion.
13. **A defect in the in-place updater, found and fixed in this instalment.**
    On a second run it refilled eleven master `rat_type` cells HP had
    cleared. The template was restored from the pre-run snapshot before
    anything was committed, and cleared cells are now recorded so they are
    never patched again.
14. **Output encoding.** CSV and text outputs are now written as UTF-8.
    Earlier runs in this environment escaped non-ASCII characters as
    `<U+00A0>` and the like.

### Things the data showed that the addendum did not expect

* Validator 1 fires on fourteen instruments: the eight expected and six of
  the 180-day cap family (23, 24, 32, 32.4, 33, 38.3).
* A fourth signing-day date: 61.12/MYS, 2007-11-19, from the legacy file, on
  a class-excluded instrument.
* Two batches are wider than case entry 29 lists: Cambodia 2021-02-16 also
  covers 26.3 and 26.4; the Philippines 2012-04-17 also covers 78.
* The master note on row 76 reads "Absorbed into APTERR (outside corpus)".
  The known lineages give that to 73. It is listed for HP's look in
  `lineage_proposed.csv`; the note may sit on the wrong row. (HP replied on
  2026-11-29; see the last section.)
* On 61.3 Indonesia's deposit is last in date order but falls after the
  listed EIF, so `closers.csv` names Brunei there (registry: unresolved).

### Part L: outcome of the R10 pilot (as reported on 2026-11-29)

*This block is the record of the first report. The two sections after it say
what has changed since: the hold and the first corrections to the script
(2026-11-29), then the lifting of the hold and the pilot's run on the real
portal (2026-12-03).*

* **Reachability check, 2026-11-29:** one request for
  `https://agreement.asean.org/robots.txt`. The environment's outbound proxy
  refused the connection (`403`: no rule or network setting allows this
  host). The site cannot be reached from this environment.
* **The pilot was stopped there.** No other route was tried, no page was
  fetched, and no pilot output was produced or simulated:
  `data/portal/pilot_instruments.csv`, `pilot_deposits.csv` and
  `output/review/r10_pilot_mismatch.csv` do not exist.
  `output/review/r10_pilot_status.txt` records the outcome.
* **Fallback, as the addendum names it:** HP saves the pages locally and the
  parser runs offline. `data/portal/raw/README.md` says which pages and how
  to name them; `data/portal/pilot_scope.csv` lists the 36 pilot instruments
  (28 in the AFAS family, 23 in the backlog, 18 with a known detail-page id);
  `Rscript r10_portal_pilot.R --offline` then parses them and runs the four
  acceptance tests.
* **State of the parser:** `r10_portal_pilot.R` implements the conduct rules
  (robots.txt, one request per two seconds, raw HTML cached with its fetch
  time, no page fetched twice), the per-instrument and per-deposit harvest,
  `joint_instrument`, `upload_lag_days` and the acceptance tests. It was
  written from the addendum's description of the pages and has not read a
  real page. Its code paths were exercised on made-up pages outside the
  repository; that shows the script runs, not that it reads the portal
  correctly. The listing URL pattern is also unknown until first contact.

### After the report: HP's replies of 2026-11-29, and the portal hold

The instalment report closed with three questions to HP:

1. Should 43 stay out of the sample? It leaves only because its master class
   is `auto_lapse`.
2. Does the "Absorbed into APTERR" note on master row 76 belong on 73? The
   known lineages give it to 73.
3. For the pilot: will HP save the pages, or allow the host?

HP's replies, verbatim:

> 1. Yes, 43 should stay out of sample since it's an "auto_lapse".
> 2. 76 in the current dataset, but could be 73 on portal_id. I cannot check
>    this yet, since the ASEAN official database has been hijacked.
> 3. Remind of what this pilot is about, and the nature of my task in
>    relation to your two questions.

Replies 1 and 2 are kept in `data/hp_inputs/hp_replies.csv`, which the merge
reads. The second sentence of reply 2 is stored there a second time, as the
row `portal_state`, because the hold rested on it: HP said it once. Reply 3
is HP's own request, not an answer; it is not in the file. A reply changes
no value by itself.

**43.** Confirmed out. No number moves: the class rule had already excluded
it. The merge log's departure line now cites the reply.

**The note on master row 76.** Untouched. The note stays where HP typed it,
no `absorbed_into_external` link is promoted, and the reply is shown beside
the proposal in `output/review/lineage_proposed.csv` (column `hp_reply`).
What the files already hold:

| corpus ID | instrument | portal number (HP's `portal_id` cell) |
|---|---|---|
| 72 | Basic Agreement on ASEAN Industrial Projects, 1980 | 73 |
| 73 | Agreement on the ASEAN Food Security Reserve, 1979 | 74 |
| 75 | Search-and-rescue agreement for ships, 1975 | 76 |
| 76 | Search-and-rescue agreement for aircraft, 1972 | 77 |

HP's own note on master row 73 already records the absorption into APTERR,
and the known lineages of Part E give it to corpus 73. Read as portal
numbers, 73 is the Industrial Projects agreement and 76 the ships agreement.
No portal number on file is three below its corpus ID; where the two differ
by three (corpus 53 to 56, portal 56 to 59) the portal number is the higher
one. HP's `portal_id` cells and the seed agree on every one of these pairs.

What this adds up to: on what is on file the note fits corpus 73 (portal 74)
only, and that row already carries it. Neither corpus 76 (the aircraft
agreement, portal 77, as HP's own note on row 75 says) nor portal 73 (the
Industrial Projects agreement) is the Food Security Reserve. The files
already identify the instruments, so the item did not strictly need the
portal; HP chose to check there first. What closes it: HP confirms, then
either clears the note on row 76 or says it stays. (On 2026-12-03 the
listing itself was read: see the last section.)

**The portal.** HP's words name "the ASEAN official database"; this record
reads them as the agreements portal (`agreement.asean.org`), where the check
HP mentions would be made. The pilot was put on hold:
`data/portal/HOLD.txt`. While that file existed `r10_portal_pilot.R` made no
request, whatever flag it was given, and read a saved page only if its
capture date on record (the script's own fetch log, or
`data/portal/raw/_provenance.csv` for a hand-saved page) was before the
hold. Only HP lifts a hold. HP's report of the hijack was not checked from
the build environment, which could not reach the host at the time.

**The report's third question** (will HP save the pages, or allow the host?)
was overtaken by the hold. Reply 3, HP's request for a reminder of what the
pilot is and what HP's part in it is, was answered in conversation; the
short version is in `data/portal/raw/README.md`.

**What waits on the portal.** `output/review/waiting_on_portal.csv`, built by
the merge from what it can derive from the data (it is not a list of
everything). Five groups: A, single records wanted from the portal (the
backlog's holds, the re-reads of whole tables, unresolved registry entries,
signing-day and cutoff-day dates, undated deposit records, the two closing
deposits, the coverage gap, seed pairs to confirm, the note on row 76, an
unconfirmed termination); B, the pilot; C, what the full scrape is to bring;
D, HP's EIF and clause passes, which use the portal only in part; E, two
open items the portal cannot settle (61.1/MYS and 61.2/MMR: HP's read is on
file and found no document there). A column `who` says whose task a row is,
in the same words as `needs` on the review list; another says where CIL or
the treaty text serves as well. The rows are not additive: one portal page
can settle several. Counts are in section 10 of the instalment report.

**Two review rows added, one closed.**

* Added: a closing deposit that an examined EIF implies but the file does
  not hold. Class `deposit_unanimous`, EIF examined by HP, nine of ten pool
  deposits on file and all on or before the EIF: 7/MYS (EIF 2025-07-31) and
  33.8/KHM (EIF 2023-01-10). Both fall after the cutoff, so no model changes
  before the cutoff refresh. `closers.csv` shows the ninth depositor on each
  (Singapore, Laos) and now says in a `note` column that a pool deposit is
  not on record, so the member shown may not be the closer; state counts
  taken from the as-recorded column include these two. The rule lists a case
  only where HP's own entries leave no other reading; where pool deposits lie
  after the EIF (43.12, 43.13) nothing is implied.
* Closed: the "Flight Crew Licensing MRA: no confident ID match" seed row.
  52.12 carries that name, `not_yet_in_force` and its status source.

**First corrections to `r10_portal_pilot.R` (2026-11-29).** A review of the
script against made-up pages found faults. None had touched any data,
because the pilot had not run. Corrected then:

* Offline is now the default and `--online` the only mode that makes a
  request. Any other argument stops the script, so a mistyped flag cannot
  reach the portal.
* A "no record" row of the backlog agrees only on a page whose deposit table
  was read under its heading and shows at least one member's row. Before, an
  unreadable or empty page confirmed every "no record" row, which on 61.5 and
  61.7 is every backlog row.
* The script no longer stops with an error when only listing pages, or only
  detail pages, are present.
* Detail-page ids: the crosswalk now also takes them from HP's
  `inst_status_source` cells. 32 of the 36 pilot instruments have one on file
  (18 before); only portal 56.5, 56.7, 20 and 20.6 are missing.
* Test 1 compares the document type as well as the date, reports a second
  row for one member, and reports portal rows that HP's pasted table lacks. A
  Timor-Leste row is listed, not failed.
* Test 3 compares in both directions and lists the portal's value where HP's
  cell is blank. The EIF date is never taken from a date quoted inside the
  clause.
* A listing row is matched on the detail-page id where one is on file, and
  the portal number printed on the page is compared with the one on file, so
  the crosswalk is tested directly. A page whose title belongs to another
  instrument is reported and not used.
* robots.txt: wildcards, end anchors, Crawl-delay, a byte-order mark and
  CR-only line ends are handled; an HTML page served in its place stops the
  run.
* A refusal, a throttle or a time-out at any point ends the requests of that
  run. Redirects are followed only inside the host, one polite request per
  hop. A page that does not look like a portal page is not cached under the
  expected name. Every request is logged.
* The capture date of a hand-saved page comes from `_provenance.csv`, since a
  file's time stamp does not survive an upload.
* The status file no longer erases an earlier record:
  `output/review/r10_pilot_log.txt` keeps every state reported, and the
  status line gives a verdict per test.
* The addendum-9 check is coded: `consent_act` against the portal's record
  type, for information.

At that point `tests/test_r10_pilot.R` ran 82 checks on made-up pages with
no network request, and the address of the listing pages was not known. Both
have moved on: see the last section.

**Noticed in passing, for HP (nothing changed).**

* The master note on 81 (AATHP) says "In force 15.5 months after signing".
  15.5 months is the time from signing (2002-06-10) to the sixth deposit
  (Thailand, 2003-09-26); the entry into force follows 60 days later
  (2003-11-25), at 17.5 months, which is what case entry 24 says. The note
  measures to the deposit that triggered the clause, not to the EIF.
* 43.12 and 43.13 are in the estimation sample as `deposit_unanimous` on the
  code prefill. Their EIF on file is 2007-03-08, 90 days after signing, and
  all five deposits on each are later, which is what entry into force by
  lapse of time looks like. 61.10 was signed the same day (2006-12-08), has
  the same EIF, and HP has already classed it `auto_lapse` with the EIF
  examined. The review list prints another lead for the same two
  instruments (reading the EIF as 2007-08-03, a day-month swap); that reading
  would still leave Indonesia's 2010 deposit after the EIF, so the lapse
  reading is the stronger one. Both are on the review list (pivotal deposits
  after the EIF under unanimity). Their class is HP's call.

### 2026-12-03: the hold lifted, and the pilot's run on the portal

**HP, 2026-12-03:** "Back to work. The official ASEAN database is functional
now." The hold was lifted on HP's word (`data/portal/HOLD.txt` removed; the
reply is in `hp_replies.csv`). The period from 2026-11-29 until the hold was
lifted stays on record in `data/portal/suspect_windows.csv`: a page captured
inside it is never read, and while it is on file a page without a capture
date is not read either. Neither of HP's two reports about the portal was
checked from the build environment.

**Reaching the portal.** The first reachability check was again refused by
the build environment's own proxy. HP then allowed the host
`agreement.asean.org` for the environment. No other route was tried at any
point.

**What was asked of the site.** 59 requests, all on 2026-12-03, at least two
seconds apart, no page repeated, each in `data/portal/raw/_fetch_log.csv`:
robots.txt once per run, three times in all (the site has none: HTTP 404, so
no rule applies);
the site root once (set aside: it is a shell); the 18 listing pages; the 36
detail pages of the pilot's instruments; the portal's explanatory notes. The
notes carry no restriction on access. They say the instruments are listed
"from the most recent to older" under each pillar and grouped by subject.

**What the first real pages changed in the script.**

* The listing is not in the root page: the root's script loads it from
  `/search/ajax_list_data/<n>.html`. The online mode asks for those pages
  (the last page from the pager) and no longer for the root.
* A listing row is read by the table's grid: the title spans two columns, a
  sub-instrument's row carries its number in the first of them, a terminated
  instrument has no link to a detail page. The clause is the column headed
  "Ratification/Acceptance/ Notification"; the EIF date stands in the status
  cell after the status.
* The number a row prints is its place in today's listing, not a key. Rows
  are matched on the detail-page id, else on the title together with the
  signature date. The printed number is compared and reported.
* A detail page's own title is in a commented-out block of its source, with
  the signature date, clause, status and EIF date; each listing row carries
  its deposit list in a comment too. Both are read as a second witness: they
  confirm whose page a page is and are compared with the visible cells. The
  acceptance tests read the visible table and cells.

**Two parser faults the real pages exposed, both corrected before the
results below.** They were found by setting the portal's two renderings of a
record side by side, and by reading the mismatch list against the raw pages.

1. On listing pages where most entries of the clause column say only "Not
   Required", the column was taken for a date column. The clause came out
   empty and a date quoted inside a clause ("not later than 1/01/1996") was
   read as the EIF date (63.1, 70). A column headed by the acts is now the
   clause column whatever its cells hold.
2. Titles were matched one way only, so a short title on file claimed every
   longer title that contains it ("ASEAN Framework Agreement on Services"
   sits inside the title of each of its protocols), and where the title on
   file is a short form (61.13) a sibling with the fuller title won. A title
   is now matched together with the signature date; where no date can be
   compared the fit must hold both ways; AFAS, CEPT and AFTA are read as the
   names they stand for.

**How the requests were sent.** 56 of the 59 were sent by three runs of the
online mode. Three were sent outside a run, by direct calls of the script's
fetch function while the layout was being learned: listing page 1, detail
page 331 and the explanatory notes. They kept every numeric rule and are on
the log, but they did not pass the online mode's opening checks. This is
recorded in `data/portal/raw/README.md`, and the script's header now forbids
it. The status log's line of 08:27:34Z says "BLOCKED" where the site had in
fact answered (the root is a shell); that wording is corrected in the script,
and the log is left as written.

**The results** (re-derived offline from the cached pages after every
correction; `output/review/r10_pilot_status.txt`, `r10_pilot_checks.csv`,
`r10_pilot_mismatch.csv`; section 11 of the instalment report). All 36 pilot
instruments have a listing row and a usable detail page; 307 deposit records.

| test | result |
|---|---|
| 1. The 80 records HP transcribed from pasted tables | reproduced exactly: 156 comparisons (76 dates, 76 document types, 4 "no record") agree |
| 2. The 81 records from HP's notes | 137 comparisons agree, 3 differ; 65 lines are shown for information (64 portal rows for members the notes do not cover, 1 empty Document Type cell) |
| 3. Status and EIF date against HP's entries | 57 comparisons agree, none differs; 15 lines are shown for information (13 statuses HP left blank, 2 EIF dates HP has not examined) |
| 4. Clause text | captured for all 36 |

The three differences of test 2: 53.5/IDN (the portal shows 2003-08-29, HP's
note 2011-11-29); 61.2/MYS (the portal's document type is "Instrument of
Notification", HP has ratification); 61.5/SGP (the portal shows a deposit of
2002-09-25, HP read no record). 61.2/MMR has an empty Document Type cell on
the portal, as HP's note says.

The backlog's five holds, set beside the portal: 71/MYS agrees with HP's read
(1981-09-29); 53.5/IDN with the legacy file (2003-08-29); 61.5/LAO and
61.5/MYS with HP's read (no record); 61.5/SGP with neither (2002-09-25). The
legacy file's three dates on 61.5 are the same members' records on the
portal page of 61.14, which is where the registry's duplicate-block entry
points. Nothing was decided or applied.

The crosswalk: 35 of the 36 pilot rows print the portal number on file.
Corpus 70 prints 70 where the file has 71, and corpus 69 (outside the pilot)
prints 71 where the file has 70: two instruments signed the same day carry
each other's number on file. The pages cannot say whether the portal
exchanged the rows or the file had them crossed. Beyond the pilot, all 128
instruments on file were found on the listing by detail-page id or by title
with signature date; for the 64 without a portal number on file the listing
gives one, with a detail-page id (`data/portal/pilot_listing_inventory.csv`:
proposals, not checked by hand, and not written into the template).

The joint instrument on file (Brunei, 61.19 and 61.21, 2019-11-20): the two
rows link to files at different addresses, uploaded 2 min 43 s apart. Whether
they are one document cannot be told from the addresses; the files were not
fetched.

**The independent check of the run.** Three reviewers worked from the cached
pages, without the network. Two re-read all 54 pages with parsers of their
own (three readings in all) and recomputed the four tests: every date,
member, document type, link, status and count of the pilot's files agreed,
and no test result was wrong. They found 30 points; none changed a test
result. Corrected since:

* The pages are UTF-8 and declare no character set; they were being read as
  Latin-1, so an apostrophe in one clause (61.20) and in one title came out
  as three wrong characters. The encoding is now stated.
* The date beside a "Terminated" status is kept apart and not taken for the
  EIF date (it may be the termination date).
* Every row's commented-out "Detail" cell names its detail page, also for the
  48 rows whose status is not linked; that id is kept in a column of its own.
* Titles: a supplementary or amending instrument signed the same day is no
  longer taken for its parent, nor a numbered protocol for its sibling;
  without a signature date the words must be the same; a title that differs
  only by a space is the same title (43.13, 67); of two rows that carry one
  instrument's title the closer one keeps it.
* A page carries a test only if something confirms whose page it is, and a
  listing row carries tests 3 and 4 only if its title and signature date
  confirm it.
* Conduct: a page is cached under a name only if it says it is that page (a
  detail page through the feed link in its source); the saved first listing
  page is read for its pager only if it may be read; the record files are
  read before the first request; any early stop starts the one-hour wait;
  only a 403 or 407 on the proxy's CONNECT counts as the environment's
  refusal; the gap across runs counts from the end of the logged second; a
  fragment does not make a new address; the repository's hold and period
  files are found from where the script lies; a hand-saved page dated the
  day the hold was lifted is not read; the fetch log records the User-Agent.
* The status line counts comparisons, names the records, and says what is
  only shown.

`tests/test_r10_pilot.R` then ran 247 checks on made-up pages in the portal's
real layout, with no network request.

**Not known from the pilot, for the full scrape.** How the portal shows a
detail page with no deposit at all (none of the 36 has an empty table; 50
linked rows of the listing have an empty deposit list). How parties that are
not among the eleven states are to be recorded (76 list items under the
Treaty of Amity and Cooperation rows). Whether the commented-out "Detail"
link may be followed for the 48 rows without a visible one (six of them are
instruments on file: 32.1, 32.2, 62, 62.1, 74, 74.2). Two AFAS-family rows on
the portal are not on file: 20.28 (Twelfth Package, Air Transport, signed
2022-10-17) and 20.29 (Ninth Package, Financial Services, signed 2026-04-09).

**The note on master row 76, on the listing itself.** As read on 2026-12-03:
portal 73 is the Basic Agreement on ASEAN Industrial Projects (corpus 72);
portal 74 the Agreement on the ASEAN Food Security Reserve (corpus 73);
portal 75 the Agreement on the ASEAN Preferential Trading Arrangements
(corpus 74); portal 76 the search-and-rescue agreement for ships (corpus 75);
portal 77 the one for aircraft (corpus 76). The file's pairs for 72 to 77
stand. The Food Security Reserve is portal 74, corpus 73. The item is still
HP's to close.

**The coverage gap near portal 59 to 62, on the listing itself.** Portal 60
is the Memorandum of Understanding on ASEAN Sea Turtle Conservation and
Protection (signed 1997-09-12) and portal 61 the Basic Agreement on the ASEAN
Industrial Cooperation Scheme (signed 1996-04-27, terminated). Master rows
57, 58 and 59 are an MoU of 1997, a Ministerial Understanding of 1997 and an
Agreement of 1996 (the master sheet has no titles for them). By document
type and year, 57 and 59 have portal entries and 58 has none. This is a
reading for HP to confirm, not an entry.

**Nothing from the pilot was written into final values or into the
template. The full scrape waits for HP's go-ahead.**

### 2026-12-04: the second independent check, and what it changed

**What was checked.** The corrections made after the first check, and the
corrections to the merge and the report, by two reviewers working without the
network and without changing the repository. The reviewer of the results
finished on 2026-12-03. The reviewer of the conduct code ran all its
experiments that day and was cut off by a usage limit before it reported; its
part is at the end of this section.

**The results stand.**

* The first reviewers' own parsers, run again, agree with every cell of the
  deposit file and of the instrument file. The deposit file is byte for byte
  the file of the first run. Every count of the status line re-derives from
  the result files, and an offline run in a copy reproduces all result files.
* All 128 matches of a listing row to an instrument on file were read one by
  one: all are right (116 with the same title and date, 2 that differ by a
  space, 10 where the title on file is a short or inferred form). None of
  the 136 unmatched rows is an instrument on file.
* Of the 17 earlier findings it re-checked, 13 were fixed and 4 partly: the
  title rules (corrected below), the id in the commented-out cell (now
  compared; whether to follow it is HP's), the empty deposit table (cannot
  be learned without a request), and the two open decisions listed below.
* The merge and report corrections changed no value: the final dataset is
  identical, and among the tables only `closers.csv` gained its note column.

**Twelve further points, none of which changes a result.** Seven concern
cases that do not occur on today's listing and were built to break the rules;
five are notes. Corrected:

* *A wrong id on file.* A row reached through an id on file is the
  instrument's row only if no other row carries the closer title, and the
  same holds for that row's page. (Built with corpus 29 and 30, signed the
  same day: the title on file of 30 stands inside the title of 29.)
* *A page under the wrong name.* A saved page must say the id its file is
  named after (the feed link in its source). A listing row vouches for the
  page it names only when nothing on the page speaks against the instrument:
  a page whose own source gives another title, another kind of instrument or
  another signing day is not used.
* *A heading without a date.* It no longer confirms an instrument whose
  title the listing also shows on a row signed another day. Today there are
  three such pairs: the ASEAN Agreement on Customs (1997, terminated; 2012,
  corpus 24), the ASEAN Petroleum Security Agreement (1986, terminated; 2009,
  corpus 31), and the Framework Agreement on Mutual Recognition Arrangements
  (1998, corpus 52; 2025, not yet in force). Of a title read twice on a page,
  the copy with a date counts.
* *Kind words.* They are read by their stem ("Protocol to Amend" is
  "Protocol Amending"); a number is a number however written (Ninth, 9, IX);
  the first of a series may be written without its number; an addendum, an
  annex, an extension, a supplemental instrument and an "instrument of ..."
  are kinds of their own. A title on file of fewer than three words (corpus
  24 and 46) is never read as a short form of a longer one.
* *The id in a row's commented-out cell* is compared with an id on file, so
  that a terminated instrument whose id is on file is found by it. No page is
  asked for through it.
* *A terminated row* has no EIF date to compare (42 of the 44 show none): its
  line in test 3 is shown for information, not as a difference.
* *The status line* counts apart the 180 comparisons of a listing row with
  its detail page and the 36 comparisons of a row's visible link with the id
  in its commented-out cell.
* *`closers.csv`.* The summary now names the two unanimity instruments with
  an EIF date that have no row in the table, 43.12 and 43.13: none of their
  five deposits on file is dated at or before the EIF on file (2007-03-08),
  and five of ten pool members have no record. They were already on the
  review list.
* *The report* (section 11) prints titles in full, lists the rows without a
  visible link, the relatives, and the one status on file that the listing
  contradicts. The waiting list says that it does not carry the pilot's
  findings and where they are.

After these corrections the pilot's result files re-derive unchanged, except
for one column of the inventory (below) and the wording of the status line.
`tests/test_r10_pilot.R` runs 264 checks; of the 17 new ones, 16 fail on the
script as it was (the seventeenth states a behaviour that already held).

**Relatives of instruments on file (new column of the inventory).** 36 rows
of the listing are no instrument's own row on file, yet their title carries
the whole title of an instrument on file: protocols to it, amendments,
extensions, an earlier or later agreement of the same name. They name 25
instruments on file (`title_contains_title_of`). Matched by words alone; none
is on file; whether any bears on a status or a lineage is HP's to say.

**Found for HP in passing (nothing changed).**

* *Corpus 47, the Trans-ASEAN Gas Pipeline MoU.* The data holds it as
  expired on 2014-05-21, a date derived from its ten-year term. The listing
  shows it in force (portal 51, EIF 2004-05-21), with an Instrument of
  Extension signed 2013-09-25 (portal 51.1, no status shown) and a Protocol
  to Amend and Extend signed 2024-05-19 (portal 51.2, in force). Of the 46
  instruments that have a status on file, this is the only one the listing
  contradicts.
* *Two more extensions*, both signed after the cutoff: of corpus 31 (ASEAN
  Petroleum Security Agreement; 2023-03-22) and of corpus 35 (MoU on the
  ASEAN Power Grid; 2024-03-18).
* *One title on five rows.* "Protocol to Amend ASEAN Agreements", signed
  1997-07-23, stands under five parents with five detail pages (portal 21.2,
  36.2, 62.1, 68.1, 71.1; two terminated, three in force; 0, 3, 0, 0 and 3
  listed deposits). It is not on file. Title and date cannot choose among
  the five: if it is ever put on file, an id must say which page counts.

**Still open, for HP.** Whether the commented-out link may be followed (six
instruments on file sit on rows without a visible link). Whether portal 20.28
and 20.29 enter the corpus. How the portal shows an empty deposit table, and
how parties outside the eleven states are to be recorded: neither can be
learned from the pages on file.

**The conduct code.** The reviewer that was cut off had finished its
experiments, among them 40 copies of the script with one rule broken in each,
run against the tests. A third reviewer wrote them up on 2026-12-04 from the
outputs, re-running three. Its findings:

* Of the 13 earlier conduct findings, 10 were fixed and 3 partly. The four
  statements about the requests are supported by the logs: 59 requests
  reached the site; 56 were sent by three runs of the online mode and 3 by
  direct calls; two were refused by the environment's proxy; the smallest
  gap is 3 seconds.
* The 55 cached pages pass the identity check under their own names and
  under no other.
* It found 15 further points: 1 of medium weight, 11 low, 3 notes. None is
  set off by anything the portal served. The medium one did not depend on
  the portal at all: nothing in the code stopped a page from being fetched
  by a direct call, the way three requests went out on 2026-12-03. Only a
  sentence in the header forbade it.
* Of the 40 broken copies, the tests noticed 37 (34 through a failed check,
  2 because the test file stopped, 1 because it hung); 3 passed unnoticed.

Corrected (all in `r10_portal_pilot.R`, each with a test):

* *Direct calls.* Outside an online run the script's transport function
  hands nothing to the network, whoever calls it. A page can no longer be
  fetched by calling a function by hand, during the one-hour wait or at any
  other time.
* *One run at a time.* A second online run does not start while the first
  holds the lock.
* *The wait.* Every early ending of a run now starts it, and the log line
  says why: also a pager that shows more pages than a run fetches, and a
  robots.txt that forbids the run. Two endings start none, and the header
  now says so: a hold, and a refusal by the environment's own proxy at any
  request.
* *An open period.* A period of reported compromise left open on file bars
  requests as a hold does. Before, the script fetched a page and then
  refused to read it.
* *The fetch log.* A log that has lost its header line, or whose last line
  carries a time that cannot be read or lies ahead of the clock, stops the
  run. Before, the file was filled in and written back without its history,
  or the gap between runs was lost.
* *Text from the network.* Header text that is not valid UTF-8 is cleaned
  before it is written; a Location that is not valid text is not followed.
  Before, such a header made the logs unreadable and stopped every later
  run.
* *robots.txt.* A Request-rate is read whatever the letter case of its unit
  (1/5M was ignored); a robots.txt that redirects to itself is reported as
  what it is.
* *Page identity at fetch.* A detail page must name one id, the one asked
  for; a listing page must bring rows that no page fetched before carries;
  the notes are known by their text as well as their title.
* *A hand-saved copy* of a page under another file name no longer ends a
  run: the answer is set aside and the log says which file to rename.
* *Where the script is.* The repository's hold is found however the script
  is started (by a path with a space, under another name, sourced, with
  `R -f`). Started from a folder without the inputs it says so and writes
  nothing. `--paths` shows what it sees.
* *A page fetched before a period* is read whatever later day a provenance
  row gives the same file.
* *The record.* The README said the log holds the User-Agent "from
  2026-12-03 on"; the 60 lines of that day do not carry it. It now says so,
  and what the code's constant was that day.
* *The tests* now look at the headers a request carries, run the online mode
  against a robots.txt that cannot be relied on, start the script from
  another folder, and no longer hang or stop when a rule is broken.

The pilot's result files re-derive byte for byte after these corrections.
`tests/test_r10_pilot.R` then ran 293 checks.

**A last check, of these conduct corrections themselves.** One more
reviewer tried to break them, without the network (every R session in a
network namespace without an interface, the network functions replaced by
counters). What held: the request functions sent nothing outside a run in
every state it could build; the 55 cached pages are accepted under their own
names and under no other (0 wrong acceptances in 3,096 trials); a replay of
the real run through the script gave 56 requests, the smallest gap 2.00
seconds, and the 55 pages byte for byte; the test file and the offline run
reproduce. What it broke, none of it through anything the portal served:

* *Of medium weight.* The page readers, called by hand with an address
  instead of a file, would have fetched it: R's HTML reader opens an address
  itself, past the hold, the gate, the log and the User-Agent. No path of
  the script does this; a person or an agent calling the function by hand
  could have. The readers now parse the bytes of a local file only, the
  file readers stop on an address, and an input given as an address stops
  the script.
* *Low, each needing a particular local state or a constructed answer.* A
  period of reported compromise whose end still lies ahead let two requests
  out (it now bars them, as an open one does). Proxy wording inside a
  Content-Type sent by the site switched the wait off (the exemption is now
  decided by the failed request itself). An empty or cut fetch log, or one
  without its `ended_run` column, was taken as it stood (now damage: the run
  stops; and the log is written whole and put in place by a rename). On a
  full disk pages were saved empty and log lines lost while the requests
  went on (a page now counts as saved only when every byte is on the disk,
  and a log line that cannot be written stops the script). The lock could be
  held twice, or removed by a run that did not own it, under forced
  interleavings (it is now taken over by a rename, given back only by its
  owner, and taken before the log is read). A detail page cut off after its
  feed link was accepted (a detail page and the notes must now end with
  their closing tag). A robots.txt redirect was followed to any address on
  the host (now only to a robots file). A run left by an R error or an
  interrupt started no wait and lost the request in flight (both are now on
  the log).
* *The tests.* Of 26 copies of the script with one rule broken, 7 passed all
  293 checks, among them the three parts of "page identity at fetch". Each
  of the 7 now fails a check.

Stated in the script's header and not changed: the wait, the gap between
runs and the lock belong to the saved-pages folder, so a run pointed at
another folder is not bound by them (only the hold and the period file reach
across folders); `run_online()` called by hand, or the gate's flags set by
hand, go past the checks; started through standard input, `sys.source()` or
`eval(parse())`, the script cannot know where its file lies.

The result files again re-derive byte for byte. `tests/test_r10_pilot.R`
runs 320 checks. The corrections of this last round are tested, each new
check failing when its rule is broken, but have not been through a further
independent check. One is due before any full scrape; it needs no request.

**Nothing from the pilot was written into final values or into the
template. The full scrape waits for HP's go-ahead.**
