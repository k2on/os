# Diagrams of the network, drawn by nix-topology from the hosts' own
# configs:
#
#   nix build '.?submodules=1#topology.x86_64-linux.config.output'
#
# gives result/main.svg (every host, its interfaces and services, and
# what is plugged into what) and result/network.svg (the networks: the
# home LAN, the tailnet, the internet).
#
# Most of it comes from the hosts themselves: the services they run
# (nix-topology knows nginx, kanidm, headscale, openssh, restic, ...; ark's
# own services are added below from ark.hostedServices, with their icons
# and domains). What no config says is written here: the home router, which
# host is plugged into what, and the tailnet's links.
{
  inputs,
  config,
  lib,
  root,
  ...
}:
let
  flakeConfig = config;

  # An svg with its viewBox made square around the drawing, centred, no
  # width or height on its root, no display:inline and no <metadata> (whose
  # text the renderer draws).
  dropMetadata =
    svg:
    let
      before = lib.splitString "<metadata" svg;
      after = lib.splitString "</metadata>" svg;
    in
    if lib.length before == 2 && lib.length after == 2 then lib.head before + lib.last after else svg;
  squareSvg =
    svg:
    let
      parts = builtins.split "(<svg[^>]*>)" (
        lib.replaceStrings [ "display:inline;" "display:inline" ] [ "" "" ] (dropMetadata svg)
      );
      tag = lib.head (lib.elemAt parts 1);
      viewBox = builtins.match ".*viewBox=\"([^\"]*)\".*" tag;
      nums = map builtins.fromJSON (
        lib.filter (x: x != "") (
          lib.splitString " " (lib.replaceStrings [ "," ] [ " " ] (lib.head viewBox))
        )
      );
      x = lib.elemAt nums 0;
      y = lib.elemAt nums 1;
      w = lib.elemAt nums 2;
      h = lib.elemAt nums 3;
      side = if w > h then w else h;
      squared = "viewBox=\"${toString (x - (side - w) / 2.0)} ${
        toString (y - (side - h) / 2.0)
      } ${toString side} ${toString side}\"";
      bare = lib.concatStrings (
        map (p: if lib.isList p then "" else p) (builtins.split "[[:space:]](width|height)=\"[^\"]*\"" tag)
      );
      newTag =
        if viewBox == null then
          bare
        else
          builtins.replaceStrings [ "viewBox=\"${lib.head viewBox}\"" ] [ squared ] bare;
    in
    lib.head parts + newTag + lib.concatStrings (lib.filter lib.isString (lib.drop 2 parts));
