//! Dependency-free reader for the XML metadata resource inside WIM/ESD files.
//!
//! WIM files keep a UTF-16LE XML document with the image catalogue in the
//! header. Reading it needs no mount, no DISM and no administrator rights.

use std::fmt;
use std::fs::File;
use std::io::{Read, Seek, SeekFrom};
use std::path::Path;

/// Signature at the start of every WIM/ESD file.
const WIM_MAGIC: [u8; 8] = *b"MSWIM\0\0\0";
/// Offset of the XML resource descriptor within the WIM header.
const XML_RESOURCE_DESCRIPTOR_OFFSET: u64 = 0x48;
/// Length of a WIM resource descriptor.
const RESOURCE_DESCRIPTOR_SIZE: usize = 24;

/// Errors that can occur while reading WIM metadata.
#[derive(Debug)]
pub enum WimError {
    /// The file could not be opened or read.
    Io(std::io::Error),
    /// The file does not start with the `MSWIM` signature.
    NotAWim,
    /// The header has no XML resource (zero offset or size). Encrypted ESD
    /// images can look like this.
    NoXmlMetadata,
    /// The file is shorter than its header, or the XML resource points past
    /// the end of the file.
    Truncated,
    /// The XML resource is not valid UTF-16LE.
    InvalidXmlEncoding,
}

impl fmt::Display for WimError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            WimError::Io(err) => write!(f, "I/O error: {err}"),
            WimError::NotAWim => f.write_str("not a WIM file (missing MSWIM signature)"),
            WimError::NoXmlMetadata => f.write_str("WIM has no XML metadata resource"),
            WimError::Truncated => {
                f.write_str("WIM is truncated or its XML metadata lies outside the file")
            }
            WimError::InvalidXmlEncoding => f.write_str("XML metadata is not valid UTF-16LE XML"),
        }
    }
}

impl std::error::Error for WimError {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        match self {
            WimError::Io(err) => Some(err),
            _ => None,
        }
    }
}

impl From<std::io::Error> for WimError {
    fn from(err: std::io::Error) -> Self {
        WimError::Io(err)
    }
}

/// Metadata for a single image (edition) inside a WIM/ESD.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct WimImage {
    /// Image index as stored in the metadata (normally 1-based).
    pub index: u32,
    /// Edition name, for example `Windows 11 Pro`.
    pub name: String,
    /// Edition description, often the same as the name.
    pub description: String,
    /// WIM architecture ID (`0` x86, `5` ARM, `9` x64, `12` ARM64).
    pub arch: String,
    /// Version assembled from `MAJOR.MINOR.BUILD` when present.
    pub build: String,
    /// Uncompressed size of the image in bytes.
    pub total_bytes: u64,
}

/// Reads the XML metadata document from a WIM/ESD file.
///
/// Only the header and the XML resource are read; the image payload is never
/// touched. The returned string is the raw XML (without a leading BOM).
pub fn read_wim_xml(path: impl AsRef<Path>) -> Result<String, WimError> {
    let mut file = File::open(path)?;
    let file_len = file.metadata()?.len();

    let mut magic = [0u8; 8];
    read_exact(&mut file, &mut magic)?;
    if magic != WIM_MAGIC {
        return Err(WimError::NotAWim);
    }

    if file_len < XML_RESOURCE_DESCRIPTOR_OFFSET + RESOURCE_DESCRIPTOR_SIZE as u64 {
        return Err(WimError::Truncated);
    }

    file.seek(SeekFrom::Start(XML_RESOURCE_DESCRIPTOR_OFFSET))?;
    let mut descriptor = [0u8; RESOURCE_DESCRIPTOR_SIZE];
    read_exact(&mut file, &mut descriptor)?;

    // The first 56 bits hold the resource size; the top byte holds flags.
    let mut size_bytes = [0u8; 8];
    size_bytes[..7].copy_from_slice(&descriptor[..7]);
    let size = u64::from_le_bytes(size_bytes);
    let offset = u64_le(&descriptor[8..16]);
    let _uncompressed_size = u64_le(&descriptor[16..24]);

    // Encrypted ESDs can expose an empty XML resource descriptor.
    if offset == 0 || size == 0 {
        return Err(WimError::NoXmlMetadata);
    }

    let end = offset.checked_add(size).ok_or(WimError::Truncated)?;
    if end > file_len {
        return Err(WimError::Truncated);
    }

    let size = usize::try_from(size).map_err(|_| WimError::Truncated)?;
    file.seek(SeekFrom::Start(offset))?;
    let mut xml_bytes = vec![0u8; size];
    read_exact(&mut file, &mut xml_bytes)?;

    let xml = decode_utf16le(&xml_bytes)?;
    // Encrypted or otherwise unreadable metadata decodes to something that is
    // not the WIM catalogue at all; do not pretend it is.
    if !xml.contains("<WIM") {
        return Err(WimError::InvalidXmlEncoding);
    }
    Ok(xml)
}

