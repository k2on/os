# Each host's age key, from its ssh host key, as a file in the repo:
# modules/host/<host>/keys/age.pub, which ark.hostKey reads (lib/secrets.nix).
# ssh-to-age makes them in an ordinary build; `nix run .#write-files`
# writes them into the repo, and `nix flake check` fails while one is out of
# date with its ssh_host_ed25519_key.pub (the "files:..." checks).
{
  inputs,
  lib,
  root,
  ...
}:
let
  hostDir = h: root + "/modules/host/${h}";
  hosts = lib.filter (h: builtins.pathExists (hostDir h + "/keys/ssh_host_ed25519_key.pub")) (
    lib.attrNames (builtins.readDir (root + "/modules/host"))
  );
in
{
  imports = [ "${inputs.files}/flake-module.nix" ];

  perSystem =
    { pkgs, ... }:
    {
      files.writer.app = true;
      files.file = lib.genAttrs' hosts (
        h:
        lib.nameValuePair "modules/host/${h}/keys/age.pub" {
          source = pkgs.runCommand "${h}-age.pub" { nativeBuildInputs = [ pkgs.ssh-to-age ]; } ''
            ssh-to-age -i ${hostDir h + "/keys/ssh_host_ed25519_key.pub"} > $out
          '';
        }
      );
    };
}