in
{
  imports = [ inputs.nix-topology.flakeModule ];

  # Every host is a node: nix-topology's module, and what the host's den
  # entry already knows about it.
  den.schema.host.includes = [
    (
      { host, ... }:
      lib.optionalAttrs (host ? class && host.class == "nixos") {
        nixos =
          { config, ... }:
          let
            hostedServices = config.ark.hostedServices or [ ];
            known = config.topology.serviceRegistry;
            iconFile = name: root + "/modules/ark/services/${name}/icon.svg";
            # nix-topology wants square icons and its renderer (satori) no
            # display:inline: a copy fixed up for it, the icon itself as is.
            icon = name: builtins.toFile "${name}-icon.svg" (squareSvg (builtins.readFile (iconFile name)));
            # ark services and the NixOS service each runs.
            wraps = {
              cloud = "nextcloud";
              dash = "grafana";
              git = "gitea";
              pass = "vaultwarden";
              photos = [
                "immich"
                "immich-public-proxy"
              ];
            };
            domain = name: lib.findFirst (_: true) null (flakeConfig.ark.serviceDomains.${name} or [ ]);
          in
          {
            imports = [ inputs.nix-topology.nixosModules.default ];

            topology.self = {
              hardware.info = lib.mkIf (host ? provider && host.provider != null) (
                lib.concatStringsSep " " (
                  lib.filter (x: x != null) [
                    host.provider
                    (host.server-type or null)
                    (host.region or null)
                  ]
                )
              );

              # Every host but a desktop is on the tailnet as itself
              # (aspects/defaults/tailnet.nix); a desktop joins as whoever
              # signs in, but is on it all the same.
              interfaces.tailscale0 = lib.mkIf config.services.tailscale.enable {
                network = "tailnet";
                type = "wireguard";
                virtual = true;
                # Peers talk to each other directly; headscale (benj) only
                # hands out the keys. Drawn as a link to benj, in the network
                # view only.
                renderer.hidePhysicalConnections = true;
                physicalConnections = lib.mkIf (host.name != "benj") [
                  (config.lib.topology.mkConnection "benj" "tailscale0")
                ];
              };

              # ark's services, by name, with their own icons and domains. One
              # nix-topology already knows (headscale, radicale, ...) keeps its
              # icon and gets the domain.
              services = lib.mkMerge [
                (lib.genAttrs hostedServices (
                  name:
                  {
                    info = lib.mkIf (domain name != null) (domain name);
                  }
                  // lib.optionalAttrs (!(known ? ${name})) {
                    name = lib.mkDefault (
                      lib.toUpper (lib.substring 0 1 name)
                      + lib.replaceStrings [ "-" ] [ " " ] (lib.substring 1 (-1) name)
                    );
                    icon = lib.mkIf (builtins.pathExists (iconFile name)) (icon name);
                  }
                ))

                # What an ark service runs underneath shows as the ark service
                # alone.
                (lib.genAttrs
                  (lib.concatMap lib.toList (
                    lib.attrValues (lib.filterAttrs (service: _: lib.elem service hostedServices) wraps)
                  ))
                  (_: {
                    hidden = true;
                  })
                )

                # One entry for the backups, not one per service and place
                # (lib/backups.nix).
                (lib.mapAttrs' (
                  name: _: lib.nameValuePair "restic-backup-${name}" { hidden = true; }
                ) config.services.restic.backups)
                (lib.mkIf (config.services.restic.backups != { }) {
                  backups = {
                    name = "Backups";
                    icon = "services.restic";
                    info = lib.concatStringsSep ", " (lib.attrNames (config.ark.backup.locations or { }));
                    details.jobs.text = toString (lib.length (lib.attrNames config.services.restic.backups));
                  };
                })
              ];
            };
          };
      }
    )
  ];

  # What no host's config says: the home network, and who is plugged into
  # what. The interface names are the hardware's (eno1 on adam, wlan0 on the
  # Asahi Macs); the router's are made up.
  perSystem.topology.modules = [
    (
      { config, ... }:
      let
        inherit (config.lib.topology) mkInternet mkRouter mkConnection;
      in
      {
        networks.home = {
          name = "Home";
          # Change to the router's subnet.
          cidrv4 = "192.168.1.0/24";
        };
        networks.tailnet = {
          name = "Tailnet (headscale on benj)";
          cidrv4 = "100.64.0.0/10";
          style = {
            primaryColor = "#cba6f7";
            secondaryColor = null;
            pattern = "dashed";
          };
        };

        nodes.internet = mkInternet {
          connections = [
            (mkConnection "router" "wan")
            (mkConnection "benj" "eth0")
          ];
        };

        nodes.router = mkRouter "Home router" {
          info = "ISP router";
          interfaceGroups = [
            [
              "lan1"
              "wifi"
            ]
            [ "wan" ]
          ];
          connections.lan1 = mkConnection "adam" "eno1";
          connections.wifi = [
            (mkConnection "ephr" "wlan0")
            (mkConnection "cale" "wlan0")
          ];
          interfaces.lan1.network = "home";
          interfaces.wifi.type = "wifi";
        };

        nodes.adam = {
          hardware.info = "Home server";
          interfaces.eno1.network = "home";
          interfaces.tailscale0.addresses = [ "100.64.0.1" ];
        };
        nodes.ephr = {
          hardware.info = "MacBook Air (M1, 2020): backups";
          interfaces.wlan0 = {
            network = "home";
            type = "wifi";
          };
        };
        nodes.cale = {
          deviceIcon = "devices.laptop";
          hardware.info = "MacBook (Apple silicon)";
          interfaces.wlan0 = {
            network = "home";
            type = "wifi";
          };
        };
        nodes.benj = {
          deviceIcon = "devices.cloud-server";
          interfaces.eth0.addresses = [ "public IPv4" ];
        };
      }
    )
  ];
}
