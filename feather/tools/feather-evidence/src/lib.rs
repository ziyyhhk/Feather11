//! Validation of Feather11 evidence manifests.
//!
//! A release may only claim a test level when real files back it. This crate
//! checks an evidence manifest (`schemaVersion` 1) against a root directory:
//! the required fields and their types, the level status rules, and the
//! existence, size and PNG signature of every file the manifest references.
//!
//! It is a build and analysis tool. It is never installed into the Windows
//! image, and it never decides whether a screenshot *shows* what its level
//! claims - only whether the file exists and looks like a screenshot.

use std::collections::{BTreeMap, BTreeSet};
use std::fs::{self, File};
use std::io::{ErrorKind, Read};
use std::path::{Path, PathBuf};

use serde::Serialize;
use serde_json::{Map, Value};

/// The only manifest schema version this tool understands.
pub const SUPPORTED_SCHEMA_VERSION: u64 = 1;

/// Lowest accepted level number.
pub const MIN_LEVEL: u64 = 1;

/// Highest accepted level number.
pub const MAX_LEVEL: u64 = 8;

/// A screenshot must be larger than this many bytes.
pub const MIN_SCREENSHOT_BYTES: u64 = 100;

/// The eight-byte PNG signature (`\x89PNG\r\n\x1a\n`).
pub const PNG_SIGNATURE: [u8; 8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];

/// The only accepted level status values.
const LEVEL_STATUSES: [&str; 4] = ["PASS", "FAIL", "BLOCKED", "NOT TESTED"];

/// Top-level fields defined by schema version 1.
const TOP_LEVEL_FIELDS: [&str; 9] = [
    "schemaVersion",
    "project",
    "version",
    "commit",
    "runId",
    "iso",
    "levels",
    "screenshots",
    "benchmarks",
];

/// Words that make a PASS level a desktop/graphics claim.
const GRAPHICS_KEYWORDS: [&str; 8] = [
    "desktop",
    "graphics",
    "gui",
    "screenshot",
    "screen",
    "visual",
    "display",
    "explorer",
];

/// Errors and warnings produced by one validation.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Report {
    /// Problems that make the manifest invalid.
    pub errors: Vec<String>,
    /// Suspicious but accepted content.
    pub warnings: Vec<String>,
}

impl Report {
    /// True when there are no errors. Warnings do not make a manifest invalid.
    pub fn is_valid(&self) -> bool {
        self.errors.is_empty()
    }

    fn error(&mut self, message: impl Into<String>) {
        self.errors.push(message.into());
    }

    fn warning(&mut self, message: impl Into<String>) {
        self.warnings.push(message.into());
    }
}

/// Renders a report as the JSON printed by `validate --json`.
pub fn render_json(report: &Report) -> String {
    #[derive(Serialize)]
    struct JsonReport<'a> {
        valid: bool,
        errors: &'a [String],
        warnings: &'a [String],
    }

    let json = JsonReport {
        valid: report.is_valid(),
        errors: &report.errors,
        warnings: &report.warnings,
    };
    serde_json::to_string_pretty(&json).expect("a report is always serializable")
}

/// Validates a manifest and every file it references under `root`.
///
/// Returns all errors and warnings found; the manifest is valid only when the
/// report has no errors.
pub fn validate_manifest(text: &str, root: &Path) -> Report {
    let mut checker = Checker::new(Some(root));
    match serde_json::from_str::<Value>(text) {
        Ok(value) => check_manifest(&value, &mut checker),
        Err(err) => checker.error(format!("manifest is not valid JSON: {err}")),
    }
    checker.report
}

/// Validates the manifest structure without touching the file system.
///
/// Used by `summarize`: path safety is still enforced, but existence, size and
/// PNG signature are not checked because there is no `--root`.
pub fn validate_schema(text: &str) -> Report {
    let mut checker = Checker::new(None);
    match serde_json::from_str::<Value>(text) {
        Ok(value) => check_manifest(&value, &mut checker),
        Err(err) => checker.error(format!("manifest is not valid JSON: {err}")),
    }
    checker.report
}

/// One row of a manifest summary.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SummaryRow {
    /// Level number, when the entry has a numeric one.
    pub level: Option<u64>,
    /// Status string as written, or `MISSING`.
    pub status: String,
    /// Number of evidence entries listed.
    pub evidence: usize,
    /// Note, when present.
    pub note: Option<String>,
}

/// A readable overview of a manifest, including its schema report.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Summary {
    /// `project`, when present.
    pub project: Option<String>,
    /// `version`, when present.
    pub version: Option<String>,
    /// `commit`, when present.
    pub commit: Option<String>,
    /// `runId`, when present.
    pub run_id: Option<String>,
    /// Level rows sorted by level number.
    pub rows: Vec<SummaryRow>,
    /// Number of screenshot entries.
    pub screenshots: usize,
    /// Number of benchmark entries.
    pub benchmarks: usize,
    /// Schema-only validation of the manifest.
    pub schema: Report,
}

/// Reads a manifest for display. Never fails: a malformed document produces a
/// summary with an empty table and the parse error in [`Summary::schema`].
pub fn summarize_manifest(text: &str) -> Summary {
    let schema = validate_schema(text);
    let value: Option<Value> = serde_json::from_str(text).ok();
    let object = value.as_ref().and_then(Value::as_object);

    let string_field = |key: &str| {
        object
            .and_then(|object| object.get(key))
            .and_then(Value::as_str)
            .map(str::to_string)
    };

    let mut rows = Vec::new();
    if let Some(levels) = object
        .and_then(|object| object.get("levels"))
        .and_then(Value::as_array)
    {
        for item in levels {
            let entry = item.as_object();
            rows.push(SummaryRow {
                level: entry
                    .and_then(|entry| entry.get("level"))
                    .and_then(Value::as_u64),
                status: entry
                    .and_then(|entry| entry.get("status"))
                    .and_then(Value::as_str)
                    .unwrap_or("MISSING")
                    .to_string(),
                evidence: entry
                    .and_then(|entry| entry.get("evidence"))
                    .and_then(Value::as_array)
                    .map(Vec::len)
                    .unwrap_or(0),
                note: entry
                    .and_then(|entry| entry.get("note"))
                    .and_then(Value::as_str)
                    .map(str::to_string),
            });
        }
    }
    rows.sort_by_key(|row| row.level.unwrap_or(u64::MAX));

    Summary {
        project: string_field("project"),
        version: string_field("version"),
        commit: string_field("commit"),
        run_id: string_field("runId"),
        rows,
        screenshots: array_len(object, "screenshots"),
        benchmarks: array_len(object, "benchmarks"),
        schema,
    }
}

