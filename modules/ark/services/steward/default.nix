# Steward (github.com/k2on/steward), at steward.<mainDomain>, open to the
# internet: its web app and API server, and the zero-cache that syncs its
# clients. All of it is Steward's own module; here is what this host adds.
{ self, config, ... }:
let
  ark = config.ark;
in
{
  ark.public.steward = 443;

  ark.services.steward = {
    ports = [
      "api"
      "zero"
      "zeroChanges" # zero-cache takes the port after its own
    ];

    oidc.callbacks = [ "/api/auth/callback/oidc" ];

    # zero-cache's own files are a copy of the database: it makes them again.
    backup.postgres = [ "steward" ];

    nixos =
      { service, ... }:
      {
        imports = [ self.inputs.steward.nixosModules.default ];

        services.steward = {
          enable = true;
          inherit (service) port;
          baseURL = "https://${service.domain}";
          oidc = { inherit (service.oidc) issuer clientId clientSecretFile scopes; };
          apiPort = service.ports.api;
          zeroPort = service.ports.zero;
        };

        # Kanidm makes Steward's client as it starts, and Steward looks for it.
        systemd.services.steward-server = {
          after = [ "kanidm.service" ];
          wants = [ "kanidm.service" ];
        };

        # The Postgres every service here shares.
        services.postgresql.settings = {
          wal_level = "logical";
          # What it keeps for a zero-cache that is down, before letting go:
          # zero-cache then copies the database afresh.
          max_slot_wal_keep_size = "4GB";
        };

        # The clients' connections go to zero-cache, the rest to the server.
        services.nginx.virtualHosts.${service.domain}.locations."/sync/" = {
          proxyPass = "http://127.0.0.1:${toString service.ports.zero}";
          proxyWebsockets = true;
        };
      };
  };
}
