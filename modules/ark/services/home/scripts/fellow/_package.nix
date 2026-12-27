# Underscore: import-tree loads every other .nix under modules/ as a flake module.
#
# home-kettle-wifi: ./wifi.py with the integration Home Assistant runs
# (../../_fellow_stagg.nix) on its path, for its ble_provisioning.py. Run by
# `ark service home kettle wifi` (../../cli/mod.rs).
{
  callPackage,
  python3,
  writeShellApplication,
}:
let
  fellow_stagg = callPackage ../../_fellow_stagg.nix { };
  python = python3.withPackages (p: [
    p.bleak
    p.cryptography
  ]);
in
writeShellApplication {
  name = "home-kettle-wifi";
  text = ''
    PYTHONPATH=${fellow_stagg}/custom_components/fellow_stagg \
      exec ${python}/bin/python ${./wifi.py} "$@"
  '';
}
