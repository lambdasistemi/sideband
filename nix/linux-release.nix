# The AppImage, the DEB and the RPM of sideband, from the shared packaging: the
# DEB and the RPM install the whole closure under /opt/sideband, writable by
# root alone, and put `tg` in /usr/bin.
{ pkgs
, system
, packageVersion
, artifactVersion ? packageVersion
, package
, bundlers
, dev-assets
}:

# Wrap the executable so it carries a CA store inside its own closure.
#
# The Haskell `tls`/`x509-system` reads the host's `/etc/ssl/certs`
# directly. On NixOS that directory only contains `ca-bundle.crt`
# (no per-CA `.pem` files), so an AppImage run there sees an empty
# trust store and every request fails with `UnknownCa`. Exporting
# `SSL_CERT_FILE` / `SYSTEM_CERTIFICATE_PATH` from the dev shell
# already fixes the source build; the wrapper brings the same defaults
# to every release artifact.
#
# `--set-default` means an operator who already has a working
# `SSL_CERT_FILE` exported keeps it; the wrapper only fills in the
# fallback when the env is unset.
let
  packageWithCa = pkgs.symlinkJoin {
    name = "sideband-${packageVersion}-with-ca";
    # the executable is `tg`, not `sideband`
    meta.mainProgram = "tg";
    paths = [ package ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      for prog in $out/bin/*; do
        if [ -L "$prog" ]; then
          target=$(readlink -f "$prog")
          rm "$prog"
          makeWrapper "$target" "$prog" \
            --set-default SSL_CERT_FILE \
              ${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt \
            --set-default SYSTEM_CERTIFICATE_PATH \
              ${pkgs.cacert}/etc/ssl/certs
        fi
      done
    '';
  };

  # the product is called sideband and its one command tg, so the shared
  # packaging names the AppImage after the command
  bundle = dev-assets.lib.mkLinuxBundle {
    inherit pkgs system bundlers artifactVersion;
    executableName = "sideband";
    commands = [ "tg" ];
    version = packageVersion;
    package = packageWithCa;
  };
  base = "sideband-${artifactVersion}-${system}";
  image = "tg-${artifactVersion}-${system}.AppImage";
in
pkgs.runCommand
  "${base}-artifacts"
  {
    nativeBuildInputs = [ pkgs.coreutils ];
    passthru = { inherit packageWithCa; };
  } ''
  mkdir -p "$out"

  cp ${bundle}/${base}.{deb,rpm} "$out/"
  cp ${bundle}/${image} "$out/"
  # the AppImage under the names releases have always had
  cp "$out/${image}" "$out/${base}.AppImage"
  cp "$out/${image}" "$out/sideband.AppImage"

  (cd "$out" && sha256sum * > SHA256SUMS)
''
