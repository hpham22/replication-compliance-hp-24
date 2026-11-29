# Coding memo (R9 addendum 15, Part E)

Standing classification rules for the clause pass and polcat verification.
Created per addendum 15 (`docs/R9_addendum15_crosswalk.md`); extend by
addendum only. These rules feed the Part-B polcat sweep (legacy-20 review)
and future scope decisions; they never auto-recode — changes flow through
the verified pairs (`polcat_verified`, `rat_type_corrected`, `eif_class`).

1. **Organ-founding instruments** (centres, secretariat, institutional
   terms of reference) → **20/2016** regardless of the organ's sector.
   Precedents: DSM Protocol, ACE, ATIC.

2. **Person-credential MRAs** (engineers, nurses, accountants, tourism
   professionals, flight crew) → **15 as a family**, regardless of
   employing sector.

3. **Thing-certificate recognition** (vehicle inspection, conformity
   assessment, product standards) → **the sector**.

4. **Soft-titled instruments** (MoU, Arrangement) with deposit-based
   activation → **in sample on mechanics, not nomenclature**.

Seed applications on record: ATIC (65) organ-founding → 20 (rule 1;
retrofitted through the pair); Contractors Agreement (67) legacy 20 →
verified 15 (rule 1 does NOT apply — "ASEAN contractors" is a trade
instrument, the original pass's organ-reading was the error); Tourism
Professionals MRA (52.10) → 15 (rule 2); the Self-Certification Pilot
MoUs (32.1/32.2) in sample on mechanics (rule 4).

## Additions (R9 addendum 16, Part H)

Recorded from `docs/R9_addendum16_dyad_layer_lineage_r10_pilot.md`. Rules
5-14 continue the numbering above.

5. **Corpus IDs are the keys.** Portal numbers appear only in `portal_id`.

6. **Protocols that serve a framework take the family's policy code:** the
   SPS, insurance and customs protocols under AFAFGIT are 10; AFAS packages
   are 15 as a family, including the financial-services and air-transport
   packages, unless HP's `polcat_verified` says otherwise.

7. **`auto_lapse`** covers entry into force on signature, on a fixed date, or
   N days after signature, with or without an undertaking to complete
   internal procedures, and with or without a clause on late submission of
   commitments. The portal shows these as "Not Required" or with no deposit
   trigger in the clause.

8. **`auto_deferral`** is lapse of time plus individual deferred commencement
   for a member that notifies or deposits late. A late member's own act sets
   when it is bound. Nobody is pivotal.

9. **A sentence in which members "undertake to complete" internal
   procedures, with no date and no consequence, is not a deadline.**

10. **The threshold is coded from the clause text** even where depositary
    practice differed (61.15, 61.18).

11. **A deposit date is the Secretariat's date of record.** Where the
    instrument carries a receipt stamp, that is the receipt date. On older,
    bulk-entered records it can be the date written on the document
    (61.9/MYS). The chain is national issuance, a note from the Permanent
    Mission, then the Secretariat's stamp; the three full chains read so far
    ran 14, 17 and 29 days.

12. **A deposit dated on the signing day may be a different legal act filed
    on the same page** (63.1/VNM). Read the scan before calling it a default.

13. **On a never-in-force instrument,** deposits are events, signatories with
    no record are censored at the cutoff, and accessions are dormant.

14. **Source hierarchy:** Secretariat portal, CIL, legacy file.

How the pipeline applies them (instalment 7):

* Rule 5 -- `data/crosswalk/portal_seed.csv` holds the confirmed pairs;
  `output/review/note_pointers.csv` lists every pointer in the notes under
  both readings and is informational until HP confirms.
* Rules 7-8 -- `eif_class` is read from the `eif_class_master` sheet only.
  Thirteen instruments are outside the estimation sample on these classes:
  the twelve AFAS instruments named in addendum 16B and instrument 43, which
  carries `auto_lapse` on the master and falls under the same rule. The six
  `auto_deferral` instruments can re-enter through the deferral extension
  (`load_main_panel(include_deferral_extension = TRUE)`; default off).
* Rule 10 -- 61.15 and 61.18 keep k = 6; the lag validator fails on both by
  design and `data/anomaly_registry.csv` records `practice_differs`.
* Rule 12 -- 63.1/VNM is resolved `other_act` in the registry: the date
  stays on record, the dyad carries no event.
* Rule 13 -- the twelve not_yet_in_force instruments keep open risk sets;
  `output/tables/nyif_anatomy.csv` and `dormant_accessions.csv` report them.
* Rule 14 -- deposit dates resolve template entry, then backlog (HP's portal
  reads), then the legacy file; `output/dyads_resolved.csv` shows every
  dyad's three values and the source that won.
