//! Schema-tolerant reader and comparison logic for Feather11 VM memory reports.
//!
//! The reports are written by `feather/scripts/Measure-FeatherVM.ps1`
//! (`schemaVersion` 1). Every metric is optional: a metric that is absent or
//! null is reported as not tested, never as zero.

use std::fmt;

use serde::{Deserialize, Serialize};

/// The only report schema version this tool understands.
pub const SUPPORTED_SCHEMA_VERSION: u64 = 1;

/// Bytes in one MiB, matching `$oneMegabyte` in Measure-FeatherVM.ps1.
const BYTES_PER_MIB: f64 = 1_048_576.0;

/// A parsed Feather11 VM memory report.
///
/// Only the fields used by the comparison are modelled; everything else is
/// ignored. Every metric is an `Option`, so a value that is absent or null is
/// never mistaken for zero.
#[derive(Debug, Clone, PartialEq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VmReport {
    /// Report schema version written by the measurement script.
    pub schema_version: u32,
    /// Name and version of the tool that wrote the report.
    #[serde(default)]
    pub tool: Option<ToolInfo>,
    /// ISO 8601 timestamp of when the measurement started.
    #[serde(default)]
    pub timestamp: Option<String>,
    /// Guest computer name.
    #[serde(default)]
    pub hostname: Option<String>,
    /// Operating system the report was taken on.
    #[serde(default)]
    pub os: Option<OsInfo>,
    /// Aggregated metrics.
    #[serde(default)]
    pub summary: Option<Summary>,
    /// Raw samples kept by the measurement script.
    #[serde(default)]
    pub samples: Option<Samples>,
    /// Startup entries found in the guest.
    #[serde(default)]
    pub startup_entries: Vec<StartupEntry>,
    /// Non-fatal problems reported by the measurement script.
    #[serde(default)]
    pub warnings: Vec<String>,
}

/// Name and version of the report producer.
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
pub struct ToolInfo {
    /// Tool name, normally `Measure-FeatherVM`.
    #[serde(default)]
    pub name: Option<String>,
    /// Tool version, for example `1.0.0`.
    #[serde(default)]
    pub version: Option<String>,
}

/// Operating system details from the report.
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct OsInfo {
    /// OS caption, for example `Microsoft Windows 11 Pro`.
    #[serde(default)]
    pub caption: Option<String>,
    /// OS version.
    #[serde(default)]
    pub version: Option<String>,
    /// Build number, possibly with the UBR (`26100.2314`).
    #[serde(default)]
    pub build: Option<String>,
    /// Marketing name such as `24H2`.
    #[serde(default)]
    pub display_version: Option<String>,
    /// Architecture string.
    #[serde(default)]
    pub architecture: Option<String>,
}

/// Aggregated metrics from the `summary` block of the report.
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Summary {
    /// CPU utilisation, in percent.
    #[serde(default)]
    pub cpu_percent: Option<ValueStats>,
    /// Available physical memory, in MB.
    #[serde(default, rename = "availableMB")]
    pub available_mb: Option<ValueStats>,
    /// Commit charge, in MB.
    #[serde(default, rename = "committedMB")]
    pub committed_mb: Option<ValueStats>,
    /// Standby cache, in MB.
    #[serde(default, rename = "standbyCacheMB")]
    pub standby_cache_mb: Option<ValueStats>,
    /// System cache working set, in MB.
    #[serde(default, rename = "cacheMB")]
    pub cache_mb: Option<ValueStats>,
    /// Number of processes.
    #[serde(default)]
    pub process_count: Option<ValueStats>,
    /// Number of running services.
    #[serde(default)]
    pub running_service_count: Option<ValueStats>,
    /// Startup entry counts.
    #[serde(default)]
    pub startup_entries: Option<StartupEntrySummary>,
    /// C: usage.
    #[serde(default)]
    pub system_drive_c: Option<SystemDrive>,
    /// Page file usage, one entry per page file.
    #[serde(default)]
    pub pagefile: Option<Vec<PageFile>>,
    /// Size of hiberfil.sys in bytes, null when hibernation is off.
    #[serde(default)]
    pub hiberfile_bytes: Option<f64>,
}