fn array_len(object: Option<&Map<String, Value>>, key: &str) -> usize {
    object
        .and_then(|object| object.get(key))
        .and_then(Value::as_array)
        .map(Vec::len)
        .unwrap_or(0)
}

/// Renders a summary as the Markdown printed by `summarize`.
pub fn render_summary_markdown(summary: &Summary) -> String {
    let mut out = String::new();
    out.push_str("# Feather11 evidence summary\n\n");
    out.push_str("| Field | Value |\n");
    out.push_str("| --- | --- |\n");
    out.push_str(&format!(
        "| Project | {} |\n",
        md_cell(summary.project.as_deref().unwrap_or("not reported"))
    ));
    out.push_str(&format!(
        "| Version | {} |\n",
        md_cell(summary.version.as_deref().unwrap_or("not reported"))
    ));
    out.push_str(&format!(
        "| Commit | {} |\n",
        md_cell(summary.commit.as_deref().unwrap_or("not reported"))
    ));
    out.push_str(&format!(
        "| Run ID | {} |\n",
        md_cell(summary.run_id.as_deref().unwrap_or("not reported"))
    ));
    out.push_str(&format!("| Screenshots | {} |\n", summary.screenshots));
    out.push_str(&format!("| Benchmarks | {} |\n", summary.benchmarks));

    out.push_str("\n| Level | Status | Evidence | Note |\n");
    out.push_str("| ---: | --- | ---: | --- |\n");
    for row in &summary.rows {
        out.push_str(&format!(
            "| {} | {} | {} | {} |\n",
            row.level
                .map(|level| level.to_string())
                .unwrap_or_else(|| "?".to_string()),
            md_cell(&row.status),
            row.evidence,
            row.note.as_deref().map(md_cell).unwrap_or_default(),
        ));
    }
    out.push_str(&format!(
        "\n{} level(s); {} screenshot(s); {} benchmark(s).\n",
        summary.rows.len(),
        summary.screenshots,
        summary.benchmarks
    ));

    if summary.schema.is_valid() {
        out.push_str(&format!(
            "Schema: valid ({} warning(s)).\n",
            summary.schema.warnings.len()
        ));
    } else {
        out.push_str(&format!(
            "Schema: INVALID ({} error(s), {} warning(s)).\n",
            summary.schema.errors.len(),
            summary.schema.warnings.len()
        ));
    }
    if !summary.schema.errors.is_empty() {
        out.push_str("\n## Schema errors\n\n");
        for error in &summary.schema.errors {
            out.push_str(&format!("- {}\n", md_cell(error)));
        }
    }
    if !summary.schema.warnings.is_empty() {
        out.push_str("\n## Schema warnings\n\n");
        for warning in &summary.schema.warnings {
            out.push_str(&format!("- {}\n", md_cell(warning)));
        }
    }
    out
}

/// Escapes text so it cannot break a Markdown table cell.
fn md_cell(value: &str) -> String {
    let mut out = String::with_capacity(value.len());
    for ch in value.chars() {
        match ch {
            '|' => out.push_str("\\|"),
            '\n' | '\r' | '\t' => out.push(' '),
            ch => out.push(ch),
        }
    }
    out
}

/// Validation state shared by the schema and file checks.
struct Checker<'a> {
    /// Directory that relative paths resolve against, absent for schema-only
    /// validation.
    root: Option<&'a Path>,
    /// Canonical form of `root`, used to reject link escapes.
    root_canonical: Option<PathBuf>,
    /// True when `root` exists and is a directory.
    root_ready: bool,
    /// Collected errors and warnings.
    report: Report,
}

impl<'a> Checker<'a> {
    fn new(root: Option<&'a Path>) -> Self {
        let mut checker = Checker {
            root,
            root_canonical: None,
            root_ready: false,
            report: Report::default(),
        };
        checker.prepare_root();
        checker
    }

    /// Checks that the root exists and records its canonical path.
    fn prepare_root(&mut self) {
        let Some(root) = self.root else { return };
        match fs::metadata(root) {
            Ok(metadata) if metadata.is_dir() => match root.canonicalize() {
                Ok(canonical) => {
                    self.root_canonical = Some(canonical);
                    self.root_ready = true;
                }
                Err(err) => self.error(format!(
                    "--root '{}' cannot be resolved: {}",
                    root.display(),
                    err
                )),
            },
            Ok(_) => self.error(format!("--root '{}' is not a directory", root.display())),
            Err(err) => self.error(format!(
                "--root '{}' is not accessible: {}",
                root.display(),
                err
            )),
        }
    }

    /// True when file existence, size and content can be checked.
    fn files_checked(&self) -> bool {
        self.root.is_some() && self.root_ready
    }

    fn error(&mut self, message: impl Into<String>) {
        self.report.error(message);
    }

    fn warning(&mut self, message: impl Into<String>) {
        self.report.warning(message);
    }

