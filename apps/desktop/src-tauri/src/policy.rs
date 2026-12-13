//! Where the main window may go.
//!
//! The window shows BuildBrief's own bundled pages and the hosted BuildBrief
//! app. Anything else (Stripe checkout, help articles, links inside generated
//! apps) opens in the person's normal browser, and unsafe schemes go nowhere.

use url::Url;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Decision {
    /// Load it in the BuildBrief window.
    Allow,
    /// Open it in the system browser (or mail app) instead.
    OpenExternally(Url),
    /// Ignore it.
    Block,
}

/// True for BuildBrief's bundled pages (startup, offline, settings).
pub fn is_local_page(url: &Url) -> bool {
    match url.scheme() {
        // macOS and Linux
        "tauri" => url.host_str() == Some("localhost"),
        // Windows serves bundled pages from http(s)://tauri.localhost
        "http" | "https" => {
            url.host_str() == Some("tauri.localhost")
                // `tauri dev` serves the pages from Vite on this port.
                || (cfg!(debug_assertions)
                    && url.host_str() == Some("localhost")
                    && url.port() == Some(1420))
        }
        _ => false,
    }
}

fn is_app_origin(url: &Url, app: &Url) -> bool {
    url.scheme() == "https" && url.origin() == app.origin()
}

/// A top-level navigation inside the main window.
pub fn navigation(url: &Url, app: &Url) -> Decision {
    if is_local_page(url) || is_app_origin(url, app) {
        return Decision::Allow;
    }
    match url.scheme() {
        // A blank page appears briefly during some redirects.
        "about" if url.as_str() == "about:blank" => Decision::Allow,
        "http" | "https" | "mailto" => Decision::OpenExternally(url.clone()),
        _ => Decision::Block,
    }
}

/// A request to open a new window (`window.open`, `target="_blank"`).
/// BuildBrief never opens extra browser windows: links go to the system
/// browser, where people already have their tabs, passwords and extensions.
pub fn new_window(url: &Url) -> Decision {
    match url.scheme() {
        "http" | "https" | "mailto" => Decision::OpenExternally(url.clone()),
        _ => Decision::Block,
    }
}

/// Checkout and the billing portal are Stripe pages. When the person comes
/// back from one, the app page is refreshed once so the plan shown is current.
pub fn is_billing_page(url: &Url) -> bool {
    matches!(
        url.host_str(),
        Some("checkout.stripe.com") | Some("billing.stripe.com")
    )
}

/// The page to remember for "open where you left off": only signed-in app
/// pages, never sign-in, sign-up or one-off pages.
pub fn resumable_path(url: &Url, app: &Url) -> Option<String> {
    if !is_app_origin(url, app) {
        return None;
    }
    let path = url.path();
    let allowed = path == "/dashboard"
        || path == "/settings"
        || path == "/projects/new"
        || is_project_path(path);
    allowed.then(|| path.to_string())
}

fn is_project_path(path: &str) -> bool {
    let Some(id) = path.strip_prefix("/projects/") else {
        return false;
    };
    !id.is_empty()
        && id.len() <= 64
        && id
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
}

/// Turns a remembered path back into a URL, re-checking it.
pub fn resume_url(path: &str, app: &Url) -> Option<Url> {
    let mut url = app.clone();
    url.set_path(path);
    url.set_query(None);
    url.set_fragment(None);
    resumable_path(&url, app).map(|_| url)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn u(s: &str) -> Url {
        Url::parse(s).unwrap()
    }
    fn app() -> Url {
        u("https://buildbrief-beta.vercel.app")
    }

    #[test]
    fn bundled_pages_and_the_app_load_inside() {
        assert_eq!(navigation(&u("http://tauri.localhost/index.html"), &app()), Decision::Allow);
        assert_eq!(navigation(&u("tauri://localhost/settings.html"), &app()), Decision::Allow);
        assert_eq!(navigation(&u("https://buildbrief-beta.vercel.app/dashboard"), &app()), Decision::Allow);
        assert_eq!(navigation(&u("about:blank"), &app()), Decision::Allow);
    }

    #[test]
    fn look_alike_hosts_are_not_the_app() {
        for url in [
            "https://buildbrief-beta.vercel.app.evil.example/",
            "https://evil-buildbrief-beta.vercel.app/",
            "http://buildbrief-beta.vercel.app/", // not https
            "https://buildbrief-beta.vercel.app:8443/",
            "https://tauri.localhost.example/",
        ] {
            assert!(
                matches!(navigation(&u(url), &app()), Decision::OpenExternally(_)),
                "{url}"
            );
        }
    }

    #[test]
    fn checkout_and_other_sites_open_in_the_browser() {
        let checkout = u("https://checkout.stripe.com/c/pay/cs_test_123");
        assert_eq!(navigation(&checkout, &app()), Decision::OpenExternally(checkout.clone()));
        assert!(is_billing_page(&checkout));
        assert!(is_billing_page(&u("https://billing.stripe.com/p/session/x")));
        assert!(!is_billing_page(&u("https://stripe.com.evil.example/")));
        let mail = u("mailto:help@example.com");
        assert_eq!(navigation(&mail, &app()), Decision::OpenExternally(mail));
    }

    #[test]
    fn unsafe_schemes_are_blocked() {
        for url in [
            "javascript:alert(1)",
            "file:///C:/Windows/System32/calc.exe",
            "data:text/html,<script>alert(1)</script>",
            "ms-settings:privacy",
            "about:srcdoc",
        ] {
            assert_eq!(navigation(&u(url), &app()), Decision::Block, "{url}");
            assert_eq!(new_window(&u(url)), Decision::Block, "{url}");
        }
    }

    #[test]
    fn new_windows_always_go_to_the_browser() {
        let terms = u("https://buildbrief-beta.vercel.app/terms");
        assert_eq!(new_window(&terms), Decision::OpenExternally(terms));
    }

    #[test]
    fn dev_server_is_only_local_in_debug_builds() {
        let dev = u("http://localhost:1420/");
        assert_eq!(is_local_page(&dev), cfg!(debug_assertions));
        assert!(!is_local_page(&u("http://localhost:3000/")));
    }

    #[test]
    fn only_workspace_pages_are_remembered() {
        let a = app();
        assert_eq!(resumable_path(&u("https://buildbrief-beta.vercel.app/dashboard?x=1"), &a).as_deref(), Some("/dashboard"));
        assert_eq!(
            resumable_path(&u("https://buildbrief-beta.vercel.app/projects/1b9d6bcd-bbfd-4b2d-9b5d-ab8dfbbd4bed"), &a).as_deref(),
            Some("/projects/1b9d6bcd-bbfd-4b2d-9b5d-ab8dfbbd4bed")
        );
        for url in [
            "https://buildbrief-beta.vercel.app/auth/sign-in",
            "https://buildbrief-beta.vercel.app/projects/../../etc",
            "https://buildbrief-beta.vercel.app/projects/a/b",
            "https://checkout.stripe.com/dashboard",
            "https://buildbrief-beta.vercel.app/",
        ] {
            assert_eq!(resumable_path(&u(url), &a), None, "{url}");
        }
    }

    #[test]
    fn resume_rechecks_the_stored_path() {
        let a = app();
        assert!(resume_url("/dashboard", &a).is_some());
        assert!(resume_url("//evil.example/x", &a).is_none());
        assert!(resume_url("/auth/sign-in", &a).is_none());
    }
}
