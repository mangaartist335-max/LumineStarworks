//! Desktop preferences, saved as JSON in the app's config folder
//! (`%APPDATA%\com.luminestarworks.buildbrief\settings.json` on Windows).
//!
//! Only desktop behaviour lives here. Account, plan and project data stay on
//! BuildBrief's servers.

use serde::{de::DeserializeOwned, Deserialize, Serialize};
use std::path::{Path, PathBuf};

pub const ZOOM_MIN: f64 = 0.5;
pub const ZOOM_MAX: f64 = 2.0;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(default, rename_all = "camelCase")]
pub struct Prefs {
    /// Folder for exported files. `None` uses Downloads\BuildBrief.
    pub export_dir: Option<PathBuf>,
    /// Open File Explorer at the file after each export.
    pub reveal_after_export: bool,
    /// Reopen the last workspace page instead of the dashboard.
    pub reopen_last_page: bool,
    /// Look for updates when BuildBrief starts.
    pub check_updates_automatically: bool,
    /// Keep the startup screen still, even if Windows animations are on.
    pub reduce_motion: bool,
    /// Page zoom for the workspace.
    pub zoom: f64,
    /// The last workspace page (a checked path such as /dashboard).
    pub last_path: Option<String>,
}

impl Default for Prefs {
    fn default() -> Self {
        Self {
            export_dir: None,
            reveal_after_export: false,
            reopen_last_page: true,
            check_updates_automatically: true,
            reduce_motion: false,
            zoom: 1.0,
            last_path: None,
        }
    }
}

/// One change from the settings window. Each variant carries a typed value,
/// so the page can't set anything else.
#[derive(Debug, Clone, Deserialize, PartialEq)]
#[serde(tag = "key", content = "value", rename_all = "camelCase")]
pub enum PrefChange {
    RevealAfterExport(bool),
    ReopenLastPage(bool),
    CheckUpdatesAutomatically(bool),
    ReduceMotion(bool),
}

impl Prefs {
    pub fn apply(&mut self, change: PrefChange) {
        match change {
            PrefChange::RevealAfterExport(v) => self.reveal_after_export = v,
            PrefChange::ReopenLastPage(v) => {
                self.reopen_last_page = v;
                if !v {
                    self.last_path = None;
                }
            }
            PrefChange::CheckUpdatesAutomatically(v) => self.check_updates_automatically = v,
            PrefChange::ReduceMotion(v) => self.reduce_motion = v,
        }
    }

    /// Clean up anything odd in a file read from disk.
    pub fn sanitized(mut self) -> Self {
        if !self.zoom.is_finite() {
            self.zoom = 1.0;
        }
        self.zoom = self.zoom.clamp(ZOOM_MIN, ZOOM_MAX);
        if let Some(dir) = &self.export_dir {
            if !dir.is_absolute() {
                self.export_dir = None;
            }
        }
        self
    }
}

/// Reads a JSON file, falling back to the default if it's missing or damaged.
pub fn load_json<T: DeserializeOwned + Default>(path: &Path) -> T {
    std::fs::read(path)
        .ok()
        .and_then(|bytes| serde_json::from_slice(&bytes).ok())
        .unwrap_or_default()
}

/// Writes JSON safely: to a temporary file first, then renamed into place,
/// so a crash mid-write never leaves a half-written file.
pub fn save_json<T: Serialize>(path: &Path, value: &T) -> std::io::Result<()> {
    if let Some(dir) = path.parent() {
        std::fs::create_dir_all(dir)?;
    }
    let tmp = path.with_extension("json.tmp");
    let bytes = serde_json::to_vec_pretty(value).map_err(std::io::Error::other)?;
    std::fs::write(&tmp, bytes)?;
    std::fs::rename(&tmp, path)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn defaults_are_sensible() {
        let p = Prefs::default();
        assert!(p.reopen_last_page);
        assert!(p.check_updates_automatically);
        assert!(!p.reveal_after_export);
        assert_eq!(p.zoom, 1.0);
    }

    #[test]
    fn changes_are_typed() {
        let change: PrefChange =
            serde_json::from_str(r#"{"key":"revealAfterExport","value":true}"#).unwrap();
        let mut p = Prefs::default();
        p.apply(change);
        assert!(p.reveal_after_export);

        // Unknown keys and wrong types are rejected outright.
        assert!(serde_json::from_str::<PrefChange>(r#"{"key":"exportDir","value":"C:\\"}"#).is_err());
        assert!(serde_json::from_str::<PrefChange>(r#"{"key":"reduceMotion","value":"yes"}"#).is_err());
    }

    #[test]
    fn turning_off_resume_forgets_the_page() {
        let mut p = Prefs { last_path: Some("/dashboard".into()), ..Prefs::default() };
        p.apply(PrefChange::ReopenLastPage(false));
        assert_eq!(p.last_path, None);
    }

    #[test]
    fn damaged_values_are_repaired() {
        let p: Prefs = serde_json::from_str(r#"{"zoom": 40, "exportDir": "relative\\folder"}"#).unwrap();
        let p = p.sanitized();
        assert_eq!(p.zoom, ZOOM_MAX);
        assert_eq!(p.export_dir, None);
    }

    #[test]
    fn round_trips_through_disk() {
        let dir = std::env::temp_dir().join(format!("bb-prefs-test-{}", std::process::id()));
        let path = dir.join("settings.json");
        let p = Prefs { reduce_motion: true, ..Prefs::default() };
        save_json(&path, &p).unwrap();
        let back: Prefs = load_json(&path);
        assert_eq!(back, p);
        std::fs::write(&path, b"{ not json").unwrap();
        let fallback: Prefs = load_json(&path);
        assert_eq!(fallback, Prefs::default());
        let _ = std::fs::remove_dir_all(dir);
    }
}