    /// Resolves a normalized relative path under the root and requires it to
    /// be an existing regular file inside the root.
    fn resolve_existing_file(
        &mut self,
        context: &str,
        relative: &str,
    ) -> Option<(PathBuf, fs::Metadata)> {
        let root = self.root?;
        if !self.root_ready {
            return None;
        }
        let path = root.join(relative);

        let escapes = {
            let canonical_root = self.root_canonical.as_deref();
            match (canonical_root, path.canonicalize()) {
                (Some(root), Ok(target)) => !target.starts_with(root),
                _ => false,
            }
        };
        if escapes {
            self.error(format!(
                "{context}: \"{relative}\" escapes --root through a link"
            ));
            return None;
        }

        match fs::metadata(&path) {
            Ok(metadata) if metadata.is_file() => Some((path, metadata)),
            Ok(_) => {
                self.error(format!("{context}: \"{relative}\" is not a file"));
                None
            }
            Err(err) if err.kind() == ErrorKind::NotFound => {
                self.error(format!("{context}: \"{relative}\" does not exist under --root"));
                None
            }
            Err(err) => {
                self.error(format!("{context}: \"{relative}\" cannot be read: {err}"));
                None
            }
        }
    }
}

/// Validates the parsed manifest document.
fn check_manifest(value: &Value, checker: &mut Checker) {
    let Some(object) = value.as_object() else {
        checker.error("manifest: the root must be a JSON object");
        return;
    };
    check_top_level(object, checker);
    check_iso(object, checker);
    let levels = check_levels(object, checker);
    let screenshots = check_screenshots(object, checker);
    check_benchmarks(object, checker);
    check_graphics_claims(&levels, &screenshots, checker);
    warn_unknown_fields(object, checker);
}

/// Checks the required top-level metadata.
fn check_top_level(object: &Map<String, Value>, checker: &mut Checker) {
    match object.get("schemaVersion") {
        Some(Value::Number(number)) => match number.as_u64() {
            Some(found) if found == SUPPORTED_SCHEMA_VERSION => {}
            Some(found) => checker.error(format!(
                "schemaVersion: {found} is not supported (this tool supports {SUPPORTED_SCHEMA_VERSION})"
            )),
            None => checker.error("schemaVersion: must be the integer 1"),
        },
        Some(_) => checker.error("schemaVersion: must be the integer 1"),
        None => checker.error("manifest: missing required field \"schemaVersion\""),
    }

    if let Some(project) = required_string(object, "project", "manifest", checker) {
        if project != "Feather11" {
            checker.warning(format!(
                "manifest.project: \"{project}\" is not \"Feather11\""
            ));
        }
    }
    let _ = required_string(object, "version", "manifest", checker);

    if let Some(commit) = required_string(object, "commit", "manifest", checker) {
        if !is_hex(&commit, 40) {
            checker.error(format!(
                "manifest.commit: \"{commit}\" must be exactly 40 hexadecimal characters"
            ));
        }
    }

    if let Some(run_id) = required_string(object, "runId", "manifest", checker) {
        if !run_id.bytes().all(|byte| byte.is_ascii_digit()) {
            checker.error(format!(
                "manifest.runId: \"{run_id}\" must contain only decimal digits"
            ));
        }
    }
}

/// Checks the `iso` block. The ISO itself is not required to exist: this tool
/// validates the manifest, and the hash cannot be verified without the file.
fn check_iso(object: &Map<String, Value>, checker: &mut Checker) {
    let Some(value) = object.get("iso") else {
        checker.error("manifest: missing required field \"iso\"");
        return;
    };
    let Some(iso) = value.as_object() else {
        checker.error("manifest: \"iso\" must be an object");
        return;
    };

    if let Some(path) = required_string(iso, "path", "iso", checker) {
        check_relative_path(&path, "iso.path", checker);
    }
    if let Some(hash) = required_string(iso, "sha256", "iso", checker) {
        if !is_hex(&hash, 64) {
            checker.error(format!(
                "iso.sha256: \"{hash}\" must be exactly 64 hexadecimal characters"
            ));
        }
    }
    match iso.get("bytes") {
        Some(Value::Number(number)) => match number.as_u64() {
            Some(0) => checker.error("iso.bytes: must be greater than zero"),
            Some(_) => {}
            None => checker.error("iso.bytes: must be a non-negative integer"),
        },
        Some(_) => checker.error("iso.bytes: must be a number"),
        None => checker.error("iso: missing required field \"bytes\""),
    }
}

/// One parsed level, kept for the cross-checks between levels and screenshots.
struct LevelEntry {
    /// Position in the `levels` array, used in messages.
    index: usize,
    /// Status as written, when it is a string.
    status: Option<String>,
    /// Evidence paths that are safe relative paths, normalized.
    evidence: Vec<String>,
    /// Note, when non-empty.
    note: Option<String>,
}

