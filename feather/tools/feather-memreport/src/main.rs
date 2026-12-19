//! Command-line front end for feather-memreport.

use std::process::ExitCode;

use feather_memreport::{compare, parse_report, Comparison, MetricComparison, MetricUnit, VmReport};

const USAGE: &str = "usage: feather-memreport validate <path>
       feather-memreport compare <baseline> <candidate> [--json] [--output <path>]";

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    match run(&args) {
        Ok(()) => ExitCode::SUCCESS,
        Err(Failure::Usage(message)) => {
            eprintln!("feather-memreport: {}", message);
            eprintln!("{}", USAGE);
            ExitCode::from(2)
        }
        Err(Failure::Report(message)) => {
            eprintln!("feather-memreport: {}", message);
            ExitCode::from(3)
        }
    }
}

/// Why a command failed.
#[derive(Debug)]
enum Failure {
    /// Bad command line; exit code 2.
    Usage(String),
    /// Unreadable or invalid report, or an output error; exit code 3.
    Report(String),
}

fn run(args: &[String]) -> Result<(), Failure> {
    match args.first().map(String::as_str) {
        Some("validate") => run_validate(&args[1..]),
        Some("compare") => run_compare(&args[1..]),
        Some("-h") | Some("--help") => {
            print_usage();
            Ok(())
        }
        Some(other) => Err(Failure::Usage(format!("unknown command '{}'", other))),
        None => Err(Failure::Usage(
            "missing command (expected 'validate' or 'compare')".to_string(),
        )),
    }
}

fn run_validate(args: &[String]) -> Result<(), Failure> {
    let mut path: Option<&str> = None;

    for arg in args {
        match arg.as_str() {
            "-h" | "--help" => {
                print_usage();
                return Ok(());
            }
            other if other.starts_with('-') && other != "-" => {
                return Err(Failure::Usage(format!(
                    "unknown option '{}' for validate",
                    other
                )));
            }
            other => {
                if path.is_some() {
                    return Err(Failure::Usage(
                        "validate takes exactly one report path".to_string(),
                    ));
                }
                path = Some(other);
            }
        }
    }

    let path = path.ok_or_else(|| Failure::Usage("validate needs a report path".to_string()))?;
    let report = load_report(path)?;
    println!(
        "OK: {} is a valid Feather11 VM report (schemaVersion {}, host {}, timestamp {}).",
        path,
        report.schema_version,
        report.hostname.as_deref().unwrap_or("not reported"),
        report.timestamp.as_deref().unwrap_or("not reported")
    );
    Ok(())
}

fn run_compare(args: &[String]) -> Result<(), Failure> {
    let mut paths: Vec<&str> = Vec::new();
    let mut json = false;
    let mut output: Option<&str> = None;
    let mut iter = args.iter();

    while let Some(arg) = iter.next() {
        match arg.as_str() {
            "-h" | "--help" => {
                print_usage();
                return Ok(());
            }
            "--json" => json = true,
            "--output" => {
                let value = iter
                    .next()
                    .ok_or_else(|| Failure::Usage("--output needs a file path".to_string()))?;
                if value.starts_with('-') && value != "-" {
                    return Err(Failure::Usage(format!(
                        "--output needs a file path, got option '{}'",
                        value
                    )));
                }
                output = Some(value.as_str());
            }
            other if other.starts_with('-') && other != "-" => {
                return Err(Failure::Usage(format!(
                    "unknown option '{}' for compare",
                    other
                )));
            }
            other => {
                if paths.len() == 2 {
                    return Err(Failure::Usage(
                        "compare takes exactly two report paths".to_string(),
                    ));
                }
                paths.push(other);
            }
        }
    }

    if paths.len() != 2 {
        return Err(Failure::Usage(
            "compare needs a baseline and a candidate report".to_string(),
        ));
    }

    let baseline = load_report(paths[0])?;
    let candidate = load_report(paths[1])?;
    let comparison = compare(&baseline, &candidate);

    let rendered = if json {
        render_json(&comparison)?
    } else {
        render_markdown(&comparison)
    };

    match output {
        Some(path) => {
            std::fs::write(path, &rendered)
                .map_err(|err| Failure::Report(format!("cannot write {}: {}", path, err)))?;
            println!("Wrote {}", path);
        }
        None => print!("{}", rendered),
    }

    Ok(())
}

fn load_report(path: &str) -> Result<VmReport, Failure> {
    let text = std::fs::read_to_string(path)
        .map_err(|err| Failure::Report(format!("cannot read {}: {}", path, err)))?;
    parse_report(&text)
        .map_err(|err| Failure::Report(format!("{} is not a valid report: {}", path, err)))
}

fn print_usage() {
    println!("{}", USAGE);
    println!();
    println!("Compares Feather11 VM memory reports written by Measure-FeatherVM.ps1.");
    println!();
    println!("Commands:");
    println!("  validate <path>                  Check that a report matches the expected schema");
    println!("  compare <baseline> <candidate>   Compare two reports");
    println!();
    println!("Options for compare:");
    println!("  --json            Print machine-readable JSON instead of the Markdown table");
    println!("  --output <path>   Write the output to a file instead of stdout");
    println!("  -h, --help        Show this help");
}

