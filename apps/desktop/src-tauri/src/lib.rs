//! BuildBrief for Windows.
//!
//! A native window around BuildBrief: bundled startup, offline and settings
//! pages, plus the hosted BuildBrief workspace, which runs with no access to
//! native features. See docs/DESKTOP_ARCHITECTURE.md.

pub mod commands;
pub mod config;
pub mod connectivity;
pub mod downloads;
pub mod menu;
pub mod policy;
pub mod prefs;
pub mod updates;

use std::path::PathBuf;
use std::sync::Mutex;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use tauri::webview::{DownloadEvent, NewWindowResponse, PageLoadEvent};
use tauri::window::Color;
use tauri::{AppHandle, Emitter, Manager, WebviewUrl, WebviewWindow, WebviewWindowBuilder, WindowEvent};
use tauri_plugin_opener::OpenerExt;
use url::Url;

use downloads::ExportRecord;
use policy::Decision;
use prefs::Prefs;

pub const MAIN: &str = "main";
pub const SETTINGS: &str = "settings";
const MIDNIGHT: Color = Color(11, 11, 16, 255);

/// Everything the app keeps while it runs.
pub struct AppState {
    pub app_url: Url,
    pub prefs: Mutex<Prefs>,
    pub exports: Mutex<Vec<ExportRecord>>,
    pub pending_update: Mutex<Option<tauri_plugin_updater::Update>>,
    /// When checkout or the billing portal was last opened in the browser.
    pub billing_opened_at: Mutex<Option<Instant>>,
    /// The tab the settings window should show when it opens.
    pub settings_tab: Mutex<Option<String>>,
    config_dir: PathBuf,
    data_dir: PathBuf,
    default_export_dir: PathBuf,
}

impl AppState {
    fn new(app: &AppHandle) -> Self {
        let paths = app.path();
        let config_dir = paths.app_config_dir().unwrap_or_else(|_| std::env::temp_dir());
        let data_dir = paths.app_data_dir().unwrap_or_else(|_| config_dir.clone());
        let default_export_dir =
            downloads::default_export_dir(paths.download_dir().ok(), paths.home_dir().ok());
        let prefs: Prefs = prefs::load_json::<Prefs>(&config_dir.join("settings.json")).sanitized();
        let exports: Vec<ExportRecord> = prefs::load_json(&data_dir.join("recent-exports.json"));
        Self {
            app_url: config::app_url(),
            prefs: Mutex::new(prefs),
            exports: Mutex::new(exports),
            pending_update: Mutex::new(None),
            billing_opened_at: Mutex::new(None),
            settings_tab: Mutex::new(None),
            config_dir,
            data_dir,
            default_export_dir,
        }
    }

    pub fn prefs(&self) -> Prefs {
        self.prefs.lock().unwrap().clone()
    }

    /// Changes preferences and saves them straight away.
    pub fn update_prefs(&self, f: impl FnOnce(&mut Prefs)) -> Prefs {
        let mut prefs = self.prefs.lock().unwrap();
        f(&mut prefs);
        let _ = prefs::save_json(&self.config_dir.join("settings.json"), &*prefs);
        prefs.clone()
    }

    pub fn save_exports(&self) {
        let exports = self.exports.lock().unwrap();
        let _ = prefs::save_json(&self.data_dir.join("recent-exports.json"), &*exports);
    }

    pub fn export_dir(&self) -> PathBuf {
        self.prefs
            .lock()
            .unwrap()
            .export_dir
            .clone()
            .unwrap_or_else(|| self.default_export_dir.clone())
    }

    pub fn default_export_dir(&self) -> PathBuf {
        self.default_export_dir.clone()
    }
}

fn now_secs() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

/// Opens a link in the person's browser or mail app.
fn open_externally(app: &AppHandle, url: &Url) {
    if policy::is_billing_page(url) {
        *app.state::<AppState>().billing_opened_at.lock().unwrap() = Some(Instant::now());
    }
    let _ = app.opener().open_url(url.as_str(), None::<&str>);
}

fn decide(app: &AppHandle, decision: Decision) -> bool {
    match decision {
        Decision::Allow => true,
        Decision::OpenExternally(url) => {
            open_externally(app, &url);
            false
        }
        Decision::Block => false,
    }
}

