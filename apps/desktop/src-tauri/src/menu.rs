//! The main window's menu bar: File, Edit, View and Help, with the usual
//! Windows shortcuts.

use tauri::menu::{Menu, MenuEvent, MenuItemBuilder, PredefinedMenuItem, SubmenuBuilder};
use tauri::{AppHandle, Manager, Runtime};
use tauri_plugin_opener::OpenerExt;

use crate::config::{AppPage, Link};
use crate::prefs::{ZOOM_MAX, ZOOM_MIN};
use crate::{open_settings, show_app_page, AppState, MAIN};

const ZOOM_STEPS: &[f64] = &[0.5, 0.67, 0.75, 0.8, 0.9, 1.0, 1.1, 1.25, 1.5, 1.75, 2.0];

pub fn build<R: Runtime>(app: &AppHandle<R>) -> tauri::Result<Menu<R>> {
    let item = |id: &str, text: &str, accel: Option<&str>| {
        let mut b = MenuItemBuilder::with_id(id, text);
        if let Some(a) = accel {
            b = b.accelerator(a);
        }
        b.build(app)
    };

    let file = SubmenuBuilder::new(app, "&File")
        .item(&item("new_project", "&New project", Some("CmdOrCtrl+N"))?)
        .item(&item("dashboard", "&Dashboard", Some("CmdOrCtrl+Shift+D"))?)
        .separator()
        .item(&item("open_exports", "Open &exports folder", Some("CmdOrCtrl+Shift+E"))?)
        .separator()
        .item(&item("settings", "&Settings…", Some("CmdOrCtrl+,"))?)
        .separator()
        .item(&item("exit", "E&xit", None)?)
        .build()?;

    let edit = SubmenuBuilder::new(app, "&Edit")
        .item(&PredefinedMenuItem::undo(app, Some("&Undo"))?)
        .item(&PredefinedMenuItem::redo(app, Some("&Redo"))?)
        .separator()
        .item(&PredefinedMenuItem::cut(app, Some("Cu&t"))?)
        .item(&PredefinedMenuItem::copy(app, Some("&Copy"))?)
        .item(&PredefinedMenuItem::paste(app, Some("&Paste"))?)
        .separator()
        .item(&PredefinedMenuItem::select_all(app, Some("Select &all"))?)
        .build()?;

    let view = SubmenuBuilder::new(app, "&View")
        .item(&item("reload", "&Reload", Some("CmdOrCtrl+R"))?)
        .separator()
        .item(&item("zoom_in", "Zoom &in", Some("CmdOrCtrl+="))?)
        .item(&item("zoom_out", "Zoom &out", Some("CmdOrCtrl+-"))?)
        .item(&item("zoom_reset", "&Actual size", Some("CmdOrCtrl+0"))?)
        .separator()
        .item(&item("fullscreen", "&Full screen", Some("F11"))?)
        .build()?;

    let mut help = SubmenuBuilder::new(app, "&Help")
        .item(&item("docs", "&Getting started", None)?)
        .item(&item("support", "Help and &support", None)?);
    if Link::ReleaseNotes.url().is_some() {
        help = help.item(&item("release_notes", "&Release notes", None)?);
    }
    let help = help
        .separator()
        .item(&item("check_updates", "Check for &updates…", None)?)
        .item(&item("about", "&About BuildBrief", None)?)
        .build()?;

    Menu::with_items(app, &[&file, &edit, &view, &help])
}

/// The next zoom level up or down from the current one.
pub fn next_zoom(current: f64, up: bool) -> f64 {
    let next = if up {
        ZOOM_STEPS.iter().copied().find(|z| *z > current + 0.001)
    } else {
        ZOOM_STEPS.iter().rev().copied().find(|z| *z < current - 0.001)
    };
    next.unwrap_or(current).clamp(ZOOM_MIN, ZOOM_MAX)
}

fn set_zoom<R: Runtime>(app: &AppHandle<R>, f: impl FnOnce(f64) -> f64) {
    let state = app.state::<AppState>();
    let prefs = state.update_prefs(|p| p.zoom = f(p.zoom).clamp(ZOOM_MIN, ZOOM_MAX));
    if let Some(main) = app.get_webview_window(MAIN) {
        let _ = main.set_zoom(prefs.zoom);
    }
}

fn open_link<R: Runtime>(app: &AppHandle<R>, link: Link) {
    if let Some(url) = link.url() {
        let _ = app.opener().open_url(url.as_str(), None::<&str>);
    }
}

pub fn handle(app: &AppHandle, event: MenuEvent) {
    match event.id().as_ref() {
        "new_project" => show_app_page(app, AppPage::NewProject.url()),
        "dashboard" => show_app_page(app, AppPage::Dashboard.url()),
        "open_exports" => {
            let dir = app.state::<AppState>().export_dir();
            if std::fs::create_dir_all(&dir).is_ok() {
                let _ = app.opener().open_path(dir.to_string_lossy(), None::<&str>);
            }
        }
        "settings" => open_settings(app, None),
        "exit" => app.exit(0),
        "reload" => {
            if let Some(main) = app.get_webview_window(MAIN) {
                let _ = main.reload();
            }
        }
        "zoom_in" => set_zoom(app, |z| next_zoom(z, true)),
        "zoom_out" => set_zoom(app, |z| next_zoom(z, false)),
        "zoom_reset" => set_zoom(app, |_| 1.0),
        "fullscreen" => {
            if let Some(main) = app.get_webview_window(MAIN) {
                let full = main.is_fullscreen().unwrap_or(false);
                let _ = main.set_fullscreen(!full);
            }
        }
        "docs" => open_link(app, Link::Docs),
        "support" => open_link(app, Link::Support),
        "release_notes" => open_link(app, Link::ReleaseNotes),
        "check_updates" => open_settings(app, Some("updates")),
        "about" => open_settings(app, Some("about")),
        _ => {}
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn zoom_steps_up_and_down() {
        assert_eq!(next_zoom(1.0, true), 1.1);
        assert_eq!(next_zoom(1.0, false), 0.9);
        assert_eq!(next_zoom(2.0, true), 2.0);
        assert_eq!(next_zoom(0.5, false), 0.5);
        // An in-between value snaps to the next step.
        assert_eq!(next_zoom(1.05, true), 1.1);
    }
}
