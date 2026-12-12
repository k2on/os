{ config, ... }:
let
  inherit (config.ark) mergeServices assignServicePorts serviceDomain;
in
{
  den.aspects.ark-nginx.nixos =
    {
      ark-service,
      lib,
      host,
      ...
    }@args:
    let
      services = mergeServices ark-service;
      ports = assignServicePorts services;
      # Only services with a web endpoint (lib/services.nix).
      serviceVhosts = lib.mapAttrs' (
        name: spec:
        lib.nameValuePair (serviceDomain name spec) {
          useACMEHost = config.ark.mainDomain;
          forceSSL = true;
          locations."/" = {
            # `127.0.0.1`, not `localhost`: nginx resolves the latter to `[::1]`
            # as well, and every service here binds v4 — so one request in a
            # few landed on an address nothing answers on and was a 502. GETs
            # were retried on the other address and hid it; POSTs are not
            # retried, which is how harken's calls to Home Assistant went
            # missing.
            proxyPass = "http://127.0.0.1:${toString ports.${name}}";
            proxyWebsockets = true;
          };
        }
      ) (lib.filterAttrs (_: s: s.web or true) services);

      # The public names (lib/public.nix): on 443 as everything else, and on
      # ark.publicPort, where the vps sends them and nothing else answers.
      # Whoever defines a public name's vhost, this only adds where it
      # listens.
      publicPort = config.ark.publicPort;
      publicNames = lib.attrNames (lib.filterAttrs (_: port: port == 443) config.ark.publicDomains);
      listenOn =
        port: ssl: map (addr: { inherit addr port ssl; }) args.config.services.nginx.defaultListenAddresses;
    in
    {
      services.nginx = {
        enable = true;
        recommendedProxySettings = true;
        recommendedTlsSettings = true;
        recommendedGzipSettings = true;
        clientMaxBodySize = "1G";

        virtualHosts = lib.mkMerge [
          serviceVhosts
          (lib.genAttrs publicNames (_: {
            listen = listenOn 80 false ++ listenOn 443 true ++ listenOn publicPort true;
          }))
          {
            # equivalent of cloudflared's `default = "http_status:404"`
            "_" = {
              default = true;
              useACMEHost = config.ark.mainDomain;
              addSSL = true;
              locations."/".return = "404";
            };
            # Any other name asked for on the public port: a private one,
            # through the vps, with a public name's TLS.
            public-other = {
              serverName = "_";
              default = true;
              useACMEHost = config.ark.mainDomain;
              onlySSL = true;
              listen = listenOn publicPort true;
              locations."/".return = "421";
            };
          }
        ];
      };

      networking.firewall.allowedTCPPorts = [ 443 ]; # 80 too if you want HTTP→HTTPS redirects
      # The public port: the vps reaches it over the tailnet.
      networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ publicPort ];

      # nginx needs read access to the cert, which is group-owned by kanidm
      # TODO: FIXME
      users.users.nginx.extraGroups = [ "kanidm" ];
    };
}