/// Checks the `levels` array and returns what later cross-checks need.
fn check_levels(object: &Map<String, Value>, checker: &mut Checker) -> Vec<LevelEntry> {
    let Some(value) = object.get("levels") else {
        checker.error("manifest: missing required field \"levels\"");
        return Vec::new();
    };
    let Some(items) = value.as_array() else {
        checker.error("manifest: \"levels\" must be an array");
        return Vec::new();
    };
    if items.is_empty() {
        checker.error("manifest: \"levels\" must list at least one level");
    }

    let mut seen_levels: BTreeMap<u64, usize> = BTreeMap::new();
    let mut entries = Vec::with_capacity(items.len());

    for (index, item) in items.iter().enumerate() {
        let context = format!("levels[{index}]");
        let Some(level_object) = item.as_object() else {
            checker.error(format!("{context}: must be an object"));
            continue;
        };

        match level_object.get("level") {
            Some(Value::Number(number)) => match number.as_u64() {
                Some(found) => {
                    if (MIN_LEVEL..=MAX_LEVEL).contains(&found) {
                        if let Some(first) = seen_levels.insert(found, index) {
                            checker.error(format!(
                                "{context}: level {found} is duplicated (first listed at levels[{first}])"
                            ));
                        }
                    } else {
                        checker.error(format!(
                            "{context}: level {found} is outside the supported range {MIN_LEVEL}..={MAX_LEVEL}"
                        ));
                    }
                }
                None => checker.error(format!("{context}: \"level\" must be a positive integer")),
            },
            Some(_) => checker.error(format!("{context}: \"level\" must be a number")),
            None => checker.error(format!("{context}: missing required field \"level\"")),
        }

        let status = match level_object.get("status") {
            Some(Value::String(found)) => {
                if !LEVEL_STATUSES.contains(&found.as_str()) {
                    checker.error(format!(
                        "{context}: unknown status \"{found}\" (expected PASS, FAIL, BLOCKED or NOT TESTED)"
                    ));
                }
                Some(found.clone())
            }
            Some(_) => {
                checker.error(format!("{context}: \"status\" must be a string"));
                None
            }
            None => {
                checker.error(format!("{context}: missing required field \"status\""));
                None
            }
        };

        let note = match level_object.get("note") {
            Some(Value::String(found)) if found.trim().is_empty() => {
                checker.warning(format!(
                    "{context}: \"note\" is empty; it is treated as missing"
                ));
                None
            }
            Some(Value::String(found)) => Some(found.clone()),
            Some(_) => {
                checker.error(format!("{context}: \"note\" must be a string"));
                None
            }
            None => None,
        };

        if matches!(status.as_deref(), Some("FAIL") | Some("BLOCKED")) && note.is_none() {
            checker.error(format!(
                "{context}: status {} requires a non-empty \"note\"",
                status.as_deref().unwrap_or_default()
            ));
        }

        let mut evidence = Vec::new();
        let mut declared = 0usize;
        let mut usable = 0usize;
        match level_object.get("evidence") {
            Some(Value::Array(paths)) => {
                let mut seen_paths = BTreeSet::new();
                for (position, path) in paths.iter().enumerate() {
                    let evidence_context = format!("{context}.evidence[{position}]");
                    let Some(raw) = path.as_str() else {
                        checker.error(format!("{evidence_context}: must be a string path"));
                        continue;
                    };
                    declared += 1;
                    let Some(normalized) = check_relative_path(raw, &evidence_context, checker) else {
                        continue;
                    };
                    if !seen_paths.insert(normalized.clone()) {
                        checker.warning(format!(
                            "{evidence_context}: duplicate evidence path \"{normalized}\""
                        ));
                    }
                    if check_evidence_file(
                        &evidence_context,
                        &normalized,
                        status.as_deref(),
                        checker,
                    ) {
                        usable += 1;
                    }
                    evidence.push(normalized);
                }
            }
            Some(_) => checker.error(format!(
                "{context}: \"evidence\" must be an array of relative paths"
            )),
            None => checker.error(format!(
                "{context}: missing required field \"evidence\" (use [] when there is none)"
            )),
        }

        if status.as_deref() == Some("PASS") {
            if declared == 0 {
                checker.error(format!(
                    "{context}: status PASS requires at least one evidence path"
                ));
            } else if checker.files_checked() && usable == 0 {
                checker.error(format!(
                    "{context}: status PASS requires at least one evidence path that exists under --root and is non-empty"
                ));
            }
        }

        entries.push(LevelEntry {
            index,
            status,
            evidence,
            note,
        });
    }

    entries
}

/// Checks one evidence file and returns true when it exists and is non-empty.
fn check_evidence_file(
    context: &str,
    relative: &str,
    status: Option<&str>,
    checker: &mut Checker,
) -> bool {
    let Some((_, metadata)) = checker.resolve_existing_file(context, relative) else {
        return false;
    };
    if metadata.len() > 0 {
        return true;
    }
    if status == Some("PASS") {
        checker.error(format!(
            "{context}: evidence \"{relative}\" is empty; a PASS claim needs a non-empty file"
        ));
    } else {
        checker.warning(format!("{context}: evidence \"{relative}\" is empty"));
    }
    false
}

/// Checks the `screenshots` array and returns the normalized paths.
fn check_screenshots(object: &Map<String, Value>, checker: &mut Checker) -> Vec<String> {
    let Some(value) = object.get("screenshots") else {
        checker.error("manifest: missing required field \"screenshots\"");
        return Vec::new();
    };
    let Some(items) = value.as_array() else {
        checker.error("manifest: \"screenshots\" must be an array");
        return Vec::new();
    };

    let mut paths = Vec::new();
    let mut seen = BTreeSet::new();

    for (index, item) in items.iter().enumerate() {
        let context = format!("screenshots[{index}]");
        let Some(screenshot) = item.as_object() else {
            checker.error(format!("{context}: must be an object"));
            continue;
        };

        let path = match screenshot.get("path") {
            Some(Value::String(raw)) => {
                check_relative_path(raw, &format!("{context}.path"), checker)
            }
            Some(_) => {
                checker.error(format!("{context}.path: must be a string"));
                None
            }
            None => {
                checker.error(format!("{context}: missing required field \"path\""));
                None
            }
        };

        if let Some(relative) = &path {
            if !seen.insert(relative.clone()) {
                checker.warning(format!(
                    "{context}.path: duplicate screenshot path \"{relative}\""
                ));
            }
            if let Some((file, metadata)) =
                checker.resolve_existing_file(&format!("{context}.path"), relative)
            {
                if metadata.len() <= MIN_SCREENSHOT_BYTES {
                    checker.error(format!(
                        "{context}.path: \"{relative}\" is {} bytes; a screenshot must be more than {MIN_SCREENSHOT_BYTES} bytes",
                        metadata.len()
                    ));
                }
                match png_signature(&file) {
                    Ok(true) => {}
                    Ok(false) => checker.error(format!(
                        "{context}.path: \"{relative}\" is not a PNG (missing the 89 50 4E 47 0D 0A 1A 0A signature)"
                    )),
                    Err(err) => checker.error(format!(
                        "{context}.path: \"{relative}\" cannot be read: {err}"
                    )),
                }
            }
            paths.push(relative.clone());
        }

        check_captured_at(screenshot, &context, checker);
        check_positive_integer(screenshot, "width", &context, checker);
        check_positive_integer(screenshot, "height", &context, checker);
        check_positive_integer(screenshot, "ramMb", &context, checker);
    }

    paths
}

