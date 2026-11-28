//! Whether a password is someone's, as Kanidm says: their POSIX password,
//! the one they sign in to a desktop with, checked the way kanidm-unixd
//! checks it. That takes a session, an anonymous one will do:
//!
//!   POST /v1/auth {"step": {"init": "anonymous"}}   -> a session id header
//!   POST /v1/auth {"step": {"begin": "anonymous"}}
//!   POST /v1/auth {"step": {"cred": "anonymous"}}   -> {"state": {"success": <token>}}
//!   POST /v1/account/<name>/_unix/_auth {"value": <password>}
//!     -> a token of theirs if it is theirs, null if not
use std::time::Duration;

use serde_json::{json, Value};

use crate::Result;

const SESSION: &str = "X-KANIDM-AUTH-SESSION-ID";

fn agent() -> ureq::Agent {
    ureq::AgentBuilder::new().timeout(Duration::from_secs(10)).build()
}

fn token(agent: &ureq::Agent, origin: &str) -> Result<String> {
    let url = format!("{origin}/v1/auth");
    let init = agent.post(&url).send_json(json!({ "step": { "init": "anonymous" } }))?;
    let session = init.header(SESSION).ok_or("Kanidm gave no session")?.to_string();
    agent
        .post(&url)
        .set(SESSION, &session)
        .send_json(json!({ "step": { "begin": "anonymous" } }))?;
    let done: Value = agent
        .post(&url)
        .set(SESSION, &session)
        .send_json(json!({ "step": { "cred": "anonymous" } }))?
        .into_json()?;
    match done["state"]["success"].as_str() {
        Some(token) => Ok(token.to_string()),
        None => Err(format!("Kanidm refused an anonymous session: {}", done["state"]).into()),
    }
}

/// Ok(false) for a wrong password, someone without a POSIX password, or
/// someone Kanidm doesn't know; Err only when Kanidm can't say.
pub fn check(origin: &str, name: &str, password: &str) -> Result<bool> {
    let agent = agent();
    let token = token(&agent, origin)?;
    let answer = agent
        .post(&format!("{origin}/v1/account/{name}/_unix/_auth"))
        .set("Authorization", &format!("Bearer {token}"))
        .send_json(json!({ "value": password }));
    match answer {
        Ok(response) => Ok(!response.into_json::<Value>()?.is_null()),
        Err(ureq::Error::Status(400..=404, _)) => Ok(false),
        Err(e) => Err(e.into()),
    }
}
