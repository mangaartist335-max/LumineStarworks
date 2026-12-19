//! Build-time settings: which BuildBrief servers this copy of the app talks to.
//!
//! Defaults point at the live BuildBrief app. Release builds can override them
//! with environment variables (checked in build.rs).

use url::Url;

/// The hosted BuildBrief app. All accounts, projects, AI and billing live here.
pub const DEFAULT_APP_URL: &str = "https://buildbrief-beta.vercel.app";

/// Public key that update packages must be signed with (minisign format).
pub const UPDATER_PUBLIC_KEY: &str = include_str!("../updater-public.key");

fn env_url(value: Option<&'static str>) -> Option<Url> {
    let value = value?.trim();
    if value.is_empty() {
        return None;
    }
    Url::parse(value).ok().filter(|url| url.scheme() == "https")
}

/// The BuildBrief web app (always https in release builds).
pub fn app_url() -> Url {
    env_url(option_env!("BUILDBRIEF_APP_URL"))
        .unwrap_or_else(|| Url::parse(DEFAULT_APP_URL).expect("default app URL is valid"))
}

/// The official BuildBrief website, when this build knows its address.
pub fn website_url() -> Option<Url> {
    env_url(option_env!("BUILDBRIEF_WEBSITE_URL"))
}

/// Where the updater looks for new versions. `None` means updates are off for
/// this build (for example a local test build).
pub fn update_endpoint() -> Option<Url> {
    env_url(option_env!("BUILDBRIEF_UPDATE_ENDPOINT"))
}

/// Release channel this build belongs to.
pub fn channel() -> &'static str {
    match option_env!("BUILDBRIEF_CHANNEL") {
        Some("beta") => "beta",
        _ => "stable",
    }
}

/// A page inside the hosted app, built from a fixed path so nothing outside
/// the app's own origin can be reached this way.
pub fn app_page(path: &str) -> Url {
    let mut url = app_url();
    let (path, fragment) = match path.split_once('#') {
        Some((p, f)) => (p, Some(f)),
        None => (path, None),
    };
    url.set_path(path);
    url.set_query(None);
    url.set_fragment(fragment);
    url
}

/// Fixed links the bundled pages may open in the system browser.
#[derive(Debug, Clone, Copy, PartialEq, Eq, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Link {
    Website,
    Docs,
    ReleaseNotes,
    Support,
    Privacy,
    Terms,
    WebView2Download,
}

impl Link {
    pub fn url(self) -> Option<Url> {
        let site = website_url();
        let on_site = |path: &str| {
            site.clone().map(|mut url| {
                url.set_path(path);
                url
            })
        };
        match self {
            Link::Website => site,
            // The website hosts the docs and release notes; the app's own
            // support page is the fallback when this build has no website.
            Link::Docs => on_site("/docs").or_else(|| Some(app_page("/support"))),
            Link::ReleaseNotes => on_site("/changelog"),
            Link::Support => Some(app_page("/support")),
            Link::Privacy => Some(app_page("/privacy")),
            Link::Terms => Some(app_page("/terms")),
            Link::WebView2Download => {
                Url::parse("https://developer.microsoft.com/microsoft-edge/webview2/").ok()
            }
        }
    }
}

/// Pages of the hosted app the desktop menus and settings can open.
#[derive(Debug, Clone, Copy, PartialEq, Eq, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum AppPage {
    Dashboard,
    NewProject,
    Account,
    Billing,
    Pricing,
    Support,
}

impl AppPage {
    pub fn path(self) -> &'static str {
        match self {
            AppPage::Dashboard => "/dashboard",
            AppPage::NewProject => "/projects/new",
            AppPage::Account => "/settings",
            AppPage::Billing => "/settings#billing",
            AppPage::Pricing => "/pricing",
            AppPage::Support => "/support",
        }
    }

    pub fn url(self) -> Url {
        app_page(self.path())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn default_app_url_is_https() {
        assert_eq!(app_url().scheme(), "https");
    }

    #[test]
    fn app_pages_stay_on_the_app_origin() {
        for page in [
            AppPage::Dashboard,
            AppPage::NewProject,
            AppPage::Account,
            AppPage::Billing,
            AppPage::Pricing,
            AppPage::Support,
        ] {
            let url = page.url();
            assert_eq!(url.origin(), app_url().origin(), "{page:?}");
        }
        assert_eq!(AppPage::Billing.url().fragment(), Some("billing"));
    }

    #[test]
    fn every_fixed_link_is_https() {
        for link in [
            Link::Website,
            Link::Docs,
            Link::ReleaseNotes,
            Link::Support,
            Link::Privacy,
            Link::Terms,
            Link::WebView2Download,
        ] {
            if let Some(url) = link.url() {
                assert_eq!(url.scheme(), "https", "{link:?}");
            }
        }
    }

    #[test]
    fn updater_key_is_present() {
        assert!(UPDATER_PUBLIC_KEY.trim().len() > 40);
    }

    #[test]
    fn tauri_config_uses_the_same_updater_key_and_strict_checks() {
        let conf: serde_json::Value =
            serde_json::from_str(include_str!("../tauri.conf.json")).unwrap();
        let updater = &conf["plugins"]["updater"];
        assert_eq!(updater["pubkey"].as_str().unwrap().trim(), UPDATER_PUBLIC_KEY.trim());
        assert_eq!(updater["requireSignedVersion"], true);
        assert_eq!(conf["identifier"], "com.luminestarworks.buildbrief");
    }

    #[test]
    fn versions_match_everywhere() {
        let package: serde_json::Value =
            serde_json::from_str(include_str!("../../package.json")).unwrap();
        assert_eq!(package["version"].as_str().unwrap(), env!("CARGO_PKG_VERSION"));
    }
}
