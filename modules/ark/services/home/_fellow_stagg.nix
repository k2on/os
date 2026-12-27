# The Fellow Stagg EKG Pro kettle's integration, over its Wi-Fi HTTP CLI
# (and Bluetooth). Not in nixpkgs (its `fellow` is the Aiden brewer).
# Mounted into Home Assistant (./default.nix) and used by
# ./scripts/fellow (`ark service home kettle wifi`). Newest stable release:
# github.com/bramboe/stagg-ekg-plus-ha/releases.
{ fetchFromGitHub }:
fetchFromGitHub {
  owner = "bramboe";
  repo = "stagg-ekg-plus-ha";
  rev = "v1.4.2";
  hash = "sha256-bUSQcAqm+MDL94nTTTaMLm3zCpAiYgDfBrttzYWPAdY=";
}
