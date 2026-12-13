// Build-time configuration for the BuildBrief desktop app.
//
// Release builds can point at different servers through environment variables
// (see docs/WINDOWS_BUILD_GUIDE.md). They are checked here so a typo fails the
// build instead of shipping an app that can't connect.
const ENV_URLS: &[(&str, bool)] = &[
    // (name, required to be https)
    ("BUILDBRIEF_APP_URL", true),
    ("BUILDBRIEF_WEBSITE_URL", true),
    ("BUILDBRIEF_UPDATE_ENDPOINT", true),
];

// Every command the bundled pages may call. Listing them here makes Tauri
// generate one permission per command, so each window only gets the commands
// its capability file names (see capabilities/). Hosted pages get none.
const COMMANDS: &[&str] = &[
    "startup_info",
    "check_connection",
    "open_workspace",
    "open_settings",
    "get_settings",
    "update_setting",
    "set_launch_at_login",
    "choose_export_folder",
    "reset_export_folder",
    "open_exports_folder",
    "list_exports",
    "reveal_export",
    "clear_exports",
    "open_app_page",
    "open_link",
    "check_for_update",
    "install_update",
    "about_info",
    "open_licenses",
];

fn main() {
    for (name, https_only) in ENV_URLS {
        println!("cargo:rerun-if-env-changed={name}");
        if let Ok(value) = std::env::var(name) {
            let value = value.trim();
            if value.is_empty() {
                continue;
            }
            if *https_only && !value.starts_with("https://") {
                panic!("{name} must start with https:// (got {value:?})");
            }
            if value.contains(char::is_whitespace) {
                panic!("{name} must not contain spaces");
            }
        }
    }
    println!("cargo:rerun-if-env-changed=BUILDBRIEF_CHANNEL");
    if let Ok(channel) = std::env::var("BUILDBRIEF_CHANNEL") {
        if !matches!(channel.as_str(), "" | "stable" | "beta") {
            panic!("BUILDBRIEF_CHANNEL must be stable or beta");
        }
    }
    println!("cargo:rerun-if-changed=updater-public.key");

    tauri_build::try_build(
        tauri_build::Attributes::new()
            .app_manifest(tauri_build::AppManifest::new().commands(COMMANDS)),
    )
    .expect("failed to run the Tauri build script");
}
