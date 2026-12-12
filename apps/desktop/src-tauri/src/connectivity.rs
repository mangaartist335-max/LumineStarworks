//! A real check that BuildBrief's servers can be reached, used by the startup
//! screen before it opens the workspace.

use serde::Serialize;
use std::time::{Duration, Instant};
use url::Url;

#[derive(Debug, Clone, Serialize, PartialEq)]
#[serde(rename_all = "camelCase", tag = "state")]
pub enum Connection {
    /// The server answered.
    Online { millis: u64 },
    /// The server answered with an error (it's up but having trouble).
    ServerTrouble { status: u16 },
    /// No answer: no internet, DNS failure, firewall, timeout.
    Offline { reason: String },
}

/// What a given HTTP status means for the person.
pub fn classify(status: u16, millis: u64) -> Connection {
    if status >= 500 {
        Connection::ServerTrouble { status }
    } else {
        Connection::Online { millis }
    }
}

/// Fetches a small public file from the app (its web manifest).
pub async fn check(app: &Url) -> Connection {
    let mut url = app.clone();
    url.set_path("/manifest.webmanifest");
    let client = match reqwest::Client::builder()
        .timeout(Duration::from_secs(10))
        .connect_timeout(Duration::from_secs(6))
        .user_agent(concat!("BuildBriefDesktop/", env!("CARGO_PKG_VERSION")))
        .build()
    {
        Ok(client) => client,
        Err(err) => return Connection::Offline { reason: err.to_string() },
    };
    let started = Instant::now();
    match client.get(url).send().await {
        Ok(response) => classify(
            response.status().as_u16(),
            started.elapsed().as_millis().min(u64::MAX as u128) as u64,
        ),
        Err(err) => Connection::Offline {
            reason: if err.is_timeout() {
                "The connection timed out.".into()
            } else if err.is_connect() {
                "Couldn't connect.".into()
            } else {
                "The request failed.".into()
            },
        },
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn statuses_are_classified() {
        assert_eq!(classify(200, 120), Connection::Online { millis: 120 });
        // A 404 still proves the server is reachable.
        assert_eq!(classify(404, 5), Connection::Online { millis: 5 });
        assert_eq!(classify(503, 5), Connection::ServerTrouble { status: 503 });
    }

    #[test]
    fn serializes_with_a_state_tag() {
        let json = serde_json::to_string(&Connection::Offline { reason: "x".into() }).unwrap();
        assert_eq!(json, r#"{"state":"offline","reason":"x"}"#);
    }
}
