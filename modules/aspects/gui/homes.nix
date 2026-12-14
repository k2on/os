# People's homes on a desktop (homes/default.nix makes them): built only
# for whoever signs in, not for everyone who could.
#
# The system carries every home's recipe, unbuilt: /etc/ark/homes/<person>
# is its .drv, a few small files, which comin's evaluation already made. As
# someone signs in, ark-home (a service of theirs) builds their own,
# downloading what a cache has and building the rest, keeps it from garbage
# collection, and activates it. After a deploy it runs again for whoever is
# signed in, so their home follows main as the system does.
#
# Their home's secrets need their age key, which adam keeps
# (services/keys). The first time someone signs in to a desktop, the
# greeter passes their password, once Kanidm has accepted it, to
# ark-home-key, which asks adam for the key and leaves it in
# /run/ark-home/<person>, theirs alone; ark-home moves it into their
# home, ~/.config/sops/age/keys.txt, before activating it. Later sign-ins
# find it there and ask nothing.
{ config, ... }:
let
  homes = config.flake.homeConfigurations or { };
  keys = "https://keys.${config.ark.mainDomain}/key";
in
{
  den.aspects.gui.nixos =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      system = pkgs.stdenv.hostPlatform.system;
      # This platform's homes. The recipe alone: the .drv without its output,
      # so the system does not build or download any home.
      recipes = lib.filterAttrs (_: h: h.pkgs.stdenv.hostPlatform.system == system) homes;

      ark-home = pkgs.writeShellApplication {
        name = "ark-home";
        runtimeInputs = [
          config.nix.package
          pkgs.coreutils
          config.systemd.package
        ];
        text = ''
          recipe=/etc/ark/homes/$USER
          if [ ! -e "$recipe" ]; then
            echo "No home for $USER on this desktop."
            exit 0
          fi
          drv=$(readlink -f "$recipe")
          state=''${XDG_STATE_HOME:-$HOME/.local/state}/ark
          mkdir -p "$state"

          # Their key, if the greeter just brought it from adam.
          key=''${XDG_CONFIG_HOME:-$HOME/.config}/sops/age/keys.txt
          brought=/run/ark-home/$USER/keys.txt
          if [ ! -e "$key" ] && [ -e "$brought" ]; then
            mkdir -p "$(dirname "$key")"
            install -m 600 "$brought" "$key"
            rm -f "$brought"
            echo "Placed $USER's key from adam."
            placed=1
          fi

          if [ -e "$state/home" ] && [ "$(readlink "$state/home.drv" || true)" = "$drv" ]; then
            echo "Home is up to date."
          else
            echo "Building $USER's home: $drv"
            # $state/home is a garbage collector root for it.
            home=$(nix-store --realise "$drv" --add-root "$state/home")
            "$home/activate"
            ln -sfn "$drv" "$state/home.drv"

            # At sign-in their systemd is still starting, and home-manager
            # leaves services alone until it has ("not running"): the ones
            # this home brings (sops-nix, pimsync) would wait for the next
            # sign-in. They start now; not waiting, as this is one of them.
            systemctl --user daemon-reload
            systemctl --user start --no-block default.target
          fi

          # A key just placed opens the secrets of a home already active.
          if [ -n "''${placed:-}" ]; then
            systemctl --user restart --no-block sops-nix.service || true
          fi
        '';
      };

      # In the greeter's sign-in, as root, after Kanidm accepted the password
      # (on stdin): fetch the person's key from adam, unless they have it.
      ark-home-key = pkgs.writeShellApplication {
        name = "ark-home-key";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.curl
          pkgs.getent
          pkgs.jq
        ];
        text = ''
          user=$PAM_USER
          [ -e "/etc/ark/homes/$user" ] || exit 0
          IFS=: read -r _ _ _ gid _ home _ < <(getent passwd "$user") || exit 0
          [ -e "$home/.config/sops/age/keys.txt" ] && exit 0
          drop=/run/ark-home/$user
          [ -e "$drop/keys.txt" ] && exit 0

          IFS= read -r -d "" password || true
          # In the environment, not the command line, where anyone could see it.
          key=$(
            USER_NAME=$user PASSWORD=$password jq -n '{user: env.USER_NAME, password: env.PASSWORD}' \
              | curl --silent --fail --max-time 10 --json @- ${keys} \
              | jq --exit-status --raw-output .key
          ) || { echo "ark-home-key: no key for $user from adam" >&2; exit 0; }

          install -d -m 700 -o "$user" -g "$gid" "$drop"
          (umask 077 && printf '%s\n' "$key" > "$drop/keys.txt.new")
          chown "$user:$gid" "$drop/keys.txt.new"
          mv "$drop/keys.txt.new" "$drop/keys.txt"
        '';
      };
    in
    {
      environment.etc = lib.mapAttrs' (
        _: h:
        lib.nameValuePair "ark/homes/${h.config.home.username}" {
          source = builtins.unsafeDiscardOutputDependency h.activationPackage.drvPath;
        }
      ) recipes;

      environment.systemPackages = [ ark-home ];

      systemd.tmpfiles.rules = [ "d /run/ark-home 0755 root root -" ];

      # The greeter's sign-in: Kanidm, then on success ark-home-key with the
      # same password, then in. Kanidm is otherwise `sufficient`, which would
      # end it there; on anything but success it skips the two after it, to
      # pam_deny, as before. Local accounts pass at pam_unix, earlier.
      # Since 26.11 greetd's own stack is only a substack of `login`; it
      # gets its default rules back (kanidm's among them) to add to, and
      # what `login` gave its sessions: without pam_systemd the greeter has
      # no XDG_RUNTIME_DIR and cosmic-comp won't start.
      security.pam.services.greetd = {
        startSession = true;
        setLoginUid = true;
        updateWtmp = true;
        enableGnomeKeyring = true;
      };
      security.pam.services.greetd.useDefaultRules = lib.mkForce true;
      security.pam.services.greetd.rules.account.login.enable = false;
      security.pam.services.greetd.rules.password.login.enable = false;
      security.pam.services.greetd.rules.session.login.enable = false;
      security.pam.services.greetd.rules.auth = {
        login.enable = false;
        kanidm.control = lib.mkForce "[success=ok default=2]";
        ark-home-key = {
          order = config.security.pam.services.greetd.rules.auth.kanidm.order + 50;
          control = "optional";
          modulePath = "${config.security.pam.package}/lib/security/pam_exec.so";
          args = [
            "expose_authtok"
            "quiet"
            (lib.getExe ark-home-key)
          ];
        };
        ark-home-in = {
          order = config.security.pam.services.greetd.rules.auth.kanidm.order + 100;
          control = "sufficient";
          modulePath = "${config.security.pam.package}/lib/security/pam_permit.so";
        };
      };

      systemd.user.services.ark-home = {
        description = "Build and activate this person's home";
        wantedBy = [ "default.target" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = lib.getExe ark-home;
          # A first build, with nothing cached, takes a while.
          TimeoutStartSec = "30min";
        };
      };

      # After a deploy, NixOS runs these for everyone signed in: a new home of
      # theirs is built and activated then. At sign-in it runs once ark-home
      # has, and finds the home up to date.
      system.userActivationScripts.ark-home = ''
        if [ -e "/etc/ark/homes/$USER" ]; then
          ${config.systemd.package}/bin/systemctl --user restart --no-block ark-home.service
        fi
      '';
      systemd.user.services.nixos-activation.after = [ "ark-home.service" ];
    };
}
