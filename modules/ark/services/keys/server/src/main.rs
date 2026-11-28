//! ark-keys: each person's age key, for their desktop as they sign in.
//!
//!   ark-keys serve <config.json>
//!
//! A desktop sends the name and password someone just signed in with
//! (aspects/gui/homes.nix); if Kanidm accepts the password as theirs
//! (kanidm.rs), the answer is their key, which their home's secrets are
//! encrypted to. Only people with a desktop home have a key here, from
//! sops (../default.nix). Kanidm locks an account for a while after wrong
//! passwords, so this is no faster a way to guess one than a desktop is.
use std::path::Path;
use std::sync::Arc;

mod config;
mod http;
mod kanidm;

pub type Result<T> = std::result::Result<T, Box<dyn std::error::Error + Send + Sync>>;

fn serve(config: config::Config) -> Result<()> {
    eprintln!("ark-keys: {} people", config.persons.len());
    let config = Arc::new(config);
    let runtime = tokio::runtime::Builder::new_multi_thread().enable_all().build()?;
    runtime.block_on(http::serve(config))?;
    Ok(())
}

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let result = match args.iter().map(String::as_str).collect::<Vec<_>>()[..] {
        ["serve", path] => config::Config::load(Path::new(path)).and_then(serve),
        _ => Err("usage: ark-keys serve <config.json>".into()),
    };
    if let Err(e) = result {
        eprintln!("ark-keys: {e}");
        std::process::exit(1);
    }
}
