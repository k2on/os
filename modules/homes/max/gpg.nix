# gpg (pass's store is encrypted with it), and its agent asking for the
# passphrase in a Qt window. Not his ssh agent: that is the desktop's
# (GNOME Keyring's, which COSMIC starts).
{ ... }:
{
  den.aspects.max.homeManager =
    { pkgs, ... }:
    {
      programs.gpg.enable = true;
      services.gpg-agent = {
        enable = true;
        pinentry.package = pkgs.pinentry-qt;
      };
    };
}
