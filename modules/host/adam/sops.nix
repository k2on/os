{ root, ... }:
{
  flake.nixosModules.koonArkSops =
    { config, ... }:
    {

      sops = {
        # The file alone, not the repo (see lib/secrets.nix).
        defaultSopsFile = builtins.path {
          path = root + "/secrets/koon/ark/default.yaml";
          name = "adam-default.yaml";
        };

        validateSopsFiles = false;

        secrets = {
          "restic-password" = { };

          "cloudflare-api-key" = { };

          "waka-password-salt" = {
            owner = config.users.users.wakapi.name;
          };
        };
      };
    };
}