/// Checks a screenshot timestamp: required, non-empty and ISO-8601 shaped.
fn check_captured_at(screenshot: &Map<String, Value>, context: &str, checker: &mut Checker) {
    match screenshot.get("capturedAt") {
        Some(Value::String(value)) if value.trim().is_empty() => {
            checker.error(format!("{context}.capturedAt: must not be empty"))
        }
        Some(Value::String(value)) => {
            if !is_iso8601(value) {
                checker.error(format!(
                    "{context}.capturedAt: \"{value}\" is not an ISO-8601 timestamp"
                ));
            }
        }
        Some(_) => checker.error(format!("{context}.capturedAt: must be a string")),
        None => checker.error(format!("{context}: missing required field \"capturedAt\"")),
    }
}

/// Checks a required positive integer field.
fn check_positive_integer(
    object: &Map<String, Value>,
    field: &str,
    context: &str,
    checker: &mut Checker,
) {
    match object.get(field) {
        Some(Value::Number(number)) => match number.as_u64() {
            Some(value) if value > 0 => {}
            _ => checker.error(format!("{context}.{field}: must be a positive integer")),
        },
        Some(_) => checker.error(format!("{context}.{field}: must be a number")),
        None => checker.error(format!("{context}: missing required field \"{field}\"")),
    }
}

/// Checks the `benchmarks` array: every path must exist and be non-empty.
fn check_benchmarks(object: &Map<String, Value>, checker: &mut Checker) {
    let Some(value) = object.get("benchmarks") else {
        checker.error("manifest: missing required field \"benchmarks\"");
        return;
    };
    let Some(items) = value.as_array() else {
        checker.error("manifest: \"benchmarks\" must be an array of relative paths");
        return;
    };

    let mut seen = BTreeSet::new();
    for (index, item) in items.iter().enumerate() {
        let context = format!("benchmarks[{index}]");
        let Some(raw) = item.as_str() else {
            checker.error(format!("{context}: must be a string path"));
            continue;
        };
        let Some(normalized) = check_relative_path(raw, &context, checker) else {
            continue;
        };
        if !seen.insert(normalized.clone()) {
            checker.warning(format!(
                "{context}: duplicate benchmark path \"{normalized}\""
            ));
        }
        if let Some((_, metadata)) = checker.resolve_existing_file(&context, &normalized) {
            if metadata.len() == 0 {
                checker.error(format!("{context}: benchmark \"{normalized}\" is empty"));
            }
        }
    }
}

/// Enforces the link between desktop/graphics PASS claims and screenshots.
///
/// A PASS level claims desktop/graphics when its note mentions one of
/// [`GRAPHICS_KEYWORDS`] or when its evidence lists a screenshot. Such a level
/// must list a screenshot, and every declared screenshot must appear in some
/// level's evidence.
fn check_graphics_claims(levels: &[LevelEntry], screenshots: &[String], checker: &mut Checker) {
    let screenshot_set: BTreeSet<&str> = screenshots.iter().map(String::as_str).collect();
    let claiming: Vec<&LevelEntry> = levels
        .iter()
        .filter(|entry| claims_desktop_or_graphics(entry, &screenshot_set))
        .collect();

    if claiming.is_empty() {
        for screenshot in screenshots {
            if !levels
                .iter()
                .any(|level| level.evidence.iter().any(|path| path == screenshot))
            {
                checker.warning(format!(
                    "screenshots: \"{screenshot}\" is not listed in any level's evidence"
                ));
            }
        }
        return;
    }

    if screenshots.is_empty() {
        for entry in &claiming {
            checker.error(format!(
                "levels[{}]: claims desktop/graphics but the manifest has no screenshots",
                entry.index
            ));
        }
        return;
    }

    for entry in &claiming {
        if !entry
            .evidence
            .iter()
            .any(|path| screenshot_set.contains(path.as_str()))
        {
            checker.error(format!(
                "levels[{}]: claims desktop/graphics but lists no screenshot in its evidence",
                entry.index
            ));
        }
    }

    for screenshot in screenshots {
        if !levels
            .iter()
            .any(|level| level.evidence.iter().any(|path| path == screenshot))
        {
            checker.error(format!(
                "screenshots: \"{screenshot}\" is not listed in any level's evidence even though levels[{}] claims desktop/graphics",
                claiming[0].index
            ));
        }
    }
}

/// True when a PASS level claims the desktop or graphics stack.
fn claims_desktop_or_graphics(entry: &LevelEntry, screenshots: &BTreeSet<&str>) -> bool {
    entry.status.as_deref() == Some("PASS")
        && (entry
            .note
            .as_deref()
            .map(mentions_desktop_or_graphics)
            .unwrap_or(false)
            || entry
                .evidence
                .iter()
                .any(|path| screenshots.contains(path.as_str())))
}

/// True when a note claims that the desktop or graphics stack was tested.
fn mentions_desktop_or_graphics(note: &str) -> bool {
    let lower = note.to_ascii_lowercase();
    GRAPHICS_KEYWORDS
        .iter()
        .any(|keyword| lower.contains(*keyword))
}

/// Warns about top-level keys that schema version 1 does not define.
fn warn_unknown_fields(object: &Map<String, Value>, checker: &mut Checker) {
    for key in object.keys() {
        if !TOP_LEVEL_FIELDS.contains(&key.as_str()) {
            checker.warning(format!("manifest: unknown field \"{key}\" is ignored"));
        }
    }
}

