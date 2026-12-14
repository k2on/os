# Trust: certificate authorities no host should accept. Every NixOS host
# has it.
{ den, ... }:
{
  den.schema.host.includes = [ den.aspects.security ];

  den.aspects.security = {
    nixos =
      { lib, pkgs, ... }:
      {
        security.pki.caCertificateBlacklist = [
          "Comodo AAA Services root"
        ]
        # Gone from NSS's own bundle by 3.131 (26.11), whose build fails on
        # blocking a certificate it doesn't have. Goes once every host is past it.
        ++ lib.optional (lib.versionOlder pkgs.cacert.version "3.131") "emSign ECC Root CA - G3";
      };
  };
}
