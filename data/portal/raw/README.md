# Cached portal pages (R10 pilot)

## What is here

Pages of the ASEAN agreements portal (`agreement.asean.org`), fetched on
2026-12-03 through `r10_portal_pilot.R` and kept as they were served:

| file | what it is |
|---|---|
| `listing_page01.html` to `listing_page18.html` | the listing of instruments, 18 pages (served by `/search/ajax_list_data/<n>.html`) |
| `detail_<id>.html` (36 files) | the detail page of each pilot instrument (`/agreement/detail/<id>.html`) |
| `explanatory_notes.html` | the portal's own explanatory notes (`/explanatory/show.html`) |
| `_fetch_log.csv` | every request since 2026-12-03: address, time (UTC), answer, file, size, checksum. Lines written from 2026-12-04 on also carry the User-Agent sent; the 60 lines of 2026-12-03 do not (see below) |
| `_rejected/` | answers set aside because they were not the page asked for (the site root, which is only a shell) |
| `_provenance.csv` | capture dates of pages saved by hand (none so far: header only) |

59 requests reached the site, all on 2026-12-03 and at least two seconds
apart (the smallest gap on the log is 3 seconds): robots.txt three times (the
site has none: HTTP 404 each time, so no rule applies), the site root once,
the 18 listing pages, the 36 detail pages and the explanatory notes. No page
was asked for twice.

**How the 59 were sent.** 56 were sent by three runs of
`r10_portal_pilot.R --online` (2 at 08:27, 52 from 08:59 to 09:02, 2 at
09:16), each run beginning with robots.txt. **Three were sent outside a run**,
by calling the script's own fetch function directly while the layout of the
pages was being learned: listing page 1 (08:28:11Z), detail page 331
(08:29:27Z) and the explanatory notes (08:59:16Z). They went through the same
function as every other request (same User-Agent, the two-second gap, one
request per address, a line on the log, the page checked before it was
saved), and robots.txt had answered "not found" one minute before the first
of them; but they did not pass the online mode's own opening checks (a fresh
robots.txt request, the one-hour wait), and the status log has no line for
them. The script's header now says that nothing is to be fetched by a direct
call.

**What the status log says about 08:27.** Its line of 08:27:34Z reads
"BLOCKED". That word was wrong: the site had answered both requests of that
run; the run stopped because the site root is a shell and not the listing.
The script now calls such an ending "STOPPED". The log is left as it was
written.

**Requests that never reached the site.** Two, both refused by the build
environment's own proxy: one on 2026-11-29 (before this log existed) and one
on 2026-12-03 at 08:25:14Z (the log's first line). HP allowed the host for
the build environment on 2026-12-03, between that line and the next.

**The User-Agent of 2026-12-03 was not logged.** What can be said is read off
the code, not off the requests: the script's constant was
`asean-ratification-research-pilot/0.3 (academic research; at most one request every 2 s)`
in the commit that follows the first five requests, and the same with `/0.4`
in the commits around the other 54. It names no person and no address.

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
  the EIF date. A terminated instrument's status is plain text without a
  link, and mostly without a date (2 of the 44 such rows carry one; it may be
  the termination date and is not taken for the EIF date). A sub-instrument's
  row carries its number ("20.10.") in the first of the title's two columns.
* **48 rows show no link to a detail page** (the 44 terminated ones and 4 that
  show no status). Their detail-page id stands only in a commented-out cell
  of the row. The pilot records it (`detail_id_commented`) and compares it
  with an id on file; it asked for no page through it. Six of these rows are
  instruments on file (32.1, 32.2, 62, 62.1, 74, 74.2). Whether such a link
  may be followed is HP's to decide.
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
compared with hand reads. Its column `title_contains_title_of` names, for a
row that is no instrument's own row on file, the instruments on file whose
whole title the row's title carries: a protocol to it, an amendment, an
extension, an earlier or later agreement of the same name (36 rows). These
are relatives for HP's lineage work, matched by words alone; none is on file.

## The hold, and the period that stays on record

HP reported the portal hijacked on 2026-11-29 and functional again on
2026-12-03. Neither report was checked from the build environment. While the
hold stood (`data/portal/HOLD.txt`, now removed on HP's word) the script made
no request. (A hold file must be named exactly `HOLD.txt`.) The period is kept in `data/portal/suspect_windows.csv`: a page
captured from 2026-11-29 until the hold was lifted is never read, and while
that period is on file a page without a capture date on record is not read
either. Every page here was fetched after the hold was lifted. Only HP puts a
hold on or lifts one. A row of `suspect_windows.csv` that has no end
(`refuse_until` and `lifted_at_utc` both empty), or whose end still lies
ahead, is a period that has not ended: it bars requests as a hold file does.
When a hold is lifted, write the moment into `lifted_at_utc`.

## Running it again

```
Rscript r10_portal_pilot.R            # offline: reads the cached pages, asks nothing of the site
Rscript r10_portal_pilot.R --online   # asks only for pages that are not cached yet
Rscript tests/test_r10_pilot.R        # the script's checks, on made-up pages, with no request
```

A cached page is never fetched again. To refresh a page, remove its file
first; its earlier fetch stays in the log. A page is saved under a name only
if it says it is that page (a listing page through its pager, a detail page
through the feed link in its source).

Only `--online` sends requests, and only one such run at a time. Outside it
the script's request function sends nothing, so a page cannot be fetched by
calling a function by hand (the way three requests went out on 2026-12-03).
After a run whose requests ended early the online mode waits an hour before
it starts again: after a refusal or a failure, answers that were not the
pages asked for, the request cap, or a robots.txt that forbids the run. Two
endings start no wait: a hold, and a refusal by the build environment's own
proxy (the site was then never contacted). The reason stands on the log line
on which the run ended.

`_fetch_log.csv` is the record of every request, and the capture dates, the
gap between runs and the wait are all read from it. If it is empty, has lost
its first line or a column, is cut off, or its last line carries a time that
cannot be read, the script stops and asks nothing: restore the file from the
repository. Do not open and re-save it in a spreadsheet program.

The script reads local files only. Its page readers parse the bytes of a
saved file; handed an address they read nothing. (R's own readers would
fetch an address themselves, past every rule above.)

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
  that names it) name this instrument and no other on file. A page that
  nothing identifies carries no comparison at all. A listing row vouches for
  a page only when nothing on the page speaks against the instrument: a page
  whose own source gives another title, another kind of instrument (a
  protocol to it, an extension of it) or another signing day is not used;
* whose own source names the id its file is named after. A page saved under
  another page's name is not read as that page.

A table with no record at all counts as read only where its header row was
recognised. None of the pilot's 36 pages has an empty table, so how the
portal shows one is not yet known. Dates on the pages are read day first (07/05/2025 is 7 May); a
date with a two-digit year is not read.
