# Underscore: import-tree loads every other .nix under modules/ as a flake module.
#
# home-kettle-wifi: ./wifi.py with the ble_provisioning.py of the integration
# Home Assistant runs (../../_fellow_stagg.nix) on its path. That file alone:
# the integration's directory has a select.py, which would shadow the
# standard library's. Run by `ark service home kettle wifi` (../../cli/mod.rs).
{
  callPackage,
  linkFarm,
  python3,
  writeShellApplication,
}:
let
  fellow_stagg = callPackage ../../_fellow_stagg.nix { };
  provisioning = linkFarm "fellow-stagg-provisioning" {
    "ble_provisioning.py" = "${fellow_stagg}/custom_components/fellow_stagg/ble_provisioning.py";
  };
  python = python3.withPackages (p: [
    p.bleak
    p.cryptography
  ]);
in
writeShellApplication {
  name = "home-kettle-wifi";
  text = ''
    PYTHONPATH=${provisioning} exec ${python}/bin/python ${./wifi.py} "$@"
  '';
}
