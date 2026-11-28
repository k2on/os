//! One request, from a desktop as someone signs in to it:
//!
//!   POST /key  {"user": <name>, "password": <password>}
//!     -> 200 {"key": <their age key file>}
//!        401 when the password isn't theirs, or they have no key here
use std::convert::Infallible;
use std::sync::Arc;
use std::time::Duration;

use http_body_util::{BodyExt, Full, Limited};
use hyper::body::{Bytes, Incoming};
use hyper::header::{HeaderValue, CONTENT_TYPE};
use hyper::server::conn::http1;
use hyper::service::service_fn;
use hyper::{Method, Request, Response, StatusCode};
use hyper_util::rt::TokioIo;
use serde::Deserialize;
use serde_json::{json, Value};
use tokio::net::TcpListener;

use crate::config::Config;
use crate::kanidm;

type Reply = Response<Full<Bytes>>;

pub async fn serve(config: Arc<Config>) -> std::io::Result<()> {
    let listener = TcpListener::bind(&config.listen).await?;
    eprintln!("ark-keys: on {}", listener.local_addr()?);
    loop {
        let stream = match listener.accept().await {
            Ok((stream, _)) => stream,
            Err(e) => {
                eprintln!("ark-keys: accept: {e}");
                tokio::time::sleep(Duration::from_millis(100)).await;
                continue;
            }
        };
        let config = config.clone();
        tokio::spawn(async move {
            let service = service_fn(move |req| {
                let config = config.clone();
                async move { Ok::<_, Infallible>(route(config, req).await) }
            });
            let _ = http1::Builder::new().serve_connection(TokioIo::new(stream), service).await;
        });
    }
}

fn reply(status: StatusCode, body: Value) -> Reply {
    let mut response = Response::new(Full::new(Bytes::from(body.to_string())));
    *response.status_mut() = status;
    response.headers_mut().insert(CONTENT_TYPE, HeaderValue::from_static("application/json"));
    response
}

fn error(status: StatusCode, message: &str) -> Reply {
    reply(status, json!({ "message": message }))
}

#[derive(Deserialize)]
struct Ask {
    user: String,
    password: String,
}

async fn route(config: Arc<Config>, req: Request<Incoming>) -> Reply {
    if req.method() != Method::POST || req.uri().path() != "/key" {
        return error(StatusCode::NOT_FOUND, "not found");
    }
    let bytes = match Limited::new(req.into_body(), 16 * 1024).collect().await {
        Ok(body) => body.to_bytes(),
        Err(_) => return error(StatusCode::PAYLOAD_TOO_LARGE, "too large"),
    };
    let ask: Ask = match serde_json::from_slice(&bytes) {
        Ok(ask) => ask,
        Err(e) => return error(StatusCode::UNPROCESSABLE_ENTITY, &format!("bad request: {e}")),
    };
    // Same answer for someone without a key as for a wrong password, after
    // the same check: nothing tells who has one.
    let origin = config.kanidm.clone();
    let user = ask.user.clone();
    let checked = tokio::task::spawn_blocking(move || kanidm::check(&origin, &user, &ask.password)).await;
    let person = config.person(&ask.user);
    match checked {
        Ok(Ok(true)) if person.is_some() => {
            let file = &person.unwrap().key_file;
            match std::fs::read_to_string(file) {
                Ok(key) => {
                    eprintln!("ark-keys: {}'s key, to a desktop they signed in to", ask.user);
                    reply(StatusCode::OK, json!({ "key": key }))
                }
                Err(e) => {
                    eprintln!("ark-keys: reading {}: {e}", file.display());
                    error(StatusCode::INTERNAL_SERVER_ERROR, "no key")
                }
            }
        }
        Ok(Ok(_)) => {
            eprintln!("ark-keys: refused {}", ask.user);
            // A wrong guess costs a moment more.
            tokio::time::sleep(Duration::from_secs(1)).await;
            error(StatusCode::UNAUTHORIZED, "not theirs")
        }
        Ok(Err(e)) => {
            eprintln!("ark-keys: asking Kanidm about {}: {e}", ask.user);
            error(StatusCode::BAD_GATEWAY, "Kanidm can't say")
        }
        Err(e) => {
            eprintln!("ark-keys: {e}");
            error(StatusCode::INTERNAL_SERVER_ERROR, "failed")
        }
    }
}
