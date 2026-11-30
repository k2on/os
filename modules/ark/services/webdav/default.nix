# RustiCal, calendars and contacts (CalDAV, CardDAV), on the tailnet:
# Radicale's successor (services/radicale), for WebDAV-Push — DAVx⁵ hears of
# a change through UnifiedPush at once, rather than at its next poll.
#
# Everyone in ark.persons signs in to the web frontend with Kanidm; there
# are no passwords. CalDAV and CardDAV clients don't do OIDC, so they sign
# in with an app token: DAVx⁵ makes one by itself (it signs in through the
# browser, the Nextcloud login flow RustiCal speaks). Everyone also has one
# made here, webdav_token_<name> (`ark secrets` makes it), app token
# "ark-devices": what the Apple devices ark manages are given
# (services/devices/apple). RustiCal only generates tokens itself, so it is
# patched (app-token-stdin.patch) to take one on stdin.
#
# Every group in ark.groups is a RustiCal group principal, and its members
# are members of it: they read and write its calendars and address books
# under their own login, and DAVx⁵ and Thunderbird find them among their
# own. Apple's clients only see their own, so an Apple device has an
# account per group as well, signing in as <name>$<group> with the
# person's token (RustiCal's acting as a group one is a member of).
#
# RustiCal keeps principals, memberships and tokens in its database, not in
# its config, so webdav-principals writes them there from ark.persons,
# ark.groups and the tokens each time it starts. Someone taken out of a
# group loses it; someone taken out of ark.persons, or a group taken out of
# ark.groups, is left as it was, with their calendars: removing a principal
# is by hand (`rustical principals remove <id>`).
{ lib, config, ... }:
let
  ark = config.ark;
  tokenSecret = name: "webdav_token_${name}";
in
{
  ark.services.webdav = {
    oidc = {
      callbacks = [ "/frontend/login/oidc/callback" ];
      displayName = "Calendars";
      # Everyone, as with Radicale.
      groups.users = lib.attrNames ark.persons;
    };

    secrets = lib.genAttrs' (lib.attrNames ark.persons) (
      name:
      lib.nameValuePair (tokenSecret name) {
        generate = true;
        restartUnits = [ "rustical.service" ];
      }
    );

    # The one database: calendars, contacts, principals, tokens. Stopped
    # for the copy, so it is one moment. DynamicUser keeps it under
    # /var/lib/private (/var/lib/rustical is a link there).
    backup = {
      paths = [ "/var/lib/private/rustical" ];
      stop = [ "rustical.service" ];
    };

    nixos =
      {
        service,
        config,
        pkgs,
        ...
      }:
      let
        cfg = config.services.rustical;
        rustical = lib.getExe cfg.package;

        person = p: person: ''
          ${rustical} principals create ${lib.escapeShellArg p} \
            --name ${lib.escapeShellArg person.displayName} --overwrite
          # Its token, afresh: the one before it (by name) out first.
          ${rustical} principals app-token list ${lib.escapeShellArg p} \
            | awk -F ' - ' '$2 == "ark-devices" { print $1 }' \
            | while read -r id; do
                ${rustical} principals app-token remove ${lib.escapeShellArg p} "$id"
              done
          ${rustical} principals app-token create ${lib.escapeShellArg p} \
            --name ark-devices --stdin <"$CREDENTIALS_DIRECTORY/token-${p}" >/dev/null
        '';
        group =
          g: members:
          ''
            ${rustical} principals create ${lib.escapeShellArg g} \
              --principal-type group --name ${lib.escapeShellArg (lib.toSentenceCase g)} --overwrite
          ''
          + lib.concatMapStrings (
            p:
            "${rustical} principals membership ${
              if lib.elem p members then "assign" else "remove"
            } ${lib.escapeShellArg p} --to ${lib.escapeShellArg g}\n"
          ) (lib.attrNames ark.persons);

        principals = pkgs.writeShellScript "webdav-principals" ''
          set -euo pipefail
          PATH=${lib.makeBinPath [ pkgs.gawk ]}:$PATH
          ${lib.concatStrings (lib.mapAttrsToList person ark.persons)}
          ${lib.concatStrings (lib.mapAttrsToList group ark.groups)}
        '';
      in
      {
        sops.templates."rustical.env" = {
          content = ''
            RUSTICAL_OIDC__CLIENT_SECRET=${service.oidc.clientSecret}
          '';
          restartUnits = [ "rustical.service" ];
        };

        services.rustical = {
          enable = true;
          package = pkgs.rustical.overrideAttrs (old: {
            patches = (old.patches or [ ]) ++ [ ./app-token-stdin.patch ];
          });
          environmentFiles = [ config.sops.templates."rustical.env".path ];
          settings = {
            # On v4 loopback, where nginx proxies (host/adam/nginx.nix).
            http = {
              bind = "127.0.0.1:${toString service.port}";
              # A whole calendar or address book imported at once (the
              # frontend's import is one request); 4 MB by default.
              payload_limit_mb = 64;
            };
            frontend.allow_password_login = false;
            oidc = {
              name = ark.oidc.name;
              inherit (service.oidc) issuer scopes;
              client_id = service.oidc.clientId;
              # Principals are made above; a sign-in only finds one.
              allow_sign_up = false;
              require_group = service.oidc.groups.users.claim;
              # The short name (preferShortUsername), which is the principal's.
              claim_userid = "preferred_username";
            };
          };
        };

        # As the service's own (dynamic) user, against its own database,
        # before it opens it. The CLI reads /etc/rustical/config.toml; the
        # tokens come as credentials, which that user can read.
        systemd.services.rustical.serviceConfig = {
          ExecStartPre = [ "${principals}" ];
          LoadCredential = lib.mapAttrsToList (
            p: _: "token-${p}:${config.sops.secrets.${tokenSecret p}.path}"
          ) ark.persons;
        };
      };
  };
}
