# =============================================================================
# _template_io.R
# Shared template I/O helpers for 00a (in-place updater, addendum 10B) and
# 00c (merge). Sourced by both so the two scripts normalise cells the same way.
#
# R9 addendum 16, Part D validator 3: every HP-input date cell must be
# DATE-TYPED. A text-typed date is an error for that cell only -- it is
# listed with its address, nothing is read from it, and the merge continues
# with the cell treated as blank. Code therefore (a) writes its own date
# prefills as real date cells, and (b) reads HP's date cells through
# read_date_col(), which looks at the cell TYPE, never at a guessed column
# type.
# =============================================================================

# Outputs are written as UTF-8 whatever the session locale: the cloud
# container runs in the "C" locale, where write.csv() escapes every non-ASCII
# character as <U+XXXX>.
if (!isTRUE(l10n_info()[["UTF-8"]]))
  invisible(suppressWarnings(try(Sys.setlocale("LC_CTYPE", "C.UTF-8"), silent = TRUE)))

# date columns per sheet (code-owned and HP-input alike): compared as dates
TPL_DATE_COLS <- list(
  instruments = c("d_adopt", "d_eif", "d_adopt_master", "d_sign_if_different",
                  "d_eif_verified", "d_adopt_confirmed", "d_terminated",
                  "d_terminated_verified"),
  anomalous_dyads = c("d_adopt", "d_rat_current", "d_rat_verified"),
  eif_class_master = character(0))
# HP-INPUT date cells: subject to the date-typed rule
TPL_HP_DATE_COLS <- list(
  instruments = c("d_sign_if_different", "d_eif_verified", "d_adopt_confirmed",
                  "d_terminated", "d_terminated_verified"),
  anomalous_dyads = c("d_rat_verified"))
# strings HP uses for "nothing here" -- read as blank, counted, not errors
# (addendum 4 asks for true blanks; these are tolerated, never parsed)
DATE_PLACEHOLDERS <- c("na", "n/a", "n.a.", "-", "--", "none", "nil", "?", ".")

norm_cells <- function(x) {
  x <- trimws(as.character(x)); x[!nzchar(x) | is.na(x)] <- NA_character_; x
}
# date-aware normalisation: Excel serial numbers and ISO text both -> ISO
# text, so a date cell (read back by openxlsx as a serial) compares equal to
# the same date held as a Date/ISO string in the code-side spec
norm_date_cells <- function(x) {
  if (inherits(x, "Date")) return(norm_cells(format(x, "%Y-%m-%d")))
  if (inherits(x, "POSIXt")) return(norm_cells(format(as.Date(x), "%Y-%m-%d")))
  x <- norm_cells(x)
  num <- suppressWarnings(as.numeric(x))
  is_serial <- !is.na(num) & grepl("^[0-9]+(\\.[0-9]+)?$", x) &
    num >= 1 & num <= 90000
  x[is_serial] <- format(as.Date(floor(num[is_serial]), origin = "1899-12-30"),
                         "%Y-%m-%d")
  x
}
norm_col <- function(df, cc, sheet) {
  if (cc %in% TPL_DATE_COLS[[sheet]]) norm_date_cells(df[[cc]])
  else norm_cells(df[[cc]])
}
# spec-side: turn an ISO-text date column into a real Date column so that
# openxlsx writes DATE-TYPED cells ("" and NA both become blank)
as_date_col <- function(x) {
  if (inherits(x, "Date")) return(x)
  as.Date(as.character(x), format = "%Y-%m-%d")
}

# --- typed reading (readxl list mode keeps the per-cell type) ---------------
read_sheet_cells <- function(path, sheet) {
  readxl::read_excel(path, sheet = sheet, col_types = "list")
}
cell_kind <- function(v) {
  if (is.null(v) || length(v) == 0) return("blank")
  if (length(v) == 1 && is.na(v)) return("blank")
  if (inherits(v, "POSIXt") || inherits(v, "Date")) return("date")
  if (is.character(v)) {
    s <- trimws(v)
    if (!nzchar(s)) return("blank")
    if (tolower(s) %in% DATE_PLACEHOLDERS) return("placeholder")
    return("text")
  }
  if (is.numeric(v)) return("number")
  if (is.logical(v)) return("logical")
  "other"
}
# does a text string look like a date under any common entry format?
looks_like_date <- function(s) {
  fmts <- c("%Y-%m-%d", "%d/%m/%Y", "%m/%d/%Y", "%d-%m-%Y", "%d.%m.%Y",
            "%d %b %Y", "%d %B %Y", "%b %d, %Y", "%B %d, %Y", "%Y/%m/%d")
  any(!is.na(suppressWarnings(as.Date(s, tryFormats = fmts, optional = TRUE))))
}
# Read one HP-input date column cell by cell.
#   value : Date vector (date-typed cells only; everything else NA)
#   issues: one row per non-blank, non-date cell -- kind 'placeholder'
#           (tolerated, read as blank) or an ERROR kind ('text_date',
#           'text', 'number', ...) that is listed by address and not read
read_date_col <- function(cells, col, sheet, key = NULL) {
  n <- nrow(cells)
  out <- rep(as.Date(NA), n)
  if (!col %in% names(cells))
    return(list(value = out, issues = NULL))
  kinds <- vapply(cells[[col]], cell_kind, character(1))
  is_d <- kinds == "date"
  if (any(is_d))
    out[is_d] <- as.Date(do.call(c, lapply(cells[[col]][is_d], function(v)
      as.Date(v))))
  bad <- which(!kinds %in% c("blank", "date"))
  issues <- NULL
  if (length(bad)) {
    raw <- vapply(cells[[col]][bad], function(v) as.character(v)[1],
                  character(1))
    kind <- kinds[bad]
    kind[kind == "text" & vapply(raw, looks_like_date, logical(1))] <- "text_date"
    issues <- data.frame(
      sheet = sheet, column = col,
      cell = paste0(openxlsx::int2col(match(col, names(cells))), bad + 1L),
      key = if (is.null(key)) NA_character_ else key[bad],
      raw = raw, kind = kind, stringsAsFactors = FALSE)
  }
  list(value = out, issues = issues)
}
