//! Command-line front end for feather-wiminfo.

use std::process::ExitCode;

use feather_wiminfo::{parse_images, read_wim_xml, WimImage};

const USAGE: &str = "usage: feather-wiminfo <path> [--json]";

fn main() -> ExitCode {
    let mut path: Option<String> = None;
    let mut json = false;
    let mut positional_only = false;

    for arg in std::env::args().skip(1) {
        if !positional_only {
            match arg.as_str() {
                "--json" => {
                    json = true;
                    continue;
                }
                "-h" | "--help" => {
                    print_usage();
                    return ExitCode::SUCCESS;
                }
                "--" => {
                    positional_only = true;
                    continue;
                }
                other if other.starts_with('-') && other != "-" => {
                    eprintln!("feather-wiminfo: unknown option '{other}'");
                    eprintln!("{}", USAGE);
                    return ExitCode::from(2);
                }
                _ => {}
            }
        }

        if path.is_some() {
            eprintln!("feather-wiminfo: expected exactly one WIM path");
            eprintln!("{}", USAGE);
            return ExitCode::from(2);
        }
        path = Some(arg);
    }

    let path = match path {
        Some(path) => path,
        None => {
            eprintln!("feather-wiminfo: missing WIM path");
            eprintln!("{}", USAGE);
            return ExitCode::from(2);
        }
    };

    let xml = match read_wim_xml(&path) {
        Ok(xml) => xml,
        Err(err) => {
            eprintln!("feather-wiminfo: {err}");
            return ExitCode::from(3);
        }
    };

    let images = parse_images(&xml);
    if json {
        println!("{}", images_to_json(&images));
    } else {
        print_table(&images);
    }

    ExitCode::SUCCESS
}

fn print_usage() {
    println!("{}", USAGE);
    println!();
    println!("Reads WIM/ESD image metadata without mounting, DISM or administrator rights.");
    println!();
    println!("Options:");
    println!("  --json      Print machine-readable JSON instead of a table");
    println!("  -h, --help  Show this help");
}

fn print_table(images: &[WimImage]) {
    if images.is_empty() {
        println!("No images found in the WIM metadata.");
        return;
    }

    let headers = ["INDEX", "ARCH", "BUILD", "SIZE", "NAME", "DESCRIPTION"];
    let mut rows: Vec<[String; 6]> = Vec::with_capacity(images.len());
    for image in images {
        rows.push([
            image.index.to_string(),
            arch_label(&image.arch).to_string(),
            image.build.clone(),
            format_size(image.total_bytes),
            one_line(&image.name),
            one_line(&image.description),
        ]);
    }

    let mut widths = [0usize; 6];
    for (i, header) in headers.iter().enumerate() {
        widths[i] = header.chars().count();
    }
    for row in &rows {
        for (i, cell) in row.iter().enumerate() {
            widths[i] = widths[i].max(cell.chars().count());
        }
    }

    let header_cells = headers.map(|header| header.to_string());
    print_row(&header_cells, &widths);

    let mut separators: [String; 6] = Default::default();
    for (i, width) in widths.iter().enumerate() {
        separators[i] = "-".repeat(*width);
    }
    print_row(&separators, &widths);

    for row in &rows {
        print_row(row, &widths);
    }
}

fn print_row(cells: &[String; 6], widths: &[usize; 6]) {
    let mut line = String::new();
    for (i, cell) in cells.iter().enumerate() {
        if i > 0 {
            line.push_str("  ");
        }
        line.push_str(cell);
        if i + 1 < cells.len() {
            for _ in cell.chars().count()..widths[i] {
                line.push(' ');
            }
        }
    }
    println!("{}", line.trim_end());
}

/// Turns the numeric WIM architecture ID into a familiar label.
fn arch_label(arch: &str) -> &str {
    match arch {
        "0" => "x86",
        "5" => "ARM",
        "9" => "x64",
        "12" => "ARM64",
        other => other,
    }
}

fn format_size(bytes: u64) -> String {
    const KIB: f64 = 1024.0;
    let value = bytes as f64;
    if bytes >= 1024 * 1024 * 1024 {
        format!("{:.2} GiB", value / (KIB * KIB * KIB))
    } else if bytes >= 1024 * 1024 {
        format!("{:.1} MiB", value / (KIB * KIB))
    } else if bytes >= 1024 {
        format!("{:.1} KiB", value / KIB)
    } else {
        format!("{bytes} B")
    }
}

/// Replaces control characters so a value cannot break the table layout.
fn one_line(value: &str) -> String {
    value
        .chars()
        .map(|ch| if ch.is_control() { ' ' } else { ch })
        .collect()
}

fn images_to_json(images: &[WimImage]) -> String {
    if images.is_empty() {
        return "[]".to_string();
    }

    let mut out = String::from("[\n");
    for (i, image) in images.iter().enumerate() {
        out.push_str("  {\n");
        out.push_str(&format!("    \"index\": {},\n", image.index));
        out.push_str(&format!("    \"name\": \"{}\",\n", json_escape(&image.name)));
        out.push_str(&format!(
            "    \"description\": \"{}\",\n",
            json_escape(&image.description)
        ));
        out.push_str(&format!("    \"arch\": \"{}\",\n", json_escape(&image.arch)));
        out.push_str(&format!("    \"build\": \"{}\",\n", json_escape(&image.build)));
        out.push_str(&format!("    \"total_bytes\": {}\n", image.total_bytes));
        out.push_str("  }");
        if i + 1 < images.len() {
            out.push(',');
        }
        out.push('\n');
    }
    out.push(']');
    out
}

fn json_escape(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    for ch in input.chars() {
        match ch {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\u{08}' => out.push_str("\\b"),
            '\u{0C}' => out.push_str("\\f"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            ch if (ch as u32) < 0x20 => out.push_str(&format!("\\u{:04x}", ch as u32)),
            ch => out.push(ch),
        }
    }
    out
}
