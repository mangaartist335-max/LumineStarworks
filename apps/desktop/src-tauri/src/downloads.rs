//! Files the BuildBrief app hands over for download (generated apps, blueprints,
//! CLAUDE.md / AGENTS.md) are saved into the person's export folder.
//!
//! The file name comes from the web page, so it's cleaned up before use: no
//! folders, no reserved Windows names, nothing that could escape the folder.

use serde::{Deserialize, Serialize};
use std::path::{Path, PathBuf};

const MAX_NAME_CHARS: usize = 120;
const MAX_RECENT: usize = 25;

/// Windows device names that can't be used as file names.
const RESERVED: &[&str] = &[
    "CON", "PRN", "AUX", "NUL", "COM1", "COM2", "COM3", "COM4", "COM5", "COM6", "COM7", "COM8",
    "COM9", "LPT1", "LPT2", "LPT3", "LPT4", "LPT5", "LPT6", "LPT7", "LPT8", "LPT9",
];

/// A safe file name from whatever the page suggested.
pub fn sanitize_file_name(raw: &str) -> String {
    // Keep only the last path segment, whichever slash was used.
    let last = raw.rsplit(['/', '\\']).next().unwrap_or("");
    let mut name: String = last
        .chars()
        .map(|c| {
            if c.is_control() || matches!(c, '<' | '>' | ':' | '"' | '|' | '?' | '*') {
                '_'
            } else {
                c
            }
        })
        .collect();
    // Windows drops trailing dots and spaces, which can hide an extension.
    name = name.trim_matches(|c: char| c == ' ' || c == '.').to_string();
    if name.is_empty() {
        name = "download".to_string();
    }

    let (stem, ext) = split_extension(&name);
    let stem_upper = stem.to_ascii_uppercase();
    let stem = if RESERVED.contains(&stem_upper.as_str()) {
        format!("_{stem}")
    } else {
        stem.to_string()
    };

    // Keep names to a sensible length, preserving the extension.
    let ext_len = ext.map(|e| e.chars().count() + 1).unwrap_or(0);
    let budget = MAX_NAME_CHARS.saturating_sub(ext_len).max(1);
    let stem: String = stem.chars().take(budget).collect();
    match ext {
        Some(ext) => format!("{stem}.{ext}"),
        None => stem,
    }
}

fn split_extension(name: &str) -> (&str, Option<&str>) {
    match name.rfind('.') {
        Some(i) if i > 0 && i < name.len() - 1 => {
            let ext = &name[i + 1..];
            if ext.len() <= 10 && ext.chars().all(|c| c.is_ascii_alphanumeric()) {
                (&name[..i], Some(ext))
            } else {
                (name, None)
            }
        }
        _ => (name, None),
    }
}

/// `dir/name`, or `dir/name (2).ext` etc. when that file already exists,
/// so an export never overwrites an earlier one.
pub fn unique_path(dir: &Path, name: &str, exists: impl Fn(&Path) -> bool) -> PathBuf {
    let first = dir.join(name);
    if !exists(&first) {
        return first;
    }
    let (stem, ext) = split_extension(name);
    for n in 2..10_000 {
        let candidate = match ext {
            Some(ext) => dir.join(format!("{stem} ({n}).{ext}")),
            None => dir.join(format!("{stem} ({n})")),
        };
        if !exists(&candidate) {
            return candidate;
        }
    }
    dir.join(format!("{stem}-{}", std::process::id()))
}

/// Where exports go when the person hasn't picked a folder.
pub fn default_export_dir(downloads: Option<PathBuf>, home: Option<PathBuf>) -> PathBuf {
    downloads
        .or_else(|| home.map(|h| h.join("Downloads")))
        .unwrap_or_else(std::env::temp_dir)
        .join("BuildBrief")
}