/// Extracts the image entries from a WIM XML metadata document.
///
/// Missing fields are tolerated: unknown values become empty strings or `0`.
pub fn parse_images(xml: &str) -> Vec<WimImage> {
    let mut images = Vec::new();
    let mut rest = xml;
    let mut ordinal = 0u32;

    while let Some(start) = image_start(rest) {
        let after = &rest[start..];
        let Some(tag_end) = after.find('>') else {
            break;
        };
        let image_tag = &after["<IMAGE".len()..tag_end];
        let body_and_rest = &after[tag_end + 1..];
        let Some(close) = body_and_rest.find("</IMAGE>") else {
            break;
        };
        let body = &body_and_rest[..close];
        ordinal += 1;

        let index = parse_index_attr(image_tag)
            .or_else(|| find_tag(body, "INDEX").and_then(|value| value.parse().ok()))
            .unwrap_or(ordinal);

        let version = find_tag(body, "VERSION").unwrap_or(body);
        let mut version_parts = Vec::new();
        for version_tag in ["MAJOR", "MINOR", "BUILD"] {
            if let Some(value) = find_tag(version, version_tag) {
                if !value.is_empty() {
                    version_parts.push(value);
                }
            }
        }

        images.push(WimImage {
            index,
            name: decode_xml_entities(find_tag(body, "NAME").unwrap_or_default()),
            description: decode_xml_entities(find_tag(body, "DESCRIPTION").unwrap_or_default()),
            arch: find_tag(body, "ARCH").unwrap_or_default().to_string(),
            build: version_parts.join("."),
            total_bytes: find_tag(body, "TOTALBYTES")
                .and_then(|value| value.parse().ok())
                .unwrap_or(0),
        });

        rest = &body_and_rest[close + "</IMAGE>".len()..];
    }

    images
}

fn read_exact(reader: &mut impl Read, buffer: &mut [u8]) -> Result<(), WimError> {
    reader.read_exact(buffer).map_err(|err| {
        if err.kind() == std::io::ErrorKind::UnexpectedEof {
            WimError::Truncated
        } else {
            WimError::Io(err)
        }
    })
}

fn u64_le(bytes: &[u8]) -> u64 {
    let mut value = [0u8; 8];
    value.copy_from_slice(bytes);
    u64::from_le_bytes(value)
}

fn decode_utf16le(bytes: &[u8]) -> Result<String, WimError> {
    if bytes.len() % 2 != 0 {
        return Err(WimError::InvalidXmlEncoding);
    }

    let bytes = if bytes.starts_with(&[0xFF, 0xFE]) {
        &bytes[2..]
    } else if bytes.starts_with(&[0xFE, 0xFF]) {
        // Big-endian UTF-16 is not what WIM metadata uses.
        return Err(WimError::InvalidXmlEncoding);
    } else {
        bytes
    };

    let units: Vec<u16> = bytes
        .chunks_exact(2)
        .map(|pair| u16::from_le_bytes([pair[0], pair[1]]))
        .collect();

    Ok(String::from_utf16_lossy(&units))
}

/// Finds the next `<IMAGE` opening tag that is not part of a longer name.
fn image_start(input: &str) -> Option<usize> {
    let mut from = 0;
    while let Some(relative) = input[from..].find("<IMAGE") {
        let absolute = from + relative;
        let next = input[absolute + "<IMAGE".len()..].chars().next();
        if matches!(next, Some(ch) if ch == '>' || ch.is_whitespace()) {
            return Some(absolute);
        }
        from = absolute + "<IMAGE".len();
    }
    None
}