/// Saves a download from the workspace into the export folder.
fn handle_download(app: &AppHandle, event: DownloadEvent<'_>) -> bool {
    let state = app.state::<AppState>();
    match event {
        DownloadEvent::Requested { url, destination } => {
            let dir = state.export_dir();
            if std::fs::create_dir_all(&dir).is_ok() {
                let name = downloads::suggested_name(destination, url.as_str());
                *destination = downloads::unique_path(&dir, &name, |p| p.exists());
            }
            true
        }
        DownloadEvent::Finished { path, success, .. } => {
            if let (true, Some(path)) = (success, path) {
                let size = std::fs::metadata(&path).ok().map(|m| m.len());
                {
                    let mut list = state.exports.lock().unwrap();
                    downloads::add_record(&mut list, path.clone(), size, now_secs());
                }
                state.save_exports();
                let _ = app.emit_to(SETTINGS, "exports-changed", ());
                if state.prefs().reveal_after_export {
                    let _ = app.opener().reveal_item_in_dir(&path);
                }
            }
            true
        }
        _ => true,
    }
}

/// The page the workspace opens on: where the person left off, or the dashboard.
pub fn start_url(state: &AppState) -> Url {
    let prefs = state.prefs();
    if prefs.reopen_last_page {
        if let Some(url) = prefs
            .last_path
            .as_deref()
            .and_then(|p| policy::resume_url(p, &state.app_url))
        {
            return url;
        }
    }
    config::AppPage::Dashboard.url()
}

/// Shows a page of the hosted app in the main window.
pub fn show_app_page(app: &AppHandle, url: Url) {
    if let Some(main) = app.get_webview_window(MAIN) {
        let _ = main.navigate(url);
        let _ = main.unminimize();
        let _ = main.show();
        let _ = main.set_focus();
    }
}

/// Opens (or brings forward) the settings window on a given tab.
pub fn open_settings(app: &AppHandle, tab: Option<&str>) {
    let tab = tab.unwrap_or("general").to_string();
    if let Some(window) = app.get_webview_window(SETTINGS) {
        let _ = window.emit("show-tab", tab);
        let _ = window.unminimize();
        let _ = window.show();
        let _ = window.set_focus();
        return;
    }
    *app.state::<AppState>().settings_tab.lock().unwrap() = Some(tab);
    let _ = build_settings_window(app);
}

fn build_settings_window(app: &AppHandle) -> tauri::Result<WebviewWindow> {
    let builder = WebviewWindowBuilder::new(app, SETTINGS, WebviewUrl::App("settings.html".into()))
        .title("BuildBrief Settings")
        .inner_size(880.0, 640.0)
        .min_inner_size(720.0, 520.0)
        .background_color(MIDNIGHT)
        .center()
        // Settings only ever shows its own bundled page.
        .on_navigation(|url| policy::is_local_page(url))
        .on_new_window(|_, _| NewWindowResponse::Deny)
        .disable_drag_drop_handler();
    // Owned by the main window: stays in front of it and minimizes with it.
    let builder = match app.get_webview_window(MAIN) {
        Some(main) => builder.parent(&main)?,
        None => builder,
    };
    builder.build()
}

fn create_main_window(app: &AppHandle) -> tauri::Result<WebviewWindow> {
    let nav_app = app.clone();
    let popup_app = app.clone();
    let download_app = app.clone();
    let load_app = app.clone();
    let app_url = app.state::<AppState>().app_url.clone();

    let window = WebviewWindowBuilder::new(app, MAIN, WebviewUrl::App("index.html".into()))
        .title("BuildBrief")
        .inner_size(1280.0, 820.0)
        .min_inner_size(960.0, 640.0)
        .center()
        .background_color(MIDNIGHT)
        .menu(menu::build(app)?)
        // Let the web page handle dropped files itself, as it would in a browser.
        .disable_drag_drop_handler()
        .on_navigation(move |url| decide(&nav_app, policy::navigation(url, &app_url)))
        .on_new_window(move |url, _| {
            decide(&popup_app, policy::new_window(&url));
            NewWindowResponse::Deny
        })
        .on_download(move |_, event| handle_download(&download_app, event))
        .on_page_load(move |window, payload| {
            if !matches!(payload.event(), PageLoadEvent::Finished) {
                return;
            }
            let state = load_app.state::<AppState>();
            if let Some(path) = policy::resumable_path(payload.url(), &state.app_url) {
                if state.prefs().reopen_last_page && state.prefs().last_path.as_deref() != Some(&path) {
                    state.update_prefs(|p| p.last_path = Some(path));
                }
            }
            let _ = window.set_zoom(state.prefs().zoom);
        })
        .build()?;
    Ok(window)
}