/// Statistics for one sampled value set.
///
/// The measurement script writes null for every field when nothing could be
/// sampled, so each field is optional.
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
pub struct ValueStats {
    /// Number of samples that went into the statistics.
    #[serde(default)]
    pub samples: Option<u64>,
    /// Mean value.
    #[serde(default)]
    pub average: Option<f64>,
    /// Minimum value.
    #[serde(default)]
    pub min: Option<f64>,
    /// Maximum value.
    #[serde(default)]
    pub max: Option<f64>,
    /// Last sampled value.
    #[serde(default)]
    pub last: Option<f64>,
}

/// Startup entry counts.
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
pub struct StartupEntrySummary {
    /// Total number of entries.
    #[serde(default)]
    pub total: Option<f64>,
    /// Number of enabled entries.
    #[serde(default)]
    pub enabled: Option<f64>,
}

/// C: drive usage in bytes.
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SystemDrive {
    /// Total size in bytes.
    #[serde(default)]
    pub size_bytes: Option<f64>,
    /// Used bytes.
    #[serde(default)]
    pub used_bytes: Option<f64>,
    /// Free bytes.
    #[serde(default)]
    pub free_bytes: Option<f64>,
}

/// One page file entry.
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PageFile {
    /// Page file path.
    #[serde(default)]
    pub name: Option<String>,
    /// Allocated size in MB.
    #[serde(default, rename = "allocatedMB")]
    pub allocated_mb: Option<f64>,
    /// Current usage in MB.
    #[serde(default, rename = "currentUsageMB")]
    pub current_usage_mb: Option<f64>,
    /// Peak usage in MB.
    #[serde(default, rename = "peakUsageMB")]
    pub peak_usage_mb: Option<f64>,
}

/// One startup entry found in the guest.
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
pub struct StartupEntry {
    /// Registry or folder the entry came from.
    #[serde(default)]
    pub source: Option<String>,
    /// Entry name.
    #[serde(default)]
    pub name: Option<String>,
    /// Command line or file path.
    #[serde(default)]
    pub command: Option<String>,
    /// Whether the entry is enabled, when known.
    #[serde(default)]
    pub enabled: Option<bool>,
}

/// Raw sample arrays from the report.
#[derive(Debug, Clone, Default, PartialEq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Samples {
    /// Sample timestamps.
    #[serde(default)]
    pub timestamps: Vec<String>,
    /// CPU utilisation samples.
    #[serde(default)]
    pub cpu_percent: Vec<Option<f64>>,
    /// Available memory samples, in MB.
    #[serde(default, rename = "availableMBytes")]
    pub available_mbytes: Vec<Option<f64>>,
    /// Committed memory samples, in bytes.
    #[serde(default)]
    pub committed_bytes: Vec<Option<f64>>,
    /// Standby cache samples, in bytes.
    #[serde(default)]
    pub standby_cache_bytes: Vec<Option<f64>>,
    /// Cache samples, in bytes.
    #[serde(default)]
    pub cache_bytes: Vec<Option<f64>>,
    /// Process count samples.
    #[serde(default)]
    pub process_count: Vec<Option<f64>>,
    /// Running service count samples.
    #[serde(default)]
    pub running_service_count: Vec<Option<f64>>,
}

/// Unit of a compared metric.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum MetricUnit {
    /// Percent (CPU).
    Percent,
    /// MiB (memory, page file, and byte values converted to MiB).
    Megabytes,
    /// Plain count (processes, services, startup entries).
    Count,
}

/// Why a metric has no comparison.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum NotTestedReason {
    /// The baseline report does not contain the metric.
    MissingInBaseline,
    /// The candidate report does not contain the metric.
    MissingInCandidate,
    /// Neither report contains the metric.
    MissingInBoth,
}

