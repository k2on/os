# `label`: prints text on the Poooli L2 label printer over Bluetooth, without
# its app (./label.py). `echo hi | label`, or `label --preview` for a
# label.png instead. LABEL_PRINTER overrides the printer's address.
{ ... }:
{
  den.aspects.gui.nixos =
    { pkgs, ... }:
    let
      python = pkgs.python3.withPackages (p: [
        p.pillow
        p.python-lzo
      ]);
      label = pkgs.writeShellApplication {
        name = "label";
        text = ''exec ${python}/bin/python ${./label.py} "$@"'';
      };
    in
    {
      environment.systemPackages = [ label ];
    };
}
