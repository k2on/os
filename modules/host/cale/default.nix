# cale: a MacBook (Apple silicon), a desktop for whoever in the family
# signs in (`just rebuild` builds .#cale). Everything it has comes from its
# aspects; what is anyone's own is in their home (homes/<person>).
{
  inputs,
  den,
  ...
}:
let
  # This folder's name: the host's, its flake output's and its hostname.
  name = baseNameOf ./.;
in
{
  den.hosts.aarch64-linux.${name} = {
    # Ahead on 26.11 for COSMIC's Chromium fullscreen fix (see flake.nix).
    instantiate = inputs.nixpkgs-26-11.lib.nixosSystem;
    color = "#f9e2af"; # yellow
    # A laptop: closed is not down.
    alwaysOn = false;
  };

  den.aspects.${name} = {
    includes = with den.aspects; [
      (asahi._.firmware ./firmware)
      gui
    ];

    nixos = {
      imports = [
        ./_hardware-configuration.nix
      ];

      # Builds for x86_64-linux too (ark's hosts), under emulation.
      boot.binfmt.emulatedSystems = [ "x86_64-linux" ];

      # The kanidm client matches adam's server, 1.10, which 26.11 marks
      # insecure (end-of-life); goes when the server is bumped
      # (host/adam/kanidm.nix).
      nixpkgs.config.permittedInsecurePackages = [ "kanidm-1.10.5" ];

      system.stateVersion = "25.05";
    };
  };
}