impl NotTestedReason {
    /// Human-readable explanation used in the Markdown table.
    pub fn label(self) -> &'static str {
        match self {
            NotTestedReason::MissingInBaseline => "missing in baseline",
            NotTestedReason::MissingInCandidate => "missing in candidate",
            NotTestedReason::MissingInBoth => "missing in both reports",
        }
    }
}

/// One metric compared between the two reports.
///
/// `baseline`, `candidate` and `delta` are `None` when the metric is not
/// tested; `not_tested` then explains why. A tested metric always has both
/// values and a delta.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct MetricComparison {
    /// Stable machine-readable identifier, for example `available.average`.
    pub key: &'static str,
    /// Human-readable name.
    pub label: &'static str,
    /// Unit of the values.
    pub unit: MetricUnit,
    /// Value in the baseline report.
    pub baseline: Option<f64>,
    /// Value in the candidate report.
    pub candidate: Option<f64>,
    /// Candidate minus baseline.
    pub delta: Option<f64>,
    /// Why the metric could not be compared.
    pub not_tested: Option<NotTestedReason>,
}

impl MetricComparison {
    /// `TESTED` or `NOT TESTED`.
    pub fn status_label(&self) -> &'static str {
        if self.not_tested.is_some() {
            "NOT TESTED"
        } else {
            "TESTED"
        }
    }
}

/// Identifying metadata of one report.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ReportHeader {
    /// Guest computer name.
    pub hostname: Option<String>,
    /// Measurement timestamp.
    pub timestamp: Option<String>,
    /// OS build string.
    pub os_build: Option<String>,
    /// Version of the measurement tool.
    pub tool_version: Option<String>,
    /// Report schema version.
    pub schema_version: u32,
    /// Warnings recorded while measuring.
    pub warnings: Vec<String>,
}

impl ReportHeader {
    /// Extracts the header from a parsed report.
    pub fn from_report(report: &VmReport) -> Self {
        Self {
            hostname: report.hostname.clone(),
            timestamp: report.timestamp.clone(),
            os_build: report.os.as_ref().and_then(|os| os.build.clone()),
            tool_version: report.tool.as_ref().and_then(|tool| tool.version.clone()),
            schema_version: report.schema_version,
            warnings: report.warnings.clone(),
        }
    }
}

/// Result of comparing two reports.
#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct Comparison {
    /// Identity of the baseline report.
    pub baseline: ReportHeader,
    /// Identity of the candidate report.
    pub candidate: ReportHeader,
    /// Every compared metric, in display order.
    pub metrics: Vec<MetricComparison>,
}

/// Why a report could not be parsed.
#[derive(Debug, Clone, PartialEq)]
pub enum ValidationError {
    /// The text is not valid JSON.
    InvalidJson {
        /// Message from the JSON parser.
        message: String,
    },
    /// The JSON document is not an object.
    NotAnObject,
    /// `schemaVersion` is absent.
    MissingSchemaVersion,
    /// `schemaVersion` is not a non-negative integer.
    InvalidSchemaVersion,
    /// `schemaVersion` is a version this tool does not support.
    UnsupportedSchemaVersion {
        /// Version found in the report.
        found: u64,
        /// Version this tool supports.
        supported: u64,
    },
    /// The document has the wrong shape for the Measure-FeatherVM schema.
    InvalidReport {
        /// Message from the deserializer.
        message: String,
    },
}

impl fmt::Display for ValidationError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            ValidationError::InvalidJson { message } => write!(f, "invalid JSON: {}", message),
            ValidationError::NotAnObject => {
                f.write_str("the report root must be a JSON object")
            }
            ValidationError::MissingSchemaVersion => {
                f.write_str("the report has no \"schemaVersion\"")
            }
            ValidationError::InvalidSchemaVersion => {
                f.write_str("\"schemaVersion\" must be a non-negative integer")
            }
            ValidationError::UnsupportedSchemaVersion { found, supported } => write!(
                f,
                "unsupported schemaVersion {} (this tool supports {})",
                found, supported
            ),
            ValidationError::InvalidReport { message } => write!(
                f,
                "the report does not match the Measure-FeatherVM schema: {}",
                message
            ),
        }
    }
}

