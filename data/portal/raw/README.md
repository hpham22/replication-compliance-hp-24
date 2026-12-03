# Cached portal pages (R10 pilot)

## What is here

Pages of the ASEAN agreements portal (`agreement.asean.org`), fetched by
`r10_portal_pilot.R --online` on 2026-12-03 and kept as they were served:

| file | what it is |
|---|---|
| `listing_page01.html` to `listing_page18.html` | the listing of instruments, 18 pages (served by `/search/ajax_list_data/<n>.html`) |
| `detail_<id>.html` (36 files) | the detail page of each pilot instrument (`/agreement/detail/<id>.html`) |
| `explanatory_notes.html` | the portal's own explanatory notes (`/explanatory/show.html`) |
| `_fetch_log.csv` | every request the script made: address, time (UTC), answer, file, size, checksum |
| `_rejected/` | answers set aside because they were not the page asked for (the site root, which is only a shell) |
| `_provenance.csv` | capture dates of pages saved by hand (none so far: header only) |

59 requests reached the site, all on 2026-12-03 and at least two seconds
apart: robots.txt three times (once per run; the site has none, so no rule
applies), the site root once, the 18 listing pages, the 36 detail pages and
the explanatory notes. No page was asked for twice. One earlier request, on
2026-11-29, was refused by the build environment's own proxy and never
reached the site. HP allowed the host for the build environment on
2026-12-03.

## What the pilot is, and HP's part

The pilot is a small trial of the R10 scrape, run before any full scrape. It
reads the portal pages of 36 instruments: the 28 of the AFAS family (portal
20 and 20.1 to 20.27) and the 8 other instruments in HP's backlog of portal
reads. HP has hand reads for 23 of the 36 (161 records). The pilot compares
what the parser reads with those hand reads:

1. the 80 backlog records HP transcribed from pasted portal tables must be
   reproduced exactly (date and document type);
2. the 81 records HP took from notes are compared and the differences listed;
3. the portal's status and EIF date are compared with HP's `inst_status` and
   examined EIF dates;
4. the entry-into-force clause text must be captured for every pilot
   instrument.

Nothing from the pilot is written into final values or into the template.

HP's part: read `output/review/r10_pilot_mismatch.csv` (every comparison that
is not a plain agreement; the summary is in `r10_pilot_status.txt` and in
section 11 of `output/instalment_report.md`) and decide whether the full
scrape goes ahead. No pages need saving by hand.

## The portal's pages, as found

* **The site root is a shell.** Its script loads the listing from
  `/search/ajax_list_data/<page>.html`. Saving the root from a browser as
  "HTML only" gives the shell without the listing.
* **A listing row** holds the number, the title (linked to the text PDF), the
  place and date of signature, the entry-into-force clause (the column is
  headed "Ratification/Acceptance/ Notification"; many entries say only "Not
  Required") and a status cell: the status, linked to the detail page, then
  the EIF date. A terminated instrument has no link and no date. A
  sub-instrument's row carries its number ("20.10.") in the first of the
  title's two columns.
* **The number a row prints is its place in today's listing, not a key.** The
  portal's notes say the instruments are listed "from the most recent to
  older", under each pillar, grouped by subject; the numbers run on across
  the three pillars. A new instrument moves every number after it. The pilot
  therefore matches a row on its detail-page id, else on its title together
  with its signature date; the printed number is compared and reported.
* **A detail page** shows "Instruments of Ratification" and a table: No.,
  Member State, Date, Document Type (linked to the instrument's PDF where one
  was uploaded; the file's name is its upload time). The page's `<title>` is
  the same on every page; the instrument's own title, signature date, clause,
  status and EIF date stand in a commented-out block of the page source.
* **Each listing row also carries its deposit list inside an HTML comment.**
  The pilot reads what stands in comments as a second witness only: it
  confirms whose page a page is, and it is compared with the visible cells.
  The acceptance tests read the visible table and the visible cells.

`data/portal/pilot_listing_inventory.csv` is the whole listing as the parser
read it on 2026-12-03, row by row. Only the pilot's 36 instruments were
compared with hand reads.

## The hold, and the period that stays on record

HP reported the portal hijacked on 2026-11-29 and functional again on
2026-12-03. Neither report was checked from the build environment. While the
hold stood (`data/portal/HOLD.txt`, now removed on HP's word) the script made
no request. The period is kept in `data/portal/suspect_windows.csv`: a page
captured from 2026-11-29 until the hold was lifted is never read, and while
that period is on file a page without a capture date on record is not read
either. Every page here was fetched after the hold was lifted. Only HP puts a
hold on or lifts one.

## Running it again

```
Rscript r10_portal_pilot.R            # offline: reads the cached pages, asks nothing of the site
Rscript r10_portal_pilot.R --online   # asks only for pages that are not cached yet
Rscript tests/test_r10_pilot.R        # the script's checks, on made-up pages, with no request
```

A cached page is never fetched again. To refresh a page, remove its file
first; its earlier fetch stays in the log.

## If pages ever have to be saved by hand

Open the address itself (not the site root) and save it as "Web Page, HTML
only": `https://agreement.asean.org/search/ajax_list_data/<n>.html` as
`listing_page<nn>.html`, `https://agreement.asean.org/agreement/detail/<id>.html`
as `detail_<id>.html`. `data/portal/pilot_scope.csv` lists the pilot's
instruments; read its `corpus_label` and `portal_label` columns (a
spreadsheet program shows 61.10 as 61.1 in the plain number columns).

A file's time stamp does not survive an upload through GitHub, so the
capture date of a hand-saved page is written down in `_provenance.csv`, one
row per file:

| column | content |
|---|---|
| `file` | the file name, e.g. `detail_331.html` |
| `captured_on` | the day the portal served the page, written `YYYY-MM-DD` and in no other way (`2026-12-03`, not `03/12/2026`) |
| `source` | e.g. `browser save`, or an archive's address |
| `saved_by` | who saved it |
| `note` | anything worth knowing |

Keep one row per file; of two rows the later date counts, and a row without
a date makes the page undated. Type the dates as text. The first line of the
file must stay exactly `file,captured_on,source,saved_by,note`. Pages the
script fetches itself are dated by `_fetch_log.csv` and need no row.

## What "not tested" means

Where the parser cannot be sure what it read, a check is reported as "not
tested", never as agreeing. A "no record" row of the backlog agrees only on a
page

* whose deposit table was found under its "Instruments of Ratification"
  heading,
* every row of which was read (one row with an unrecognised member or an
  unreadable date sets the whole page aside), and
* whose title and signature date (in the page's source, or on the listing row
  that links to it) name this instrument and no other on file.

A table with no record at all counts as read only where its header row was
recognised. Dates on the pages are read day first (07/05/2025 is 7 May); a
date with a two-digit year is not read.
