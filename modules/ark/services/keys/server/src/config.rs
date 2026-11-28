//! What ../default.nix renders. Keys are paths to their files.
use std::fs;
use std::path::{Path, PathBuf};

use serde::Deserialize;

use crate::Result;

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Config {
    /// Where desktops' requests arrive (behind nginx).
    pub listen: String,
    /// Kanidm's origin, https://id.<domain>.
    pub kanidm: String,
    pub persons: Vec<Person>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Person {
    pub name: String,
    pub key_file: PathBuf,
}

impl Config {
    pub fn load(path: &Path) -> Result<Config> {
        let text = fs::read_to_string(path).map_err(|e| format!("reading {}: {e}", path.display()))?;
        Ok(serde_json::from_str(&text)?)
    }

    pub fn person(&self, name: &str) -> Option<&Person> {
        self.persons.iter().find(|p| p.name == name)
    }
}