impl std::error::Error for ValidationError {}

/// Parses one Measure-FeatherVM JSON report.
///
/// Unknown fields are ignored and metrics may be missing; only the document
/// shape and `schemaVersion` are enforced.
pub fn parse_report(text: &str) -> Result<VmReport, ValidationError> {
    let value: serde_json::Value =
        serde_json::from_str(text).map_err(|err| ValidationError::InvalidJson {
            message: err.to_string(),
        })?;

    if !value.is_object() {
        return Err(ValidationError::NotAnObject);
    }

    let schema_version = value
        .get("schemaVersion")
        .ok_or(ValidationError::MissingSchemaVersion)?
        .as_u64()
        .ok_or(ValidationError::InvalidSchemaVersion)?;

    if schema_version != SUPPORTED_SCHEMA_VERSION {
        return Err(ValidationError::UnsupportedSchemaVersion {
            found: schema_version,
            supported: SUPPORTED_SCHEMA_VERSION,
        });
    }

    serde_json::from_value(value).map_err(|err| ValidationError::InvalidReport {
        message: err.to_string(),
    })
}

/// Compares two parsed reports metric by metric.
///
/// A metric that is missing from either report is kept in the result with
/// `None` values and a [`NotTestedReason`]; it is never replaced by zero.
pub fn compare(baseline: &VmReport, candidate: &VmReport) -> Comparison {
    let base = baseline.summary.as_ref();
    let cand = candidate.summary.as_ref();

    let cpu_base = base.and_then(|summary| summary.cpu_percent.as_ref());
    let cpu_cand = cand.and_then(|summary| summary.cpu_percent.as_ref());
    let available_base = base.and_then(|summary| summary.available_mb.as_ref());
    let available_cand = cand.and_then(|summary| summary.available_mb.as_ref());
    let committed_base = base.and_then(|summary| summary.committed_mb.as_ref());
    let committed_cand = cand.and_then(|summary| summary.committed_mb.as_ref());
    let standby_base = base.and_then(|summary| summary.standby_cache_mb.as_ref());
    let standby_cand = cand.and_then(|summary| summary.standby_cache_mb.as_ref());
    let cache_base = base.and_then(|summary| summary.cache_mb.as_ref());
    let cache_cand = cand.and_then(|summary| summary.cache_mb.as_ref());
    let processes_base = base.and_then(|summary| summary.process_count.as_ref());
    let processes_cand = cand.and_then(|summary| summary.process_count.as_ref());
    let services_base = base.and_then(|summary| summary.running_service_count.as_ref());
    let services_cand = cand.and_then(|summary| summary.running_service_count.as_ref());
    let startup_base = base.and_then(|summary| summary.startup_entries.as_ref());
    let startup_cand = cand.and_then(|summary| summary.startup_entries.as_ref());
    let disk_base = base.and_then(|summary| summary.system_drive_c.as_ref());
    let disk_cand = cand.and_then(|summary| summary.system_drive_c.as_ref());
    let pagefile_base = base.and_then(|summary| summary.pagefile.as_deref());
    let pagefile_cand = cand.and_then(|summary| summary.pagefile.as_deref());

    let mut metrics = Vec::new();

    push_stat(
        &mut metrics,
        "cpu.average",
        "CPU average",
        MetricUnit::Percent,
        cpu_base,
        cpu_cand,
        |stats| stats.average,
    );
    push_stat(
        &mut metrics,
        "cpu.max",
        "CPU peak",
        MetricUnit::Percent,
        cpu_base,
        cpu_cand,
        |stats| stats.max,
    );
    push_stat(
        &mut metrics,
        "available.average",
        "Available memory average",
        MetricUnit::Megabytes,
        available_base,
        available_cand,
        |stats| stats.average,
    );
    push_stat(
        &mut metrics,
        "available.min",
        "Available memory minimum",
        MetricUnit::Megabytes,
        available_base,
        available_cand,
        |stats| stats.min,
    );
    push_stat(
        &mut metrics,
        "committed.average",
        "Committed memory average",
        MetricUnit::Megabytes,
        committed_base,
        committed_cand,
        |stats| stats.average,
    );
    push_stat(
        &mut metrics,
        "committed.max",
        "Committed memory peak",
        MetricUnit::Megabytes,
        committed_base,
        committed_cand,
        |stats| stats.max,
    );
    push_stat(
        &mut metrics,
        "standby.average",
        "Standby cache average",
        MetricUnit::Megabytes,
        standby_base,
        standby_cand,
        |stats| stats.average,
    );
    push_stat(
        &mut metrics,
        "cache.average",
        "System cache average",
        MetricUnit::Megabytes,
        cache_base,
        cache_cand,
        |stats| stats.average,
    );
    push_stat(
        &mut metrics,
        "processes.average",
        "Process count average",
        MetricUnit::Count,
        processes_base,
        processes_cand,
        |stats| stats.average,
    );
    push_stat(
        &mut metrics,
        "processes.max",
        "Process count peak",
        MetricUnit::Count,
        processes_base,
        processes_cand,
        |stats| stats.max,
    );
    push_stat(
        &mut metrics,
        "services.average",
        "Running services average",
        MetricUnit::Count,
        services_base,
        services_cand,
        |stats| stats.average,
    );

    metrics.push(entry(
        "startup.total",
        "Startup entries total",
        MetricUnit::Count,
        startup_base.and_then(|startup| startup.total),
        startup_cand.and_then(|startup| startup.total),
    ));
    metrics.push(entry(
        "startup.enabled",
        "Startup entries enabled",
        MetricUnit::Count,
        startup_base.and_then(|startup| startup.enabled),
        startup_cand.and_then(|startup| startup.enabled),
    ));
    metrics.push(entry(
        "disk.used",
        "C: used",
        MetricUnit::Megabytes,
        disk_base
            .and_then(|disk| disk.used_bytes)
            .map(bytes_to_mib),
        disk_cand
            .and_then(|disk| disk.used_bytes)
            .map(bytes_to_mib),
    ));
    metrics.push(entry(
        "disk.free",
        "C: free",
        MetricUnit::Megabytes,
        disk_base
            .and_then(|disk| disk.free_bytes)
            .map(bytes_to_mib),
        disk_cand
            .and_then(|disk| disk.free_bytes)
            .map(bytes_to_mib),
    ));
    metrics.push(entry(
        "pagefile.allocated",
        "Pagefile allocated",
        MetricUnit::Megabytes,
        pagefile_sum(pagefile_base, |pagefile| pagefile.allocated_mb),
        pagefile_sum(pagefile_cand, |pagefile| pagefile.allocated_mb),
    ));
    metrics.push(entry(
        "pagefile.used",
        "Pagefile in use",
        MetricUnit::Megabytes,
        pagefile_sum(pagefile_base, |pagefile| pagefile.current_usage_mb),
        pagefile_sum(pagefile_cand, |pagefile| pagefile.current_usage_mb),
    ));
    metrics.push(entry(
        "hiberfile",
        "Hibernation file",
        MetricUnit::Megabytes,
        base.and_then(|summary| summary.hiberfile_bytes)
            .map(bytes_to_mib),
        cand.and_then(|summary| summary.hiberfile_bytes)
            .map(bytes_to_mib),
    ));

    Comparison {
        baseline: ReportHeader::from_report(baseline),
        candidate: ReportHeader::from_report(candidate),
        metrics,
    }
}