/// Returns the trimmed text of the first `<tag>...</tag>` pair.
fn find_tag<'a>(haystack: &'a str, tag: &str) -> Option<&'a str> {
    let open = format!("<{tag}>");
    let start = haystack.find(open.as_str())? + open.len();
    let rest = &haystack[start..];
    let close = format!("</{tag}>");
    let end = rest.find(close.as_str())?;
    Some(rest[..end].trim())
}

/// Reads `INDEX="1"` (or single quotes) from an `<IMAGE ...>` opening tag.
fn parse_index_attr(image_tag: &str) -> Option<u32> {
    let index = image_tag.find("INDEX")?;
    let rest = image_tag[index + "INDEX".len()..].trim_start();
    let rest = rest.strip_prefix('=')?.trim_start();
    let quote = rest.chars().next()?;
    if quote != '"' && quote != '\'' {
        return None;
    }
    let value = &rest[quote.len_utf8()..];
    let end = value.find(quote)?;
    value[..end].trim().parse().ok()
}

/// Decodes the XML entities that commonly appear in edition names.
fn decode_xml_entities(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    let mut rest = input;

    while let Some(amp) = rest.find('&') {
        out.push_str(&rest[..amp]);
        let after = &rest[amp..];
        if let Some(semi) = after.find(';') {
            let entity = &after[1..semi];
            let decoded = match entity {
                "amp" => Some('&'),
                "lt" => Some('<'),
                "gt" => Some('>'),
                "quot" => Some('"'),
                "apos" => Some('\''),
                _ if entity.starts_with("#x") || entity.starts_with("#X") => {
                    u32::from_str_radix(&entity[2..], 16)
                        .ok()
                        .and_then(char::from_u32)
                }
                _ if entity.starts_with('#') => entity[1..]
                    .parse::<u32>()
                    .ok()
                    .and_then(char::from_u32),
                _ => None,
            };
            if let Some(ch) = decoded {
                out.push(ch);
                rest = &after[semi + 1..];
                continue;
            }
        }
        out.push('&');
        rest = &after[1..];
    }

    out.push_str(rest);
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::path::PathBuf;
    use std::sync::atomic::{AtomicU64, Ordering};

    const SAMPLE_XML: &str = r#"<?xml version="1.0" encoding="utf-8"?>
<WIM>
  <TOTALBYTES>5000000000</TOTALBYTES>
  <IMAGE INDEX="1">
    <WINDOWS>
      <ARCH>9</ARCH>
      <VERSION>
        <MAJOR>10</MAJOR>
        <MINOR>0</MINOR>
        <BUILD>22621</BUILD>
      </VERSION>
    </WINDOWS>
    <NAME>Windows 11 Home</NAME>
    <DESCRIPTION>Windows 11 Home</DESCRIPTION>
    <TOTALBYTES>2500000000</TOTALBYTES>
  </IMAGE>
  <IMAGE INDEX="2">
    <WINDOWS>
      <ARCH>9</ARCH>
      <VERSION>
        <MAJOR>10</MAJOR>
        <MINOR>0</MINOR>
        <BUILD>22631</BUILD>
      </VERSION>
    </WINDOWS>
    <NAME>Windows 11 Pro</NAME>
    <DESCRIPTION>Windows 11 Pro</DESCRIPTION>
    <TOTALBYTES>3000000000</TOTALBYTES>
  </IMAGE>
</WIM>
"#;

    struct TempWim(PathBuf);

    impl Drop for TempWim {
        fn drop(&mut self) {
            let _ = std::fs::remove_file(&self.0);
        }
    }

    fn unique_path() -> PathBuf {
        static COUNTER: AtomicU64 = AtomicU64::new(0);
        let counter = COUNTER.fetch_add(1, Ordering::Relaxed);
        let nanos = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|duration| duration.as_nanos())
            .unwrap_or(0);
        std::env::temp_dir().join(format!(
            "feather-wiminfo-{}-{nanos}-{counter}.wim",
            std::process::id()
        ))
    }

    fn write_temp(contents: &[u8]) -> TempWim {
        let path = unique_path();
        std::fs::write(&path, contents).expect("write temporary WIM");
        TempWim(path)
    }

    fn utf16le_with_bom(text: &str) -> Vec<u8> {
        let mut bytes = vec![0xFF, 0xFE];
        for unit in text.encode_utf16() {
            bytes.extend_from_slice(&unit.to_le_bytes());
        }
        bytes
    }

    fn sample_wim() -> Vec<u8> {
        let xml = utf16le_with_bom(SAMPLE_XML);
        let header_len = 0xD0usize;
        let mut wim = vec![0u8; header_len];
        wim[..8].copy_from_slice(&WIM_MAGIC);
        wim[8..12].copy_from_slice(&(header_len as u32).to_le_bytes());
        wim[12..16].copy_from_slice(&0x0001_0d00u32.to_le_bytes());

        let offset = header_len as u64;
        let size = xml.len() as u64;
        let descriptor = &mut wim[0x48..0x48 + RESOURCE_DESCRIPTOR_SIZE];
        descriptor[..7].copy_from_slice(&size.to_le_bytes()[..7]);
        descriptor[7] = 0;
        descriptor[8..16].copy_from_slice(&offset.to_le_bytes());
        descriptor[16..24].copy_from_slice(&size.to_le_bytes());

        wim.extend_from_slice(&xml);
        wim
    }

    #[test]
    fn reads_and_parses_xml_metadata() {
        let file = write_temp(&sample_wim());
        let xml = read_wim_xml(&file.0).expect("read WIM XML");
        assert!(xml.contains("<WIM>"));

        let images = parse_images(&xml);
        assert_eq!(images.len(), 2);

        assert_eq!(images[0].index, 1);
        assert_eq!(images[0].name, "Windows 11 Home");
        assert_eq!(images[0].description, "Windows 11 Home");
        assert_eq!(images[0].arch, "9");
        assert_eq!(images[0].build, "10.0.22621");
        assert_eq!(images[0].total_bytes, 2_500_000_000);

        assert_eq!(images[1].index, 2);
        assert_eq!(images[1].name, "Windows 11 Pro");
        assert_eq!(images[1].build, "10.0.22631");
        assert_eq!(images[1].total_bytes, 3_000_000_000);
    }

    #[test]
    fn rejects_invalid_magic() {
        let mut wim = sample_wim();
        wim[0] = b'X';
        let file = write_temp(&wim);
        assert!(matches!(read_wim_xml(&file.0), Err(WimError::NotAWim)));
    }

    #[test]
    fn reports_missing_xml_resource() {
        let mut wim = sample_wim();
        for byte in &mut wim[0x48..0x48 + RESOURCE_DESCRIPTOR_SIZE] {
            *byte = 0;
        }
        let file = write_temp(&wim);
        assert!(matches!(read_wim_xml(&file.0), Err(WimError::NoXmlMetadata)));
    }

    #[test]
    fn reports_truncated_xml_resource() {
        let wim = sample_wim();
        let file = write_temp(&wim[..wim.len() - 2]);
        assert!(matches!(read_wim_xml(&file.0), Err(WimError::Truncated)));
    }

    #[test]
    fn rejects_odd_length_utf16() {
        let mut wim = sample_wim();
        let descriptor = &mut wim[0x48..0x48 + RESOURCE_DESCRIPTOR_SIZE];
        descriptor[..7].copy_from_slice(&1u64.to_le_bytes()[..7]);
        descriptor[8..16].copy_from_slice(&0xD0u64.to_le_bytes());
        descriptor[16..24].copy_from_slice(&1u64.to_le_bytes());
        wim.truncate(0xD0);
        wim.push(0x41);

        let file = write_temp(&wim);
        assert!(matches!(
            read_wim_xml(&file.0),
            Err(WimError::InvalidXmlEncoding)
        ));
    }

    #[test]
    fn parse_images_tolerates_missing_fields_and_entities() {
        let xml = r#"<WIM><IMAGE INDEX="3"><NAME>Contoso &amp; Co</NAME></IMAGE></WIM>"#;
        let images = parse_images(xml);
        assert_eq!(images.len(), 1);
        assert_eq!(images[0].index, 3);
        assert_eq!(images[0].name, "Contoso & Co");
        assert_eq!(images[0].description, "");
        assert_eq!(images[0].arch, "");
        assert_eq!(images[0].build, "");
        assert_eq!(images[0].total_bytes, 0);
    }

    #[test]
    fn parse_images_reads_index_element() {
        let xml = r#"<WIM><IMAGE><INDEX>7</INDEX><NAME>Seven</NAME></IMAGE></WIM>"#;
        let images = parse_images(xml);
        assert_eq!(images.len(), 1);
        assert_eq!(images[0].index, 7);
    }
}
