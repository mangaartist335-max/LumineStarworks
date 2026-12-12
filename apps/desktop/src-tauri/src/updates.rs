//! Signed in-app updates (see docs/UPDATE_SYSTEM.md).
//!
//! Every update package must carry a signature made with the BuildBrief
//! updater key. The app checks it against the public key built into this
//! copy before anything is installed, and rejects packages whose signed
//! version doesn't match the version offered (no downgrade tricks).

use serde::Serialize;
use tauri::{AppHandle, Manager, Runtime};
use tauri_plugin_dialog::{DialogExt, MessageDialogButtons, MessageDialogKind};
use tauri_plugin_updater::{Updater, UpdaterExt};

use crate::{config, AppState};

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase", tag = "state")]
pub enum UpdateStatus {
    /// This build has no update address (for example a local test build).
    NotConfigured,
    UpToDate { current_version: String },
    Available {
        current_version: String,
        version: String,
        notes: Option<String>,
        date: Option<String>,
    },
}

/// The updater for this build, or `None` when updates are off.
pub fn updater<R: Runtime>(app: &AppHandle<R>) -> Option<Result<Updater, String>> {
    let endpoint = config::update_endpoint()?;
    Some(
        app.updater_builder()
            .pubkey(config::UPDATER_PUBLIC_KEY.trim())
            .endpoints(vec![endpoint])
            .and_then(|b| b.build())
            .map_err(|e| e.to_string()),
    )
}

/// Asks the update server whether there's a newer version.
pub async fn check<R: Runtime>(app: &AppHandle<R>) -> Result<UpdateStatus, String> {
    let current_version = app.package_info().version.to_string();
    let Some(updater) = updater(app) else {
        return Ok(UpdateStatus::NotConfigured);
    };
    let update = updater?.check().await.map_err(|e| friendly(&e.to_string()))?;
    let state = app.state::<AppState>();
    match update {
        Some(update) => {
            let status = UpdateStatus::Available {
                current_version,
                version: update.version.clone(),
                notes: update.body.clone(),
                date: update.date.map(|d| d.to_string()),
            };
            *state.pending_update.lock().unwrap() = Some(update);
            Ok(status)
        }
        None => {
            *state.pending_update.lock().unwrap() = None;
            Ok(UpdateStatus::UpToDate { current_version })
        }
    }
}

fn friendly(error: &str) -> String {
    let lower = error.to_lowercase();
    if lower.contains("signature") {
        "The update didn't pass BuildBrief's signature check, so it wasn't installed.".into()
    } else if lower.contains("network") || lower.contains("connect") || lower.contains("dns") {
        "Couldn't reach the update server. Check your connection and try again.".into()
    } else {
        format!("Couldn't check for updates ({error}).")
    }
}

/// The quiet check when BuildBrief starts. If there's an update, it asks
/// first; nothing is downloaded until the person chooses to.
pub fn check_on_startup(app: AppHandle) {
    let state = app.state::<AppState>();
    if !state.prefs().check_updates_automatically || config::update_endpoint().is_none() {
        return;
    }
    tauri::async_runtime::spawn(async move {
        if let Ok(UpdateStatus::Available { version, current_version, .. }) = check(&app).await {
            let app2 = app.clone();
            app.dialog()
                .message(format!(
                    "BuildBrief {version} is available. You have {current_version}.\n\nYou can read what's new and install it from Settings."
                ))
                .title("Update available")
                .kind(MessageDialogKind::Info)
                .buttons(MessageDialogButtons::OkCancelCustom(
                    "View update".into(),
                    "Not now".into(),
                ))
                .show(move |view| {
                    if view {
                        crate::open_settings(&app2, Some("updates"));
                    }
                });
        }
    });
}