/// Builds one comparison entry from two optional values.
fn entry(
    key: &'static str,
    label: &'static str,
    unit: MetricUnit,
    baseline: Option<f64>,
    candidate: Option<f64>,
) -> MetricComparison {
    let not_tested = match (baseline, candidate) {
        (None, None) => Some(NotTestedReason::MissingInBoth),
        (None, Some(_)) => Some(NotTestedReason::MissingInBaseline),
        (Some(_), None) => Some(NotTestedReason::MissingInCandidate),
        (Some(_), Some(_)) => None,
    };
    let delta = match (baseline, candidate) {
        (Some(baseline), Some(candidate)) => Some(candidate - baseline),
        _ => None,
    };
    MetricComparison {
        key,
        label,
        unit,
        baseline,
        candidate,
        delta,
        not_tested,
    }
}

/// Pushes a comparison of one field of a [`ValueStats`] pair.
fn push_stat(
    out: &mut Vec<MetricComparison>,
    key: &'static str,
    label: &'static str,
    unit: MetricUnit,
    baseline: Option<&ValueStats>,
    candidate: Option<&ValueStats>,
    pick: fn(&ValueStats) -> Option<f64>,
) {
    out.push(entry(
        key,
        label,
        unit,
        baseline.and_then(pick),
        candidate.and_then(pick),
    ));
}