/// Reads a required non-empty string field.
fn required_string(
    object: &Map<String, Value>,
    key: &str,
    context: &str,
    checker: &mut Checker,
) -> Option<String> {
    match object.get(key) {
        Some(Value::String(value)) if !value.trim().is_empty() => Some(value.clone()),
        Some(Value::String(_)) => {
            checker.error(format!("{context}.{key}: must not be empty"));
            None
        }
        Some(_) => {
            checker.error(format!("{context}.{key}: must be a string"));
            None
        }
        None => {
            checker.error(format!("{context}: missing required field \"{key}\""));
            None
        }
    }
}

/// Normalizes and checks one relative path, reporting a problem.
fn check_relative_path(raw: &str, context: &str, checker: &mut Checker) -> Option<String> {
    match normalize_relative_path(raw) {
        Ok(normalized) => Some(normalized),
        Err(problem) => {
            checker.error(format!("{context}: {}", problem.describe(raw)));
            None
        }
    }
}

/// Why a path is not an acceptable manifest path.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum PathProblem {
    /// Nothing but separators and dots.
    Empty,
    /// Absolute or drive-qualified.
    Absolute,
    /// Contains a `..` segment.
    Parent,
    /// Contains a segment Windows treats specially or that could address an
    /// alternate data stream.
    Reserved,
}

impl PathProblem {
    /// Human-readable explanation for a report.
    fn describe(self, raw: &str) -> String {
        match self {
            PathProblem::Empty => "path must not be empty".to_string(),
            PathProblem::Absolute => {
                format!("path \"{raw}\" must be relative to --root, not absolute")
            }
            PathProblem::Parent => format!("path \"{raw}\" must not contain \"..\""),
            PathProblem::Reserved => {
                format!("path \"{raw}\" contains a reserved or unsafe segment")
            }
        }
    }
}

/// Normalizes a manifest path to forward slashes and rejects anything that
/// could leave the root or address something other than a plain file.
fn normalize_relative_path(raw: &str) -> Result<String, PathProblem> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Err(PathProblem::Empty);
    }
    if trimmed.starts_with('/') || trimmed.starts_with('\\') {
        return Err(PathProblem::Absolute);
    }
    let bytes = trimmed.as_bytes();
    if bytes.len() >= 2 && bytes[0].is_ascii_alphabetic() && bytes[1] == b':' {
        return Err(PathProblem::Absolute);
    }

    let mut segments = Vec::new();
    for segment in trimmed.split(|ch: char| ch == '/' || ch == '\\') {
        match segment {
            "" | "." => continue,
            ".." => return Err(PathProblem::Parent),
            segment => {
                if segment.contains('\0')
                    || segment.contains(':')
                    || segment.ends_with(' ')
                    || segment.ends_with('.')
                    || is_reserved_windows_name(segment)
                {
                    return Err(PathProblem::Reserved);
                }
                segments.push(segment);
            }
        }
    }
    if segments.is_empty() {
        return Err(PathProblem::Empty);
    }
    Ok(segments.join("/"))
}

/// True for Windows device names such as `NUL`, `CON` or `COM1`, with or
/// without an extension. Opening them does not address a file under the root.
fn is_reserved_windows_name(segment: &str) -> bool {
    let trimmed = segment.trim_end_matches(|ch: char| ch == ' ' || ch == '.');
    let stem = trimmed
        .split('.')
        .next()
        .unwrap_or(trimmed)
        .to_ascii_uppercase();
    matches!(stem.as_str(), "CON" | "PRN" | "AUX" | "NUL")
        || (stem.len() == 4
            && (stem.starts_with("COM") || stem.starts_with("LPT"))
            && stem.as_bytes()[3].is_ascii_digit()
            && stem.as_bytes()[3] != b'0')
}

/// True when `value` is exactly `length` hexadecimal characters.
fn is_hex(value: &str, length: usize) -> bool {
    value.len() == length && value.bytes().all(|byte| byte.is_ascii_hexdigit())
}

/// Checks the shape of an ISO-8601 timestamp: `YYYY-MM-DDThh:mm:ss`, optional
/// fractional seconds and optional `Z` or `+hh:mm`/`-hh:mm` offset.
fn is_iso8601(value: &str) -> bool {
    let bytes = value.as_bytes();
    if bytes.len() < 19 {
        return false;
    }
    let digits = |range: std::ops::Range<usize>| {
        bytes[range].iter().all(|byte| byte.is_ascii_digit())
    };
    let date_and_time = digits(0..4)
        && bytes[4] == b'-'
        && digits(5..7)
        && bytes[7] == b'-'
        && digits(8..10)
        && matches!(bytes[10], b'T' | b't' | b' ')
        && digits(11..13)
        && bytes[13] == b':'
        && digits(14..16)
        && bytes[16] == b':'
        && digits(17..19);
    if !date_and_time {
        return false;
    }

    let number = |range: std::ops::Range<usize>| value[range].parse::<u32>().unwrap_or(0);
    let month = number(5..7);
    let day = number(8..10);
    let hour = number(11..13);
    let minute = number(14..16);
    let second = number(17..19);
    if !(1..=12).contains(&month)
        || !(1..=31).contains(&day)
        || hour > 23
        || minute > 59
        || second > 60
    {
        return false;
    }

    let mut rest = &value[19..];
    if let Some(fraction) = rest.strip_prefix('.') {
        let length = fraction
            .bytes()
            .take_while(|byte| byte.is_ascii_digit())
            .count();
        if length == 0 {
            return false;
        }
        rest = &fraction[length..];
    }
    if rest.is_empty() || rest.eq_ignore_ascii_case("z") {
        return true;
    }

    let offset = rest.as_bytes();
    if offset.len() == 6
        && matches!(offset[0], b'+' | b'-')
        && offset[1..3].iter().all(|byte| byte.is_ascii_digit())
        && offset[3] == b':'
        && offset[4..6].iter().all(|byte| byte.is_ascii_digit())
    {
        let offset_hour = rest[1..3].parse::<u32>().unwrap_or(0);
        let offset_minute = rest[4..6].parse::<u32>().unwrap_or(0);
        return offset_hour <= 23 && offset_minute <= 59;
    }
    false
}

