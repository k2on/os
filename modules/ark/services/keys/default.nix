# People's age keys, kept on adam for their desktops: keys.<domain>, on
# the tailnet.
#
# Everyone with a desktop home (ark.login.desktop.members, homes/default.nix)
# has a key, age_key_<name>, which their home's secrets are encrypted to.
# `ark secrets` makes it (age-keygen) and keeps its public half beside it,
# secrets/vars/age_key_<name>.pub, which is their ark.persons.<name>.ageKey
# unless that is set (lib/oidc.nix). Someone who has a key of their own
# already (ageKey set, no .pub yet) is asked for it instead, so theirs
# stays the same: the AGE-SECRET-KEY-1... line of their keys.txt.
#
# ark-keys (./server, Rust) hands it to the desktop they sign in to, once
# Kanidm accepts their password: the greeter passes it on right after
# Kanidm does (aspects/gui/homes.nix). Only adam can open the keys, and
# your admin keys; a desktop never can on its own, and a Kanidm password
# change needs nothing here.
{
  lib,
  config,
  root,
  ...
}:
let
  ark = config.ark;
  members = ark.login.desktop.members;
  keySecret = name: "age_key_${name}";
  hasPub = name: builtins.pathExists (root + "/secrets/vars/${keySecret name}.pub");
  ownKey = name: (ark.persons.${name}.ageKey or null) != null && !hasPub name;
in
{
  perSystem =
    { pkgs, ... }:
    {
      checks.ark-keys = pkgs.callPackage ../../_rust.nix { pname = "ark-keys"; };
    };

  ark.services.keys = {
    secrets = lib.genAttrs' members (
      name:
      lib.nameValuePair (keySecret name) {
        generate = if ownKey name then null else "age-keygen 2>/dev/null";
        public = "age-keygen -y";
        restartUnits = [ "ark-keys.service" ];
      }
    );

    nixos =
      {
        service,
        config,
        pkgs,
        ...
      }:
      let
        arkKeys = pkgs.callPackage ../../_rust.nix { pname = "ark-keys"; };
        # systemd hands each key to the service (LoadCredential), as a file
        # only it reads, wherever sops-nix puts it.
        credentials = "/run/credentials/ark-keys.service";
        settings = pkgs.writeText "ark-keys.json" (
          builtins.toJSON {
            listen = "127.0.0.1:${toString service.port}";
            kanidm = "https://id.${ark.mainDomain}";
            persons = map (name: {
              inherit name;
              keyFile = "${credentials}/${keySecret name}";
            }) members;
          }
        );
      in
      {
        systemd.services.ark-keys = {
          description = "People's age keys, for their desktops";
          wantedBy = [ "multi-user.target" ];
          after = [ "network-online.target" ];
          wants = [ "network-online.target" ];
          serviceConfig = {
            ExecStart = "${lib.getExe arkKeys} serve ${settings}";
            LoadCredential = map (
              name: "${keySecret name}:${config.sops.secrets.${keySecret name}.path}"
            ) members;
            DynamicUser = true;
            Restart = "on-failure";
            RestartSec = 5;
            ProtectSystem = "strict";
            ProtectHome = true;
            PrivateTmp = true;
            NoNewPrivileges = true;
          };
        };
      };
  };
}
