//! `ark service home ...`: Home Assistant's devices, set up from a laptop.
//!
//! The Fellow Stagg EKG Pro kettle joins Wi-Fi over this machine's Bluetooth,
//! without the Fellow app (../scripts/fellow/wifi.py, the flake's
//! home-kettle-wifi). Then Home Assistant adds it by its URL (../default.nix).
//!
//! This file is found by ../../../cli/build.rs and compiled as a module of
//! the `ark` crate, like money's.
use std::process::Command;

use anyhow::Result;
use clap::{Arg, ArgAction, ArgMatches, Command as Clap};

use crate::service::{Ctx, Service};
use crate::util;

pub static SERVICE: Service = Service {
    name: "home",
    about: "Home Assistant's devices: putting the kettle on Wi-Fi",
    command,
    run,
};

fn command() -> Clap {
    Clap::new("home")
        .subcommand_required(true)
        .arg_required_else_help(true)
        .subcommand(
            Clap::new("kettle")
                .about("The Fellow Stagg EKG Pro kettle")
                .subcommand_required(true)
                .arg_required_else_help(true)
                .subcommand(
                    Clap::new("wifi")
                        .about("Put the kettle on Wi-Fi over this machine's Bluetooth")
                        .long_about(
                            "Put the kettle on Wi-Fi over this machine's Bluetooth, without the Fellow \
                             app: finds it, asks for the network (2.4 GHz) and its password, and says \
                             the URL to add it in Home Assistant with. The kettle near, the Fellow app \
                             closed; one already set up may need a factory reset first.",
                        )
                        .arg(
                            Arg::new("scan-only")
                                .long("scan-only")
                                .action(ArgAction::SetTrue)
                                .help("Only find the kettle and read it; send nothing"),
                        ),
                ),
        )
}

fn run(ctx: &Ctx, m: &ArgMatches) -> Result<()> {
    match m.subcommand() {
        Some(("kettle", m)) => match m.subcommand() {
            Some(("wifi", m)) => kettle_wifi(ctx, m.get_flag("scan-only")),
            _ => unreachable!("subcommand_required"),
        },
        _ => unreachable!("subcommand_required"),
    }
}

/// `ark service home kettle wifi`: the terminal is the script's, it asks
/// for the password.
fn kettle_wifi(ctx: &Ctx, scan_only: bool) -> Result<()> {
    let mut cmd = Command::new("nix");
    cmd.args(["run", ".?submodules=1#home-kettle-wifi", "--"])
        .current_dir(&ctx.root);
    if scan_only {
        cmd.arg("--scan-only");
    }
    util::status(&mut cmd, "home-kettle-wifi")
}
