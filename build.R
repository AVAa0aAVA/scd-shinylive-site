# =============================================================================
#  build.R
#
#  Purpose: Build a standalone Shinylive site from the professor's SCD effect
#           size calculator, hosted in his public GitHub repo.
#
#  Pipeline:
#    1. Fetch the Shiny app source from GitHub into a temporary directory.
#    2. Apply compatibility patches to the local copies.
#       The professor's GitHub repo is NEVER modified.
#    3. Export the patched app as a static Shinylive website into ./docs/.
#
#  Run locally:   Rscript build.R
#  Run in CI:     triggered by .github/workflows/deploy.yml
# =============================================================================

suppressPackageStartupMessages({
  library(shinylive)
})

# ── Configuration ────────────────────────────────────────────────────────────
GITHUB_USER   <- "jepusto"
GITHUB_REPO   <- "SingleCaseES"
GITHUB_BRANCH <- "main"
APP_SUBPATH   <- "inst/shiny-examples/SCD-effect-sizes"

OUTPUT_DIR    <- "docs"   # GitHub Pages default folder

RAW_BASE <- sprintf(
  "https://raw.githubusercontent.com/%s/%s/%s/%s",
  GITHUB_USER, GITHUB_REPO, GITHUB_BRANCH, APP_SUBPATH
)

R_FILES <- c("ui.R", "server.R", "mappings.R", "helper-functions.R")
MD_FILES <- c(
  "About.md", "Accessing.md", "using_single_series.md",
  "using_multiple_series.md", "example-data.md", "PND-message.md",
  "IRD.md", "NAP.md", "PAND.md", "PEM.md", "PND.md",
  "PoGO.md", "SMD.md", "Tau.md", "Tau-BC.md", "Tau-U.md",
  "LOR.md", "LRR.md", "LRM.md"
)


# ── Helper: find the full line-range of a multi-line R function call ─────────
# Given the starting line of a call like `f(...)` that may span multiple lines,
# returns c(start, end) where `end` is the line containing the matching `)`.
find_call_range <- function(lines, start_idx) {
  # Count parens from the start of the call. The call ends when depth returns
  # to zero AFTER we've seen at least one opening paren.
  depth <- 0
  seen_open <- FALSE
  for (i in start_idx:length(lines)) {
    # Strip string literals and comments to avoid counting parens inside them.
    stripped <- gsub('"[^"]*"',   '',  lines[i])
    stripped <- gsub("'[^']*'",   '',  stripped)
    stripped <- sub("#.*$",       '',  stripped)

    opens  <- lengths(regmatches(stripped, gregexpr("\\(", stripped)))
    closes <- lengths(regmatches(stripped, gregexpr("\\)", stripped)))

    if (opens > 0) seen_open <- TRUE
    depth <- depth + opens - closes
    if (seen_open && depth <= 0) return(c(start_idx, i))
  }
  c(start_idx, length(lines))
}


# ── Step 1: Fetch source files from GitHub ───────────────────────────────────
app_dir <- tempfile("scd-app-")
dir.create(file.path(app_dir, "markdown"), recursive = TRUE)

message("→ Fetching source files from GitHub...")

fetch_file <- function(remote_path, local_path) {
  url <- paste0(RAW_BASE, "/", remote_path)
  tryCatch({
    lines <- readLines(url, warn = FALSE, encoding = "UTF-8")
    writeLines(lines, local_path, useBytes = TRUE)
    message("   ok  ", remote_path)
  }, error = function(e) {
    stop("Failed to fetch ", url, "\n  ", e$message, call. = FALSE)
  })
}

for (f in R_FILES)  fetch_file(f, file.path(app_dir, f))
for (f in MD_FILES) fetch_file(paste0("markdown/", f),
                               file.path(app_dir, "markdown", f))


# ── Step 2: Apply compatibility patches ──────────────────────────────────────
message("→ Applying Shinylive compatibility patches...")

# Patch A — server.R: remove the whole session$onSessionEnded(...) block
patch_server_stopapp <- function(path) {
  sv <- readLines(path, warn = FALSE)
  start_idx <- grep("session\\$onSessionEnded", sv)
  if (length(start_idx) == 0) return(invisible(NULL))
  rng <- find_call_range(sv, start_idx[1])
  sv <- sv[-(rng[1]:rng[2])]
  writeLines(sv, path, useBytes = TRUE)
  message("   ok  removed session$onSessionEnded block from server.R")
}

# Patch B — ui.R: stub out rclipboard::rclipboardSetup()  (single-line call)
patch_ui_rclipboard <- function(path) {
  ui_lines <- readLines(path, warn = FALSE)
  new_lines <- gsub(
    "rclipboard::rclipboardSetup\\(\\s*\\)",
    "shiny::tagList()",
    ui_lines
  )
  if (!identical(new_lines, ui_lines)) {
    writeLines(new_lines, path, useBytes = TRUE)
    message("   ok  stubbed rclipboardSetup() in ui.R")
  }
}

# Patch C — server.R: replace multi-line rclipboard calls with a safe no-op
#   The bug in the previous version was commenting out ONLY the first line of
#   a multi-line call, leaving stray `tooltip = ...,` and `)` behind. We now
#   find the full call range using paren depth and replace it wholesale.
patch_server_rclipboard <- function(path) {
  sv <- readLines(path, warn = FALSE)
  hits <- grep("rclipboard::", sv)
  if (length(hits) == 0) return(invisible(NULL))

  # Process from bottom to top so line numbers stay valid after each deletion.
  # Collapse each call (which may span several lines) into a single comment.
  for (h in rev(hits)) {
    rng <- find_call_range(sv, h)
    indent <- sub("^(\\s*).*", "\\1", sv[rng[1]])
    sv <- c(
      sv[seq_len(rng[1] - 1)],
      paste0(indent, "NULL  # rclipboard stubbed: not available in Shinylive"),
      if (rng[2] < length(sv)) sv[(rng[2] + 1):length(sv)] else character(0)
    )
  }
  writeLines(sv, path, useBytes = TRUE)
  message("   ok  stubbed ", length(hits), " rclipboard call(s) in server.R")
}

