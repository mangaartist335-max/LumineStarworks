//! Commands for BuildBrief's bundled pages (startup and settings).
//!
//! Capability files decide which window may call which command, and Tauri
//! refuses all of them for hosted pages. Each command also checks, itself,
//! that it was called from a bundled page (defence in depth). None of them
//! takes a file path or URL from the page: folders come from native dialogs
//! or the saved list, links from a fixed set.

use serde::Serialize;
use tauri::{AppHandle, Emitter, Manager, State, Webview};
use tauri_plugin_autostart::ManagerExt;
use tauri_plugin_dialog::DialogExt;
use tauri_plugin_opener::OpenerExt;

use crate::config::{self, AppPage, Link};
use crate::connectivity::{self, Connection};
use crate::downloads::ExportRecord;
use crate::prefs::{PrefChange, Prefs};
use crate::updates::{self, UpdateStatus};
use crate::{policy, AppState, MAIN};

type CmdResult<T> = Result<T, String>;

fn ensure_local(webview: &Webview) -> CmdResult<()> {
    match webview.url() {
        Ok(url) if policy::is_local_page(&url) => Ok(()),
        _ => Err("Not allowed here.".into()),
    }
}

fn ensure_window(webview: &Webview, label: &str) -> CmdResult<()> {
    ensure_local(webview)?;
    if webview.window().label() == label {
        Ok(())
    } else {
        Err("Not allowed here.".into())
    }
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct StartupInfo {
    version: String,
    channel: &'static str,
    app_host: String,
    reduce_motion: bool,
}

#[tauri::command]
pub fn startup_info(webview: Webview, app: AppHandle, state: State<'_, AppState>) -> CmdResult<StartupInfo> {
    ensure_local(&webview)?;
    Ok(StartupInfo {
        version: app.package_info().version.to_string(),
        channel: config::channel(),
        app_host: state.app_url.host_str().unwrap_or_default().to_string(),
        reduce_motion: state.prefs().reduce_motion,
    })
}

#[tauri::command]
pub async fn check_connection(webview: Webview, state: State<'_, AppState>) -> CmdResult<Connection> {
    ensure_window(&webview, MAIN)?;
    let app_url = state.app_url.clone();
    Ok(connectivity::check(&app_url).await)
}

/// Leaves the startup screen for the workspace.
#[tauri::command]
pub fn open_workspace(webview: Webview, app: AppHandle, state: State<'_, AppState>) -> CmdResult<()> {
    ensure_window(&webview, MAIN)?;
    let url = crate::start_url(&state);
    webview.navigate(url).map_err(|e| e.to_string())?;
    updates::check_on_startup(app);
    Ok(())
}

#[tauri::command]
pub fn open_settings(webview: Webview, app: AppHandle, tab: Option<String>) -> CmdResult<()> {
    ensure_local(&webview)?;
    let tab = tab.filter(|t| matches!(t.as_str(), "general" | "workspace" | "account" | "updates" | "about"));
    crate::open_settings(&app, tab.as_deref());
    Ok(())
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SettingsView {
    prefs: Prefs,
    export_dir: String,
    default_export_dir: String,
    using_default_export_dir: bool,
    launch_at_login: bool,
    updates_configured: bool,
    initial_tab: Option<String>,
}

#[tauri::command]
pub fn get_settings(webview: Webview, app: AppHandle, state: State<'_, AppState>) -> CmdResult<SettingsView> {
    ensure_local(&webview)?;
    let prefs = state.prefs();
    Ok(SettingsView {
        using_default_export_dir: prefs.export_dir.is_none(),
        export_dir: state.export_dir().to_string_lossy().into_owned(),
        default_export_dir: state.default_export_dir().to_string_lossy().into_owned(),
        prefs,
        launch_at_login: app.autolaunch().is_enabled().unwrap_or(false),
        updates_configured: config::update_endpoint().is_some(),
        initial_tab: state.settings_tab.lock().unwrap().take(),
    })
}

#[tauri::command]
pub fn update_setting(webview: Webview, state: State<'_, AppState>, change: PrefChange) -> CmdResult<Prefs> {
    ensure_local(&webview)?;
    Ok(state.update_prefs(|p| p.apply(change)))
}

#[tauri::command]
pub fn set_launch_at_login(webview: Webview, app: AppHandle, enabled: bool) -> CmdResult<bool> {
    ensure_local(&webview)?;
    let launcher = app.autolaunch();
    let result = if enabled { launcher.enable() } else { launcher.disable() };
    result.map_err(|e| format!("Windows didn't accept the change ({e})."))?;
    launcher.is_enabled().map_err(|e| e.to_string())
}

/// Shows the native folder picker; the page never supplies a path itself.
#[tauri::command]
pub async fn choose_export_folder(webview: Webview, app: AppHandle, state: State<'_, AppState>) -> CmdResult<Option<String>> {
    ensure_local(&webview)?;
    let current = state.export_dir();
    let mut dialog = app.dialog().file().set_title("Choose where BuildBrief saves exports");
    if current.is_dir() {
        dialog = dialog.set_directory(&current);
    }
    if let Some(window) = app.get_webview_window(crate::SETTINGS) {
        dialog = dialog.set_parent(&window);
    }
    let Some(picked) = dialog.blocking_pick_folder() else {
        return Ok(None);
    };
    let path = picked.into_path().map_err(|e| e.to_string())?;
    if !path.is_absolute() || !path.is_dir() {
        return Err("That folder can't be used.".into());
    }
    // Make sure BuildBrief can actually write there before saving it.
    let probe = path.join(".buildbrief-write-test");
    std::fs::write(&probe, b"ok").map_err(|_| "BuildBrief can't save files in that folder. Please choose another.".to_string())?;
    let _ = std::fs::remove_file(&probe);
    state.update_prefs(|p| p.export_dir = Some(path.clone()));
    Ok(Some(path.to_string_lossy().into_owned()))
}

#[tauri::command]
pub fn reset_export_folder(webview: Webview, state: State<'_, AppState>) -> CmdResult<String> {
    ensure_local(&webview)?;
    state.update_prefs(|p| p.export_dir = None);
    Ok(state.export_dir().to_string_lossy().into_owned())
}

#[tauri::command]
pub fn open_exports_folder(webview: Webview, app: AppHandle, state: State<'_, AppState>) -> CmdResult<()> {
    ensure_local(&webview)?;
    let dir = state.export_dir();
    std::fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
    app.opener()
        .open_path(dir.to_string_lossy(), None::<&str>)
        .map_err(|e| e.to_string())
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ExportView {
    #[serde(flatten)]
    record: ExportRecord,
    still_there: bool,
}

#[tauri::command]
pub fn list_exports(webview: Webview, state: State<'_, AppState>) -> CmdResult<Vec<ExportView>> {
    ensure_local(&webview)?;
    let list = state.exports.lock().unwrap().clone();
    Ok(list
        .into_iter()
        .map(|record| ExportView { still_there: record.path.is_file(), record })
        .collect())
}

/// Shows one of BuildBrief's own exports in File Explorer, by its id in the
/// saved list (never by a path from the page).
#[tauri::command]
pub fn reveal_export(webview: Webview, app: AppHandle, state: State<'_, AppState>, id: u64) -> CmdResult<()> {
    ensure_local(&webview)?;
    let path = state
        .exports
        .lock()
        .unwrap()
        .iter()
        .find(|r| r.id == id)
        .map(|r| r.path.clone())
        .ok_or("That export isn't in the list any more.")?;
    if !path.is_file() {
        return Err("That file has been moved or deleted.".into());
    }
    app.opener().reveal_item_in_dir(&path).map_err(|e| e.to_string())
}

/// Clears the list only. The files themselves stay where they are.
#[tauri::command]
pub fn clear_exports(webview: Webview, state: State<'_, AppState>) -> CmdResult<()> {
    ensure_local(&webview)?;
    state.exports.lock().unwrap().clear();
    state.save_exports();
    Ok(())
}

#[tauri::command]
pub fn open_app_page(webview: Webview, app: AppHandle, page: AppPage) -> CmdResult<()> {
    ensure_local(&webview)?;
    crate::show_app_page(&app, page.url());
    Ok(())
}

#[tauri::command]
pub fn open_link(webview: Webview, app: AppHandle, link: Link) -> CmdResult<()> {
    ensure_local(&webview)?;
    let url = link.url().ok_or("This link isn't available in this build.")?;
    app.opener()
        .open_url(url.as_str(), None::<&str>)
        .map_err(|e| e.to_string())
}

#[tauri::command]
pub async fn check_for_update(webview: Webview, app: AppHandle) -> CmdResult<UpdateStatus> {
    ensure_local(&webview)?;
    updates::check(&app).await
}

#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase", tag = "phase")]
enum UpdateProgress {
    Downloading { downloaded: u64, total: Option<u64> },
    Installing,
}

/// Downloads the update found by the last check, verifies its signature and
/// installs it. On Windows the installer takes over and BuildBrief restarts.
#[tauri::command]
pub async fn install_update(webview: Webview, app: AppHandle, state: State<'_, AppState>) -> CmdResult<()> {
    ensure_local(&webview)?;
    let update = state
        .pending_update
        .lock()
        .unwrap()
        .take()
        .ok_or("Check for updates first.")?;
    let mut downloaded: u64 = 0;
    let progress_target = webview.clone();
    let done_target = webview.clone();
    update
        .download_and_install(
            move |chunk, total| {
                downloaded += chunk as u64;
                let _ = progress_target.emit("update-progress", UpdateProgress::Downloading { downloaded, total });
            },
            move || {
                let _ = done_target.emit("update-progress", UpdateProgress::Installing);
            },
        )
        .await
        .map_err(|e| {
            let text = e.to_string();
            if text.to_lowercase().contains("signature") {
                "The update didn't pass BuildBrief's signature check, so it wasn't installed.".to_string()
            } else {
                format!("The update couldn't be installed ({text}).")
            }
        })?;
    // Windows exits inside download_and_install; other systems restart here.
    app.restart();
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AboutInfo {
    version: String,
    channel: &'static str,
    tauri_version: &'static str,
    webview_version: Option<String>,
    identifier: String,
    has_website: bool,
    has_release_notes: bool,
}

#[tauri::command]
pub fn about_info(webview: Webview, app: AppHandle) -> CmdResult<AboutInfo> {
    ensure_local(&webview)?;
    Ok(AboutInfo {
        version: app.package_info().version.to_string(),
        channel: config::channel(),
        tauri_version: tauri::VERSION,
        webview_version: tauri::webview_version().ok(),
        identifier: app.config().identifier.clone(),
        has_website: Link::Website.url().is_some(),
        has_release_notes: Link::ReleaseNotes.url().is_some(),
    })
}

/// Opens the third-party licence notices installed next to the app.
#[tauri::command]
pub fn open_licenses(webview: Webview, app: AppHandle) -> CmdResult<()> {
    ensure_local(&webview)?;
    let path = app
        .path()
        .resource_dir()
        .map(|dir| dir.join("THIRD_PARTY_NOTICES.txt"))
        .ok()
        .filter(|p| p.is_file())
        .ok_or("The licence notices file is missing. Reinstalling BuildBrief restores it.")?;
    app.opener()
        .open_path(path.to_string_lossy(), None::<&str>)
        .map_err(|e| e.to_string())
}