/// Refreshes the workspace once when the person comes back from checkout or
/// the billing portal, so their plan is shown as it is now on the server.
fn refresh_after_billing(app: &AppHandle) {
    let state = app.state::<AppState>();
    let opened = state.billing_opened_at.lock().unwrap().take();
    let Some(opened) = opened else { return };
    if opened.elapsed() > Duration::from_secs(60 * 60) {
        return;
    }
    if let Some(main) = app.get_webview_window(MAIN) {
        let on_app = main
            .url()
            .map(|u| u.origin() == state.app_url.origin())
            .unwrap_or(false);
        if on_app {
            let _ = main.reload();
        }
    }
}

#[cfg(windows)]
mod webview2 {
    use windows_sys::Win32::UI::Shell::ShellExecuteW;
    use windows_sys::Win32::UI::WindowsAndMessaging::{
        MessageBoxW, IDYES, MB_ICONINFORMATION, MB_YESNO, SW_SHOWNORMAL,
    };

    fn wide(s: &str) -> Vec<u16> {
        s.encode_utf16().chain(std::iter::once(0)).collect()
    }

    /// Explains a missing WebView2 runtime instead of failing silently.
    pub fn explain_missing() {
        let text = wide(
            "BuildBrief needs the Microsoft Edge WebView2 Runtime, which isn't installed on this PC.\n\n\
             Running the BuildBrief installer again installs it automatically. You can also get it from Microsoft.\n\n\
             Open Microsoft's WebView2 download page now?",
        );
        let title = wide("BuildBrief");
        let answer = unsafe {
            MessageBoxW(std::ptr::null_mut(), text.as_ptr(), title.as_ptr(), MB_YESNO | MB_ICONINFORMATION)
        };
        if answer == IDYES {
            let url = wide("https://developer.microsoft.com/microsoft-edge/webview2/");
            let open = wide("open");
            unsafe {
                ShellExecuteW(
                    std::ptr::null_mut(),
                    open.as_ptr(),
                    url.as_ptr(),
                    std::ptr::null(),
                    std::ptr::null(),
                    SW_SHOWNORMAL,
                );
            }
        }
    }
}

pub fn run() {
    #[cfg(windows)]
    if tauri::webview_version().is_err() {
        webview2::explain_missing();
        return;
    }

    // TLS for the connection check. Same provider the updater plugin uses.
    #[allow(deprecated)]
    let _ = rustls::crypto::ring::default_provider().install_default();

    tauri::Builder::default()
        // A second launch brings the open window forward instead.
        .plugin(tauri_plugin_single_instance::init(|app, _args, _cwd| {
            if let Some(main) = app.get_webview_window(MAIN) {
                let _ = main.unminimize();
                let _ = main.show();
                let _ = main.set_focus();
            }
        }))
        .plugin(
            tauri_plugin_window_state::Builder::new()
                .with_state_flags(
                    tauri_plugin_window_state::StateFlags::all()
                        - tauri_plugin_window_state::StateFlags::VISIBLE,
                )
                .with_denylist(&[SETTINGS])
                .build(),
        )
        .plugin(tauri_plugin_opener::init())
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_updater::Builder::new().build())
        .plugin(tauri_plugin_autostart::init(
            tauri_plugin_autostart::MacosLauncher::LaunchAgent,
            None,
        ))
        .setup(|app| {
            let handle = app.handle().clone();
            app.manage(AppState::new(&handle));
            let main = create_main_window(&handle)?;
            let _ = main.set_zoom(app.state::<AppState>().prefs().zoom);
            main.show()?;
            main.set_focus()?;
            Ok(())
        })
        .on_menu_event(menu::handle)
        .on_window_event(|window, event| match (window.label(), event) {
            (MAIN, WindowEvent::Focused(true)) => refresh_after_billing(window.app_handle()),
            // Closing the main window quits BuildBrief, settings included.
            (MAIN, WindowEvent::Destroyed) => window.app_handle().exit(0),
            _ => {}
        })
        .invoke_handler(tauri::generate_handler![
            commands::startup_info,
            commands::check_connection,
            commands::open_workspace,
            commands::open_settings,
            commands::get_settings,
            commands::update_setting,
            commands::set_launch_at_login,
            commands::choose_export_folder,
            commands::reset_export_folder,
            commands::open_exports_folder,
            commands::list_exports,
            commands::reveal_export,
            commands::clear_exports,
            commands::open_app_page,
            commands::open_link,
            commands::check_for_update,
            commands::install_update,
            commands::about_info,
            commands::open_licenses,
        ])
        .run(tauri::generate_context!())
        .expect("error while running BuildBrief");
}