/// Renders the comparison as a Markdown document.
fn render_markdown(comparison: &Comparison) -> String {
    let mut out = String::new();
    out.push_str("# Feather11 VM memory comparison\n\n");

    out.push_str("| Field | Baseline | Candidate |\n");
    out.push_str("| --- | --- | --- |\n");
    push_meta_row(
        &mut out,
        "Host",
        comparison.baseline.hostname.as_deref(),
        comparison.candidate.hostname.as_deref(),
    );
    push_meta_row(
        &mut out,
        "Timestamp",
        comparison.baseline.timestamp.as_deref(),
        comparison.candidate.timestamp.as_deref(),
    );
    push_meta_row(
        &mut out,
        "OS build",
        comparison.baseline.os_build.as_deref(),
        comparison.candidate.os_build.as_deref(),
    );
    push_meta_row(
        &mut out,
        "Measure-FeatherVM",
        comparison.baseline.tool_version.as_deref(),
        comparison.candidate.tool_version.as_deref(),
    );
    out.push('\n');

    out.push_str("| Metric | Baseline | Candidate | Delta | Notes |\n");
    out.push_str("| --- | ---: | ---: | ---: | --- |\n");
    let mut not_tested = 0usize;
    for metric in &comparison.metrics {
        if metric.not_tested.is_some() {
            not_tested += 1;
        }
        out.push_str(&format!(
            "| {} | {} | {} | {} | {} |\n",
            md_cell(metric.label),
            value_cell(metric.baseline, metric.unit),
            value_cell(metric.candidate, metric.unit),
            delta_cell(metric),
            note_cell(metric),
        ));
    }
    out.push('\n');
    out.push_str(&format!(
        "{} metrics compared, {} not tested. Delta is candidate minus baseline.\n",
        comparison.metrics.len(),
        not_tested
    ));

    if !comparison.baseline.warnings.is_empty() || !comparison.candidate.warnings.is_empty() {
        out.push_str("\n## Warnings\n\n");
        for warning in &comparison.baseline.warnings {
            out.push_str(&format!("- baseline: {}\n", md_cell(warning)));
        }
        for warning in &comparison.candidate.warnings {
            out.push_str(&format!("- candidate: {}\n", md_cell(warning)));
        }
    }

    out
}

fn push_meta_row(out: &mut String, field: &str, baseline: Option<&str>, candidate: Option<&str>) {
    out.push_str(&format!(
        "| {} | {} | {} |\n",
        field,
        meta_value(baseline),
        meta_value(candidate)
    ));
}

fn meta_value(value: Option<&str>) -> String {
    match value {
        Some(value) => md_cell(value),
        None => "not reported".to_string(),
    }
}

fn value_cell(value: Option<f64>, unit: MetricUnit) -> String {
    match value {
        Some(value) => format_value(value, unit),
        None => "NOT TESTED".to_string(),
    }
}

fn delta_cell(metric: &MetricComparison) -> String {
    match metric.delta {
        Some(delta) => format_delta(delta, metric.unit),
        None => "NOT TESTED".to_string(),
    }
}

fn note_cell(metric: &MetricComparison) -> String {
    match metric.not_tested {
        Some(reason) => format!("{}: {}", metric.status_label(), reason.label()),
        None => String::new(),
    }
}

fn format_value(value: f64, unit: MetricUnit) -> String {
    format_number(value, unit, false)
}

fn format_delta(delta: f64, unit: MetricUnit) -> String {
    format_number(delta, unit, true)
}

fn format_number(value: f64, unit: MetricUnit, signed: bool) -> String {
    let suffix = match unit {
        MetricUnit::Percent => " %",
        MetricUnit::Megabytes => " MB",
        MetricUnit::Count => "",
    };
    let number = if unit == MetricUnit::Count && value.fract() == 0.0 {
        if signed {
            format!("{:+.0}", value)
        } else {
            format!("{:.0}", value)
        }
    } else if signed {
        format!("{:+.2}", value)
    } else {
        format!("{:.2}", value)
    };
    format!("{}{}", number, suffix)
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

/// Renders the comparison as JSON, adding a `status` field to every metric.
fn render_json(comparison: &Comparison) -> Result<String, Failure> {
    let mut value = serde_json::to_value(comparison)
        .map_err(|err| Failure::Report(format!("cannot serialize the comparison: {}", err)))?;

    if let Some(metrics) = value
        .get_mut("metrics")
        .and_then(|metrics| metrics.as_array_mut())
    {
        for (metric, json) in comparison.metrics.iter().zip(metrics.iter_mut()) {
            if let Some(object) = json.as_object_mut() {
                object.insert(
                    "status".to_string(),
                    serde_json::Value::String(metric.status_label().to_string()),
                );
            }
        }
    }

    let text = serde_json::to_string_pretty(&value)
        .map_err(|err| Failure::Report(format!("cannot serialize the comparison: {}", err)))?;
    Ok(format!("{}\n", text))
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

    fn comparison() -> Comparison {
        let baseline = parse_report(&fixture("baseline.json")).expect("baseline fixture");
        let candidate = parse_report(&fixture("candidate.json")).expect("candidate fixture");
        compare(&baseline, &candidate)
    }

    #[test]
    fn markdown_marks_missing_metrics_as_not_tested() {
        let markdown = render_markdown(&comparison());
        assert!(markdown.contains("NOT TESTED"));
        assert!(markdown.contains("missing in candidate"));
        assert!(markdown.contains("812.47 MB"));
        assert!(markdown.contains("## Warnings"));
    }

    #[test]
    fn json_output_includes_status() {
        let json = render_json(&comparison()).expect("render JSON");
        assert!(json.contains("\"status\": \"NOT TESTED\""));
        assert!(json.contains("\"status\": \"TESTED\""));
        assert!(json.contains("\"notTested\": \"missingInCandidate\""));
    }
}