/// The file name the page asked for, taken from the destination WebView2
/// proposed (its default Downloads path) or, failing that, from the URL.
pub fn suggested_name(proposed: &Path, url: &str) -> String {
    if let Some(name) = proposed.file_name().and_then(|n| n.to_str()) {
        if !name.is_empty() {
            return sanitize_file_name(name);
        }
    }
    let from_url = url
        .split(['?', '#'])
        .next()
        .and_then(|u| u.rsplit('/').next())
        .unwrap_or("");
    sanitize_file_name(from_url)
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct ExportRecord {
    pub id: u64,
    pub file_name: String,
    pub path: PathBuf,
    pub size_bytes: Option<u64>,
    /// Seconds since 1970 (UTC).
    pub finished_at: u64,
}

/// Newest first, capped, with ids that never repeat.
pub fn add_record(list: &mut Vec<ExportRecord>, path: PathBuf, size_bytes: Option<u64>, now: u64) -> ExportRecord {
    let id = list.iter().map(|r| r.id).max().unwrap_or(0) + 1;
    let record = ExportRecord {
        id,
        file_name: path
            .file_name()
            .map(|n| n.to_string_lossy().into_owned())
            .unwrap_or_default(),
        path,
        size_bytes,
        finished_at: now,
    };
    list.insert(0, record.clone());
    list.truncate(MAX_RECENT);
    record
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::HashSet;

    #[test]
    fn keeps_ordinary_names() {
        assert_eq!(sanitize_file_name("plant-pal.html"), "plant-pal.html");
        assert_eq!(sanitize_file_name("plant-pal-buildbrief.md"), "plant-pal-buildbrief.md");
        assert_eq!(sanitize_file_name("CLAUDE.md"), "CLAUDE.md");
        assert_eq!(sanitize_file_name("Café menu.html"), "Café menu.html");
    }

    #[test]
    fn strips_folders_and_traversal() {
        assert_eq!(sanitize_file_name("../../Windows/System32/evil.dll"), "evil.dll");
        assert_eq!(sanitize_file_name("..\\..\\startup\\run.bat"), "run.bat");
        assert_eq!(sanitize_file_name("C:\\Users\\me\\x.html"), "x.html");
        assert_eq!(sanitize_file_name(".."), "download");
        assert_eq!(sanitize_file_name(""), "download");
    }

    #[test]
    fn removes_characters_windows_forbids() {
        assert_eq!(sanitize_file_name("a<b>c:d\"e|f?g*h.txt"), "a_b_c_d_e_f_g_h.txt");
        assert_eq!(sanitize_file_name("tab\there.md"), "tab_here.md");
        assert_eq!(sanitize_file_name("report.html. . "), "report.html");
    }

    #[test]
    fn avoids_reserved_device_names() {
        assert_eq!(sanitize_file_name("CON"), "_CON");
        assert_eq!(sanitize_file_name("nul.txt"), "_nul.txt");
        assert_eq!(sanitize_file_name("com1.html"), "_com1.html");
        assert_eq!(sanitize_file_name("console.html"), "console.html");
    }

    #[test]
    fn limits_length_but_keeps_the_extension() {
        let long = format!("{}.html", "a".repeat(500));
        let clean = sanitize_file_name(&long);
        assert!(clean.chars().count() <= MAX_NAME_CHARS);
        assert!(clean.ends_with(".html"));
    }

    #[test]
    fn never_overwrites() {
        let dir = Path::new("/exports");
        let taken: HashSet<PathBuf> = ["/exports/app.html", "/exports/app (2).html"]
            .iter()
            .map(PathBuf::from)
            .collect();
        let exists = |p: &Path| taken.contains(p);
        assert_eq!(unique_path(dir, "app.html", exists), PathBuf::from("/exports/app (3).html"));
        assert_eq!(unique_path(dir, "new.md", exists), PathBuf::from("/exports/new.md"));
        let taken2: HashSet<PathBuf> = [PathBuf::from("/exports/README")].into_iter().collect();
        assert_eq!(
            unique_path(dir, "README", |p| taken2.contains(p)),
            PathBuf::from("/exports/README (2)")
        );
    }

    #[test]
    fn suggested_name_prefers_the_page_name() {
        let proposed = Path::new("C:\\Users\\me\\Downloads\\plant-pal.html");
        // On Linux test runs the backslashes are part of the name; the
        // sanitizer still keeps only the final segment.
        assert_eq!(suggested_name(proposed, "blob:https://x/abc"), "plant-pal.html");
        assert_eq!(
            suggested_name(Path::new(""), "https://example.com/files/notes.md?x=1"),
            "notes.md"
        );
    }

    #[test]
    fn default_folder_is_inside_downloads() {
        assert_eq!(
            default_export_dir(Some(PathBuf::from("/home/a/Downloads")), None),
            PathBuf::from("/home/a/Downloads/BuildBrief")
        );
        assert_eq!(
            default_export_dir(None, Some(PathBuf::from("/home/a"))),
            PathBuf::from("/home/a/Downloads/BuildBrief")
        );
    }

    #[test]
    fn recent_list_is_newest_first_and_capped() {
        let mut list = Vec::new();
        for i in 0..30 {
            add_record(&mut list, PathBuf::from(format!("/e/{i}.html")), Some(10), i);
        }
        assert_eq!(list.len(), MAX_RECENT);
        assert_eq!(list[0].file_name, "29.html");
        assert_eq!(list[0].id, 30);
    }
}