# Patch D — server.R: guard readxl / janitor (xlsx upload path only)
patch_server_optional_pkgs <- function(path) {
  sv <- readLines(path, warn = FALSE)
  before <- sv

  sv <- gsub(
    "readxl::excel_sheets\\((.+?)\\)",
    "tryCatch(readxl::excel_sheets(\\1), error = function(e) character(0))",
    sv
  )
  sv <- gsub(
    "readxl::read_xlsx\\((.+?)\\)",
    "tryCatch(readxl::read_xlsx(\\1), error = function(e) NULL)",
    sv
  )
  # Drop the `|> janitor::clean_names(...)` pipeline step if present.
  # Match across possible line breaks.
  joined <- paste(sv, collapse = "\n")
  joined <- gsub(
    "\\s*\\|>\\s*\\n?\\s*janitor::clean_names\\([^)]*\\)",
    "",
    joined
  )
  sv <- strsplit(joined, "\n", fixed = TRUE)[[1]]

  if (!identical(sv, before)) {
    writeLines(sv, path, useBytes = TRUE)
    message("   ok  guarded readxl / janitor calls in server.R")
  }
}

patch_server_stopapp(file.path(app_dir, "server.R"))
patch_ui_rclipboard(file.path(app_dir, "ui.R"))
patch_server_rclipboard(file.path(app_dir, "server.R"))
patch_server_optional_pkgs(file.path(app_dir, "server.R"))


# ── Step 2a: Force-declare every transitive dependency we need ───────────────
# shinylive::export() only scans for top-level `library(...)` calls and
# sometimes misses dependencies-of-dependencies (e.g. ggplot2 loads `munsell`
# at runtime via loadNamespace, which the scanner does not see). We write
# a helper file that is never sourced by the app itself but makes every
# required package visible to the scanner.
deps_script <- c(
  "# This file exists solely so that shinylive::export() detects every",
  "# transitive dependency. It is NEVER sourced by the Shiny app.",
  "if (FALSE) {",
  # Packages used directly by ui.R / server.R / SingleCaseES
  "  library(shiny)",
  "  library(ggplot2)",
  "  library(dplyr)",
  "  library(tidyr)",
  "  library(rlang)",
  "  library(purrr)",
  "  library(glue)",
  "  library(markdown)",
  "  library(Kendall)",
  "  library(SingleCaseES)",
  # ggplot2 transitive deps that shinylive tends to miss
  "  library(munsell)",
  "  library(farver)",
  "  library(labeling)",
  "  library(RColorBrewer)",
  "  library(viridisLite)",
  "  library(scales)",
  "  library(isoband)",
  "  library(gtable)",
  # markdown transitive deps
  "  library(xfun)",
  "  library(litedown)",
  "  library(commonmark)",
  # Kendall transitive deps
  "  library(boot)",
  # dplyr / tidyr / rlang transitive deps
  "  library(tibble)",
  "  library(vctrs)",
  "  library(pillar)",
  "  library(lifecycle)",
  "  library(cli)",
  "  library(magrittr)",
  "  library(tidyselect)",
  "  library(generics)",
  "  library(withr)",
  "  library(R6)",
  "  library(pkgconfig)",
  "  library(utf8)",
  "  library(fansi)",
  "  library(stringi)",
  "  library(stringr)",
  "  library(cpp11)",
  "}"
)
writeLines(deps_script, file.path(app_dir, "_deps.R"), useBytes = TRUE)
message("   ok  wrote _deps.R with forced dependency list")


# ── Step 2b: Sanity-check the patched files parse as R ───────────────────────
for (f in c("ui.R", "server.R", "_deps.R")) {
  res <- tryCatch(
    parse(file = file.path(app_dir, f)),
    error = function(e) e
  )
  if (inherits(res, "error")) {
    stop("Patched ", f, " has a syntax error:\n  ", conditionMessage(res),
         "\nThis means a patch's regex no longer matches the upstream source. ",
         "Inspect the file at:\n  ", file.path(app_dir, f), call. = FALSE)
  }
}
message("→ Patched files parse cleanly.")


# ── Step 3: Export to static Shinylive site ──────────────────────────────────
if (dir.exists(OUTPUT_DIR)) {
  message("→ Cleaning existing ", OUTPUT_DIR, "/ ...")
  unlink(OUTPUT_DIR, recursive = TRUE, force = TRUE)
}

message("→ Exporting Shinylive site to ", OUTPUT_DIR, "/ ...")
message("   (this downloads WebR + all WASM package binaries; first run is slow)")

# Modern shinylive uses `quiet` rather than `verbose`
shinylive::export(appdir = app_dir, destdir = OUTPUT_DIR, quiet = FALSE)

# GitHub Pages requires .nojekyll to serve _underscore-prefixed files/folders
file.create(file.path(OUTPUT_DIR, ".nojekyll"))

message("\nok  Build complete.")
message("   Output: ", normalizePath(OUTPUT_DIR))
message("   Preview:")
message("     Rscript -e \"httpuv::runStaticServer('", OUTPUT_DIR, "', port = 8000)\"")
message("     then open http://localhost:8000")
