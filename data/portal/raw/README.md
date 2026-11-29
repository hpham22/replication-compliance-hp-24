# Saved portal pages (R10 pilot, offline fallback)

`agreement.asean.org` cannot be reached from the build environment
(checked 2026-11-29: the outbound proxy refuses the host). Per R9 addendum 16,
Part L, the pilot was stopped there and no other route was tried. The
fallback is to parse pages saved here by hand.

## What to save

`data/portal/pilot_scope.csv` lists the 36 pilot instruments (the AFAS
family, portal 20 and 20.1-20.27, and the other instruments in the backlog)
with their portal numbers, the detail-page id where it is known, and the
file name to use.

1. **Listing pages.** Every listing page of the portal that shows a pilot
   instrument's row (portal number, title, place and date of signature,
   entry-into-force clause, status, EIF date). Save each as
   `listing_<anything>.html`, e.g. `listing_page03.html`.
2. **Detail pages.** For each pilot instrument, the page behind its status
   link (`/agreement/detail/<n>.html`, with the "Instruments of
   Ratification" table). Save each as `detail_<n>.html`, where `<n>` is the
   number in that URL. Eighteen of the numbers are already in
   `pilot_scope.csv`; for the rest, the number is in the status link.

Save as "Web Page, HTML only" (the page source). Do not rename the number in
a detail file. The file's modification time is recorded as the fetch time.

## Then

```
Rscript r10_portal_pilot.R --offline
```

It writes `data/portal/pilot_instruments.csv`,
`data/portal/pilot_deposits.csv` and `output/review/r10_pilot_mismatch.csv`
(the four acceptance tests). Nothing is written into final values or into the
template.

The parser was written from the addendum's description of the pages and has
not yet read a real one. The first saved pages are its test: if the listing
rows or the deposit table are laid out differently, the acceptance tests will
show it and the row rules in `r10_portal_pilot.R` get adjusted.