/// Reads the first eight bytes of a file and compares them with the PNG
/// signature. A file shorter than eight bytes is not a PNG.
fn png_signature(path: &Path) -> std::io::Result<bool> {
    let mut file = File::open(path)?;
    let mut buffer = [0u8; 8];
    match file.read_exact(&mut buffer) {
        Ok(()) => Ok(buffer == PNG_SIGNATURE),
        Err(err) if err.kind() == ErrorKind::UnexpectedEof => Ok(false),
        Err(err) => Err(err),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::atomic::{AtomicU64, Ordering};

    static NEXT_TEMP: AtomicU64 = AtomicU64::new(0);

    /// Self-deleting temporary directory for tests that need extra files.
    struct TempDir(PathBuf);

    impl TempDir {
        fn new(label: &str) -> Self {
            let unique = NEXT_TEMP.fetch_add(1, Ordering::SeqCst);
            let path = std::env::temp_dir().join(format!(
                "feather-evidence-{}-{}-{}",
                label,
                std::process::id(),
                unique
            ));
            fs::create_dir_all(&path).expect("create temp dir");
            TempDir(path)
        }

        fn path(&self) -> &Path {
            &self.0
        }

        fn write(&self, relative: &str, bytes: &[u8]) -> PathBuf {
            let path = self.0.join(relative);
            if let Some(parent) = path.parent() {
                fs::create_dir_all(parent).expect("create parent");
            }
            fs::write(&path, bytes).expect("write temp file");
            path
        }
    }

    impl Drop for TempDir {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.0);
        }
    }

    fn fixture_dir() -> PathBuf {
        Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("tests")
            .join("fixtures")
    }

    fn fixture(name: &str) -> String {
        let path = fixture_dir().join(name);
        fs::read_to_string(&path)
            .unwrap_or_else(|err| panic!("could not read {}: {err}", path.display()))
    }

    fn fake_sha256() -> String {
        "a".repeat(64)
    }

    /// A schema-shaped manifest with caller-supplied level, screenshot and
    /// benchmark fragments.
    fn minimal_manifest(levels: &str, screenshots: &str, benchmarks: &str) -> String {
        format!(
            r#"{{
  "schemaVersion": 1,
  "project": "Feather11",
  "version": "v0.3.0",
  "commit": "0123456789abcdef0123456789abcdef01234567",
  "runId": "51071753768",
  "iso": {{ "path": "feather.iso", "sha256": "{hash}", "bytes": 1024 }},
  "levels": [{levels}],
  "screenshots": [{screenshots}],
  "benchmarks": [{benchmarks}]
}}"#,
            hash = fake_sha256(),
        )
    }

    fn screenshot_entry(path: &str) -> String {
        format!(
            r#"{{ "path": "{path}", "capturedAt": "2026-12-20T18:42:11Z", "width": 1024, "height": 768, "ramMb": 4096 }}"#
        )
    }

    #[test]
    fn accepts_a_valid_manifest() {
        let report = validate_manifest(&fixture("valid-manifest.json"), &fixture_dir());
        assert!(report.is_valid(), "unexpected errors: {:?}", report.errors);
        assert_eq!(report.warnings, Vec::<String>::new());
    }

    #[test]
    fn rejects_a_claim_without_evidence() {
        let report = validate_manifest(&fixture("claim-without-evidence.json"), &fixture_dir());
        assert!(!report.is_valid());
        assert!(
            report
                .errors
                .iter()
                .any(|error| error.contains("PASS") && error.contains("evidence")),
            "{:?}",
            report.errors
        );
        assert!(
            report
                .errors
                .iter()
                .any(|error| error.contains("not-captured.txt")),
            "{:?}",
            report.errors
        );
    }

    #[test]
    fn rejects_paths_that_escape_the_root() {
        let dir = TempDir::new("escape");
        let text = minimal_manifest(
            r#"{ "level": 1, "status": "PASS", "evidence": ["../outside.txt"] }"#,
            &screenshot_entry("C:/Windows/win.ini"),
            "\"/etc/passwd\"",
        );
        let report = validate_manifest(&text, dir.path());
        assert!(
            report
                .errors
                .iter()
                .any(|error| error.contains("must not contain \"..\"")),
            "{:?}",
            report.errors
        );
        assert!(
            report
                .errors
                .iter()
                .any(|error| error.contains("must be relative to --root")),
            "{:?}",
            report.errors
        );
    }

    #[test]
    fn rejects_a_fake_png() {
        let text = fixture("valid-manifest.json").replace("real.png", "fake.png");
        let report = validate_manifest(&text, &fixture_dir());
        assert!(!report.is_valid());
        assert!(
            report
                .errors
                .iter()
                .any(|error| error.contains("is not a PNG")),
            "{:?}",
            report.errors
        );
    }

    #[test]
    fn rejects_a_png_that_is_too_small() {
        let dir = TempDir::new("small-png");
        dir.write("tiny.png", &PNG_SIGNATURE);
        let text = minimal_manifest(
            r#"{ "level": 5, "status": "NOT TESTED", "evidence": [] }"#,
            &screenshot_entry("tiny.png"),
            "",
        );
        let report = validate_manifest(&text, dir.path());
        assert!(
            report
                .errors
                .iter()
                .any(|error| error.contains("must be more than")),
            "{:?}",
            report.errors
        );
        assert!(
            !report
                .errors
                .iter()
                .any(|error| error.contains("is not a PNG")),
            "{:?}",
            report.errors
        );
    }

    #[test]
    fn rejects_an_invalid_schema() {
        let report = validate_manifest(&fixture("invalid-manifest.json"), &fixture_dir());
        assert!(!report.is_valid());
        let expected = [
            "not supported",
            "40 hexadecimal",
            "decimal digits",
            "64 hexadecimal",
            "outside the supported range",
            "duplicated",
            "unknown status",
            "requires a non-empty \"note\"",
            "must not contain \"..\"",
            "positive integer",
        ];
        for needle in expected {
            assert!(
                report.errors.iter().any(|error| error.contains(needle)),
                "no error contains {needle:?}: {:?}",
                report.errors
            );
        }
    }

    #[test]
    fn benchmarks_must_exist_and_be_non_empty() {
        let dir = TempDir::new("benchmarks");
        dir.write("bench.json", b"{\"ramMb\": 4096}\n");
        dir.write("empty.json", b"");
        let text = minimal_manifest(
            r#"{ "level": 5, "status": "NOT TESTED", "evidence": [] }"#,
            "",
            "\"bench.json\", \"empty.json\", \"missing.json\"",
        );
        let report = validate_manifest(&text, dir.path());
        assert!(
            report
                .errors
                .iter()
                .any(|error| error.contains("empty.json") && error.contains("is empty")),
            "{:?}",
            report.errors
        );
        assert!(
            report
                .errors
                .iter()
                .any(|error| error.contains("missing.json") && error.contains("does not exist")),
            "{:?}",
            report.errors
        );
    }

    #[test]
    fn a_graphics_claim_needs_a_listed_screenshot() {
        let dir = TempDir::new("graphics");
        fs::copy(fixture_dir().join("real.png"), dir.path().join("shot.png"))
            .expect("copy real.png");
        dir.write("build.log", b"ok\n");
        let text = minimal_manifest(
            r#"{ "level": 1, "status": "PASS", "evidence": ["build.log"], "note": "Desktop reached" }"#,
            &screenshot_entry("shot.png"),
            "",
        );
        let report = validate_manifest(&text, dir.path());
        assert!(
            report
                .errors
                .iter()
                .any(|error| error.contains("lists no screenshot")),
            "{:?}",
            report.errors
        );
        assert!(
            report
                .errors
                .iter()
                .any(|error| error.contains("not listed in any level's evidence")),
            "{:?}",
            report.errors
        );
    }

    #[test]
    fn accepts_iso8601_timestamps() {
        assert!(is_iso8601("2026-12-20T18:42:11Z"));
        assert!(is_iso8601("2026-12-20T18:42:11.123+01:00"));
        assert!(is_iso8601("2026-12-20 18:42:11"));
        assert!(!is_iso8601("2026-13-20T18:42:11Z"));
        assert!(!is_iso8601("yesterday"));
        assert!(!is_iso8601("2026-12-20T18:42:11+25:00"));
    }

    #[test]
    fn warnings_do_not_make_a_manifest_invalid() {
        let dir = TempDir::new("warnings");
        let text = minimal_manifest(
            r#"{ "level": 5, "status": "NOT TESTED", "evidence": [] }"#,
            "",
            "",
        )
        .replace(
            "\"benchmarks\": []",
            "\"benchmarks\": [], \"futureField\": true",
        );
        let report = validate_manifest(&text, dir.path());
        assert!(report.is_valid(), "{:?}", report.errors);
        assert!(
            report
                .warnings
                .iter()
                .any(|warning| warning.contains("futureField")),
            "{:?}",
            report.warnings
        );
    }

    #[test]
    fn summarizes_malformed_json_without_panicking() {
        let summary = summarize_manifest("not json");
        assert!(!summary.schema.is_valid());
        assert!(summary.rows.is_empty());
        assert!(render_summary_markdown(&summary).contains("Schema: INVALID"));
    }

    #[test]
    fn normalizes_paths_and_rejects_escaping_ones() {
        assert_eq!(
            normalize_relative_path("./logs\\build/./out.txt"),
            Ok("logs/build/out.txt".to_string())
        );
        assert_eq!(
            normalize_relative_path("../outside.txt"),
            Err(PathProblem::Parent)
        );
        assert_eq!(
            normalize_relative_path("C:\\Windows\\win.ini"),
            Err(PathProblem::Absolute)
        );
        assert_eq!(
            normalize_relative_path("/etc/passwd"),
            Err(PathProblem::Absolute)
        );
        assert_eq!(normalize_relative_path("   "), Err(PathProblem::Empty));
        assert_eq!(normalize_relative_path("NUL"), Err(PathProblem::Reserved));
    }

    #[test]
    fn summarizes_levels_as_a_markdown_table() {
        let summary = summarize_manifest(&fixture("valid-manifest.json"));
        assert!(summary.schema.is_valid(), "{:?}", summary.schema.errors);
        assert_eq!(summary.rows.len(), 8);
        let markdown = render_summary_markdown(&summary);
        assert!(markdown.contains("| 1 | PASS |"), "{markdown}");
        assert!(markdown.contains("| 4 | BLOCKED |"), "{markdown}");
        assert!(markdown.contains("| 5 | NOT TESTED |"), "{markdown}");
        assert!(markdown.contains("Schema: valid"), "{markdown}");
    }

    #[test]
    fn renders_json_with_the_valid_flag() {
        let invalid = validate_manifest(&fixture("invalid-manifest.json"), &fixture_dir());
        let json = render_json(&invalid);
        assert!(json.contains("\"valid\": false"), "{json}");
        assert!(json.contains("\"errors\""), "{json}");

        let valid = validate_manifest(&fixture("valid-manifest.json"), &fixture_dir());
        assert!(render_json(&valid).contains("\"valid\": true"));
    }

    #[test]
    fn the_png_fixtures_have_the_expected_signatures() {
        assert!(png_signature(&fixture_dir().join("real.png")).expect("read real.png"));
        assert!(!png_signature(&fixture_dir().join("fake.png")).expect("read fake.png"));
    }
}
