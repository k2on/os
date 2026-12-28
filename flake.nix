{
  description = "Koon OS";

  inputs = {
    den.url = "github:denful/den";
    nixpkgs.url = "github:nixos/nixpkgs?ref=nixos-26.05";

    nixpkgs-unstable.url = "github:nixos/nixpkgs/nixpkgs-unstable";
    # cale alone, ahead of the rest: its COSMIC needs cosmic-comp's
    # fullscreen fix (pop-os/cosmic-comp#2683, in 1.6.0+), which 26.05's
    # 1.2.0 doesn't have. Drop it when nixpkgs moves to 26.11.
    nixpkgs-26-11.url = "github:nixos/nixpkgs?ref=nixos-26.11";

    flake-parts.url = "github:hercules-ci/flake-parts";
    import-tree.url = "github:vic/import-tree";
    treefmt-nix.url = "github:numtide/treefmt-nix";
    treefmt-nix.inputs.nixpkgs.follows = "nixpkgs";
    # Files generated into the repo, each with a check that it is current
    # (modules/ark/lib/host-keys.nix). A flake-parts module, imported as a file.
    files = {
      url = "github:mightyiam/files";
      flake = false;
    };

    nixos-apple-silicon.url = "github:nix-community/nixos-apple-silicon?ref=release-2026-07-30";
    # Its main, for a Mac on 26.11 (cale): the release above builds U-Boot
    # without the DTC its build passes, which 26.11's dtc fails on
    # (nixos-apple-silicon#557). Goes with nixpkgs-26-11.
    nixos-apple-silicon-main.url = "github:nix-community/nixos-apple-silicon";

    # On 26.11 with the homes (modules/homes), ahead of the rest.
    home-manager = {
      url = "github:nix-community/home-manager?ref=release-26.11";
      inputs.nixpkgs.follows = "nixpkgs-26-11";
    };

    nixvim = {
      url = "github:nix-community/nixvim?ref=nixos-26.11";
      inputs.nixpkgs.follows = "nixpkgs-26-11";
    };

    sops-nix = {
      url = "github:mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    terranix = {
      url = "github:terranix/terranix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    zen-browser = {
      url = "github:0xc000022070/zen-browser-flake";
      # IMPORTANT: we're using "libgbm" and is only available in unstable so ensure
      # to have it up-to-date or simply don't specify the nixpkgs input
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

    firefox-addons = {
      url = "gitlab:rycee/nur-expressions?dir=pkgs/firefox-addons";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    koon-apps.url = "github:k2on/apps";

    steward.url = "github:k2on/steward";

    # AI coding agents (claude-code, opencode, ...), bumped daily upstream,
    # so they run ahead of nixpkgs-unstable. Not following our nixpkgs, so
    # its binary cache (cache.numtide.com) has what we use.
    llm-agents.url = "github:numtide/llm-agents.nix";

    comin = {
      url = "github:nlewo/comin";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  # secrets/ is the private submodule: besides sops files it carries the
  # people side of the config (secrets/ark.nix), so it is a module root too.
  # It is only there with `?submodules=1`; without it Nix sees an untracked
  # path, so only reference it once we know it was checked out.
  #
  # `root` is this repo as a path, for modules to name files from the top
  # (root + "/secrets/vars") without going through `self`, whose every use
  # makes a system depend on the whole repo.
  outputs =
    inputs:
    inputs.flake-parts.lib.mkFlake
      {
        inherit inputs;
        specialArgs.root = ./.;
      }
      (
        inputs.import-tree (
          [ ./modules ] ++ (if builtins.pathExists ./secrets/ark.nix then [ ./secrets ] else [ ])
        )
      );
}
