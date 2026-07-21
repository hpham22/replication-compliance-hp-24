# Addition to `data_repair_panel_construction_plan.md`, task R9 (HP, 2026-07-21) — verbatim

R9 addendum — `deadline_type` field. Add a `deadline_type` column to the instrument sheet of `hp_time_inputs_template.xlsx`, coded alongside `d_deadline`:

* `hard` — the clause stipulates a period within which members must ratify, and the stipulated date is the benchmark against which delay is measured (the original 294-dyad deadline instruments).
* `presumptive` — the clause sets a default commencement date (e.g., EIF 180 days after signing) with a costless individual deferral: a member unable to complete internal procedures in time is not in breach; its rights and obligations simply commence upon later notification. Not a compliance deadline.
* `none` — no dated period stipulated (leave `d_deadline` blank).

Validation: `d_deadline` non-missing iff `deadline_type ∈ {hard, presumptive}`; `deadline_type = presumptive` should not co-occur with rat_type 1–3 activation mechanics (deferral clauses attach to lapse-of-time EIF instruments, which are outside the ratification sample) — any co-occurrence goes to the review list rather than failing the gate.

Downstream rule: the deadline-subset robustness in `04_robustness.R` (`dur_deadline` replication of the draft's Table 1) filters on `deadline_type == "hard"` only. Presumptive-deadline instruments are excluded from that check; if any appear inside the ratification sample after review, report them in a footnote table (count, policy area) rather than modeling them.
