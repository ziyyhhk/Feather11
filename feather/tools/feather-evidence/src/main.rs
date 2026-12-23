//! Command-line front end for feather-evidence.

use std::path::Path;
use std::process::ExitCode;

use feather_evidence::{
    render_json, render_summary_markdown, summarize_manifest, validate_manifest,
};

const USAGE: &str = "usage: feather-evidence validate <manifest> --root <dir> [--json]
       feather-evidence summarize <manifest>";

/// The manifest is valid.
const EXIT_VALID: u8 = 0;
/// The manifest has validation errors.
const EXIT_INVALID: u8 = 1;
/// The command line is wrong.
const EXIT_USAGE: u8 = 2;
/// An input file could not be read.
const EXIT_INPUT: u8 = 3;

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    match run(&args) {
        Ok(code) => ExitCode::from(code),
        Err(Failure::Usage(message)) => {
            eprintln!("feather-evidence: {message}");
            eprintln!("{}", USAGE);
            ExitCode::from(EXIT_USAGE)
        }
        Err(Failure::Input(message)) => {
            eprintln!("feather-evidence: {message}");
            ExitCode::from(EXIT_INPUT)
        }
    }
}

/// Why a command could not produce a validation result.
enum Failure {
    /// Bad command line; exit code 2.
    Usage(String),
    /// Unreadable manifest; exit code 3.
    Input(String),
}

fn run(args: &[String]) -> Result<u8, Failure> {
    match args.first().map(String::as_str) {
        Some("validate") => run_validate(&args[1..]),
        Some("summarize") => run_summarize(&args[1..]),
        Some("-h") | Some("--help") => {
            print_usage();
            Ok(EXIT_VALID)
        }
        Some(other) => Err(Failure::Usage(format!("unknown command '{other}'"))),
        None => Err(Failure::Usage(
            "missing command (expected 'validate' or 'summarize')".to_string(),
        )),
    }
}

fn run_validate(args: &[String]) -> Result<u8, Failure> {
    let mut manifest: Option<&str> = None;
    let mut root: Option<&str> = None;
    let mut json = false;
    let mut iter = args.iter();

    while let Some(arg) = iter.next() {
        match arg.as_str() {
            "-h" | "--help" => {
                print_usage();
                return Ok(EXIT_VALID);
            }
            "--json" => json = true,
            "--root" => {
                let value = iter
                    .next()
                    .ok_or_else(|| Failure::Usage("--root needs a directory".to_string()))?;
                if value.starts_with('-') && value != "-" {
                    return Err(Failure::Usage(format!(
                        "--root needs a directory, got option '{value}'"
                    )));
                }
                if root.is_some() {
                    return Err(Failure::Usage("--root was given more than once".to_string()));
                }
                root = Some(value.as_str());
            }
            other if other.starts_with('-') && other != "-" => {
                return Err(Failure::Usage(format!(
                    "unknown option '{other}' for validate"
                )));
            }
            other => {
                if manifest.is_some() {
                    return Err(Failure::Usage(
                        "validate takes exactly one manifest path".to_string(),
                    ));
                }
                manifest = Some(other);
            }
        }
    }

    let manifest =
        manifest.ok_or_else(|| Failure::Usage("validate needs a manifest path".to_string()))?;
    let root = root.ok_or_else(|| Failure::Usage("validate needs --root <dir>".to_string()))?;

    let text = read_manifest(manifest)?;
    let report = validate_manifest(&text, Path::new(root));

    if json {
        println!("{}", render_json(&report));
    } else {
        for warning in &report.warnings {
            println!("warning: {warning}");
        }
        for error in &report.errors {
            println!("error: {error}");
        }
        if report.is_valid() {
            println!(
                "OK: {manifest} is valid ({} warning(s))",
                report.warnings.len()
            );
        } else {
            println!(
                "INVALID: {manifest} has {} error(s) and {} warning(s)",
                report.errors.len(),
                report.warnings.len()
            );
        }
    }

    Ok(if report.is_valid() {
        EXIT_VALID
    } else {
        EXIT_INVALID
    })
}

fn run_summarize(args: &[String]) -> Result<u8, Failure> {
    let mut manifest: Option<&str> = None;

    for arg in args {
        match arg.as_str() {
            "-h" | "--help" => {
                print_usage();
                return Ok(EXIT_VALID);
            }
            other if other.starts_with('-') && other != "-" => {
                return Err(Failure::Usage(format!(
                    "unknown option '{other}' for summarize"
                )));
            }
            other => {
                if manifest.is_some() {
                    return Err(Failure::Usage(
                        "summarize takes exactly one manifest path".to_string(),
                    ));
                }
                manifest = Some(other);
            }
        }
    }

    let manifest =
        manifest.ok_or_else(|| Failure::Usage("summarize needs a manifest path".to_string()))?;
    let text = read_manifest(manifest)?;
    let summary = summarize_manifest(&text);
    print!("{}", render_summary_markdown(&summary));

    Ok(if summary.schema.is_valid() {
        EXIT_VALID
    } else {
        EXIT_INVALID
    })
}

fn read_manifest(path: &str) -> Result<String, Failure> {
    std::fs::read_to_string(path).map_err(|err| Failure::Input(format!("cannot read {path}: {err}")))
}

fn print_usage() {
    println!("{}", USAGE);
    println!();
    println!("Validates a Feather11 evidence manifest so a release cannot claim a");
    println!("test level without real files behind it.");
    println!();
    println!("Commands:");
    println!("  validate <manifest> --root <dir> [--json]   Check the schema and every referenced file");
    println!("  summarize <manifest>                      Print a Markdown table of levels and statuses");
    println!();
    println!("Options for validate:");
    println!("  --root <dir>   Directory that relative manifest paths are resolved against");
    println!("  --json         Print the report as JSON");
    println!("  -h, --help     Show this help");
}