/// Sums one field over all page file entries.
///
/// Returns `None` when there are no entries or no entry carries the field, so
/// an empty list is not reported as zero.
fn pagefile_sum(entries: Option<&[PageFile]>, pick: fn(&PageFile) -> Option<f64>) -> Option<f64> {
    let entries = entries?;
    let mut sum = 0.0;
    let mut any = false;
    for entry in entries {
        if let Some(value) = pick(entry) {
            sum += value;
            any = true;
        }
    }
    if any {
        Some(sum)
    } else {
        None
    }
}

/// Converts bytes to MiB.
fn bytes_to_mib(bytes: f64) -> f64 {
    bytes / BYTES_PER_MIB
}

#[cfg(test)]
mod tests {
    use super::*;

    fn fixture(name: &str) -> String {
        let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("tests")
            .join("fixtures")
            .join(name);
        std::fs::read_to_string(&path)
            .unwrap_or_else(|err| panic!("could not read {}: {err}", path.display()))
    }

    fn baseline() -> VmReport {
        parse_report(&fixture("baseline.json")).expect("baseline fixture is valid")
    }

    fn candidate() -> VmReport {
        parse_report(&fixture("candidate.json")).expect("candidate fixture is valid")
    }

    fn find<'a>(comparison: &'a Comparison, key: &str) -> &'a MetricComparison {
        comparison
            .metrics
            .iter()
            .find(|metric| metric.key == key)
            .unwrap_or_else(|| panic!("metric '{}' not found", key))
    }

    #[test]
    fn parses_a_realistic_report() {
        let report = baseline();
        assert_eq!(report.schema_version, 1);
        assert_eq!(report.hostname.as_deref(), Some("FEATHER-VM"));
        assert_eq!(
            report.tool.as_ref().and_then(|tool| tool.version.as_deref()),
            Some("1.0.0")
        );
        assert_eq!(
            report.os.as_ref().and_then(|os| os.build.as_deref()),
            Some("26100.2314")
        );
        assert_eq!(report.startup_entries.len(), 2);

        let summary = report.summary.as_ref().expect("summary is present");
        let cpu = summary.cpu_percent.as_ref().expect("cpuPercent is present");
        assert_eq!(cpu.samples, Some(118));
        assert_eq!(cpu.average, Some(3.42));
        assert_eq!(cpu.max, Some(18.75));

        // A null statistic stays None: it must never become zero.
        let cache = summary.cache_mb.as_ref().expect("cacheMB is present");
        assert_eq!(cache.average, None);
        assert_eq!(summary.hiberfile_bytes, None);

        let pagefile = summary.pagefile.as_ref().expect("pagefile is present");
        assert_eq!(pagefile.len(), 1);
        assert_eq!(pagefile[0].allocated_mb, Some(1024.0));

        let samples = report.samples.as_ref().expect("samples are present");
        assert_eq!(samples.standby_cache_bytes.len(), 3);
        assert_eq!(samples.standby_cache_bytes[1], None);
        assert_eq!(samples.cache_bytes[2], None);
    }

    #[test]
    fn compares_a_full_report() {
        let comparison = compare(&baseline(), &candidate());
        assert_eq!(comparison.baseline.hostname.as_deref(), Some("FEATHER-VM"));
        assert_eq!(comparison.candidate.warnings.len(), 0);
        assert_eq!(comparison.metrics.len(), 18);

        let cpu = find(&comparison, "cpu.average");
        assert_eq!(cpu.baseline, Some(3.42));
        assert_eq!(cpu.candidate, Some(2.18));
        assert_eq!(cpu.delta, Some(2.18 - 3.42));
        assert_eq!(cpu.not_tested, None);
        assert_eq!(cpu.status_label(), "TESTED");

        let available = find(&comparison, "available.average");
        assert_eq!(available.baseline, Some(2384.51));
        assert_eq!(available.candidate, Some(2903.77));
        assert_eq!(available.delta, Some(2903.77 - 2384.51));

        let processes = find(&comparison, "processes.max");
        assert_eq!(processes.baseline, Some(131.0));
        assert_eq!(processes.candidate, Some(104.0));

        let startup = find(&comparison, "startup.enabled");
        assert_eq!(startup.baseline, Some(11.0));
        assert_eq!(startup.candidate, Some(7.0));

        let pagefile = find(&comparison, "pagefile.allocated");
        assert_eq!(pagefile.baseline, Some(1024.0));
        assert_eq!(pagefile.candidate, Some(768.0));
        assert_eq!(pagefile.delta, Some(768.0 - 1024.0));
    }

    #[test]
    fn missing_metrics_are_not_tested() {
        let comparison = compare(&baseline(), &candidate());

        let standby = find(&comparison, "standby.average");
        assert_eq!(standby.baseline, Some(812.47));
        assert_eq!(standby.candidate, None);
        assert_eq!(standby.delta, None);
        assert_eq!(
            standby.not_tested,
            Some(NotTestedReason::MissingInCandidate)
        );
        assert_eq!(standby.status_label(), "NOT TESTED");
        assert_eq!(
            standby.not_tested.map(NotTestedReason::label),
            Some("missing in candidate")
        );

        let hiberfile = find(&comparison, "hiberfile");
        assert_eq!(hiberfile.baseline, None);
        assert_eq!(hiberfile.candidate, Some(3072.0));
        assert_eq!(
            hiberfile.not_tested,
            Some(NotTestedReason::MissingInBaseline)
        );

        let cache = find(&comparison, "cache.average");
        assert_eq!(cache.baseline, None);
        assert_eq!(cache.candidate, None);
        assert_eq!(cache.delta, None);
        assert_eq!(cache.not_tested, Some(NotTestedReason::MissingInBoth));
    }

    #[test]
    fn comparing_a_report_with_itself_has_zero_delta() {
        let report = baseline();
        let comparison = compare(&report, &report);

        let cpu = find(&comparison, "cpu.average");
        assert_eq!(cpu.delta, Some(0.0));
        assert_eq!(cpu.not_tested, None);

        // Metrics the report does not contain stay untested even then.
        let hiberfile = find(&comparison, "hiberfile");
        assert_eq!(hiberfile.not_tested, Some(NotTestedReason::MissingInBoth));
    }

    #[test]
    fn rejects_an_invalid_schema() {
        let error = parse_report(&fixture("invalid.json")).expect_err("invalid fixture must fail");
        assert!(
            matches!(error, ValidationError::InvalidReport { .. }),
            "unexpected error: {}",
            error
        );
    }

    #[test]
    fn rejects_malformed_json_and_wrong_shape() {
        assert!(matches!(
            parse_report("not json"),
            Err(ValidationError::InvalidJson { .. })
        ));
        assert_eq!(parse_report("[]"), Err(ValidationError::NotAnObject));
        assert_eq!(parse_report("{}"), Err(ValidationError::MissingSchemaVersion));
        assert_eq!(
            parse_report(r#"{"schemaVersion":"one"}"#),
            Err(ValidationError::InvalidSchemaVersion)
        );
        assert_eq!(
            parse_report(r#"{"schemaVersion":2}"#),
            Err(ValidationError::UnsupportedSchemaVersion {
                found: 2,
                supported: 1
            })
        );
    }
}
