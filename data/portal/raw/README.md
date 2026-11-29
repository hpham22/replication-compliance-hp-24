# Saved portal pages (R10 pilot)

## On hold since 2026-11-29

HP reported on 2026-11-29 that the ASEAN agreements portal
(`agreement.asean.org`) has been hijacked. `data/portal/HOLD.txt` records
this. While that file exists:

* `r10_portal_pilot.R` makes no request to the portal, whatever flag it is
  given and wherever its working folders point;
* a saved page is read only if `_provenance.csv` (below) gives it a capture
  date before the hold date. A page with no date, or with a date the script
  cannot read, is not read.

**Do not save pages from the live site for the pilot until the portal is
restored.** Pages you saved before the hijack, or archived copies you trust,
can be used now: put them here and list them in `_provenance.csv` with the
date the portal served them. Only HP lifts the hold.

The report was not checked from the build environment. The portal host was
never reachable from there: the one `robots.txt` request of 2026-11-29 was
refused by the environment's own proxy, and no other route was tried.

## What the pilot is, and HP's part

The pilot is a small trial of the R10 scrape, run before any full scrape. It
reads the portal pages of 36 instruments: the 28 of the AFAS family (portal 20
and 20.1 to 20.27) and the 8 other instruments in HP's backlog of portal
reads. HP has hand reads for 23 of the 36 (161 records). The pilot compares
what the parser reads with those hand reads:

1. the 80 backlog records HP transcribed from pasted portal tables must be
   reproduced exactly (date and document type);
2. the 81 records HP took from notes are compared and the differences listed;
3. the portal's status and EIF date are compared with HP's `inst_status` and
   examined EIF dates;
4. the entry-into-force clause text must be captured for every pilot
   instrument.

Nothing from the pilot is written into final values or into the template. The
full scrape waits for HP's go-ahead.

The pages reach the parser in one of two ways. HP's part differs:

* **HP saves the pages** (below). About 40 files by hand, no data entry.
* **The portal host is allowed for the build environment.** One setting,
  outside the repository. The script then fetches the pages itself: one
  request every two seconds, each page once.

Either way HP then reads `output/review/r10_pilot_mismatch.csv` and decides
whether the full scrape goes ahead.

## What to save

`data/portal/pilot_scope.csv` lists the 36 pilot instruments with their
portal numbers, the detail-page id where it is on file, and the file name to
use. Read the `corpus_label` and `portal_label` columns: a spreadsheet
program shows 61.10 as 61.1 and 20.10 as 20.1 in the plain number columns.

1. **Listing pages.** Every listing page of the portal that shows a pilot
   instrument's row (portal number, title, place and date of signature,
   entry-into-force clause, status, EIF date). Save each as
   `listing_<anything>.html`, e.g. `listing_page03.html`.
2. **Detail pages.** For each pilot instrument, the page behind its status
   link (`/agreement/detail/<n>.html`, with the "Instruments of
   Ratification" table). Save each as `detail_<n>.html`, where `<n>` is the
   number in that address. The number is on file for 32 of the 36 (18 from
   the crosswalk seed, 14 from the `inst_status_source` cells of the
   template), so `pilot_scope.csv` gives the file name. Only four have to be
   read off the status link: portal 56.5, 56.7, 20 and 20.6.

Save as "Web Page, HTML only" (the page source). Do not change the number in
a detail file's name.

## `_provenance.csv`: when each page was captured

A file's time stamp does not survive an upload through GitHub, so the capture
date is written down. One row per saved file:

| column | content |
|---|---|
| `file` | the file name, e.g. `detail_331.html` |
| `captured_on` | the day the portal served the page, written `YYYY-MM-DD` and in no other way (`2026-10-01`, not `01/10/2026`); for an archived copy, the day of the archive's snapshot |
| `source` | e.g. `browser save`, or the archive's address |
| `saved_by` | who saved it |
| `note` | anything worth knowing |

A page with no row here is still read when no hold is in force, but its
capture date is reported as not recorded. Under a hold it is not read.

Keep one row per file. If a file has two rows the later date counts, and a
row without a date makes the page undated. Type the dates as text: a
spreadsheet program may rewrite `2026-10-01` as `01/10/2026`, which the
script refuses. The first line of the file must stay exactly
`file,captured_on,source,saved_by,note`.

Pages the script fetches itself are logged in `_fetch_log.csv` (every
request, with its time and outcome), and need no row here.

## Then

```
Rscript r10_portal_pilot.R
```

The default never touches the network (`--online` is the only mode that
does, and the hold refuses it). It writes
`data/portal/pilot_instruments.csv`, `data/portal/pilot_deposits.csv`,
`output/review/r10_pilot_checks.csv` (every comparison) and
`output/review/r10_pilot_mismatch.csv` (those that differ or could not be
made). `output/review/r10_pilot_status.txt` gives a verdict per test.

## What to expect from the first real pages

The parser was written from the addendum's description of the pages and has
not yet read a real one. `tests/test_r10_pilot.R` exercises it on made-up
pages; that shows its logic, not that it reads the portal correctly. The
first real pages are its test, and its row rules will probably need
adjusting.

Where the parser cannot be sure what it read, a check is reported as "not
tested", never as agreeing. In particular a "no record" row of the backlog
agrees only on a page

* whose deposit table was found under its "Instruments of Ratification"
  heading,
* every row of which was read (one row with an unrecognised member or an
  unreadable date sets the whole page aside), and
* whose title, on the page itself or on the listing row that links to it,
  fits this instrument better than any other instrument on file. A page
  saved under a sibling's file name is caught this way.

On 61.5 and 61.7 every one of HP's reads is "no record", so these two pages
can confirm them only if the table shows at least one other member's row.

Dates on the pages are read day first (07/05/2025 is 7 May). A date with a
two-digit year is not read.

The address of the listing pages other than the site root is not known. In
the online mode the script requests the root and the detail pages. If the
root is not a listing page the run stops there, so that the page can be
looked at before anything else is asked of the site.
