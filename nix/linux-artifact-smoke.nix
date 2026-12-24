# The shared Linux smoke, then this project's own check: the program in each of
# the three files is the wrapper that brings its own CA store. The shared
# release workflow runs this app before anything is published.
{ pkgs, system, dev-assets }:

let
  shared = dev-assets.lib.mkLinuxArtifactSmoke {
    inherit pkgs system;
    artifacts = [ "appimage" "deb" "rpm" ];
  };
in
pkgs.writeShellApplication {
  name = "linux-artifact-smoke";
  runtimeInputs = [
    pkgs.coreutils
    pkgs.findutils
    pkgs.gnugrep
    pkgs.dpkg
    pkgs.rpm
    pkgs.cpio
  ];
  text = ''
    fail() {
      echo "linux-artifact-smoke: $*" >&2
      exit 1
    }

    artifacts_dir="" version="" usage_grep="" smoke_args=""
    while [ "$#" -gt 0 ]; do
      case $1 in
        --artifacts-dir) artifacts_dir=$2; shift 2 ;;
        --artifact-version) version=$2; shift 2 ;;
        --executable-name) [ "$2" = sideband ] || fail "no such program: $2"; shift 2 ;;
        --commands) [ "$2" = tg ] || fail "no such command: $2"; shift 2 ;;
        --usage-grep) usage_grep=$2; shift 2 ;;
        --smoke-args) smoke_args=$2; shift 2 ;;
        *) fail "unknown option: $1" ;;
      esac
    done
    [ -n "$artifacts_dir" ] && [ -n "$version" ] ||
      fail "usage: --artifacts-dir DIR --artifact-version VERSION"

    artifacts_dir=$(cd "$artifacts_dir" && pwd)
    base=sideband-$version-${system}
    image=tg-$version-${system}.AppImage
    work=$(mktemp -d)
    trap 'chmod -R u+w "$work"; rm -rf "$work"' EXIT

    (cd "$artifacts_dir" && sha256sum --quiet --check --strict SHA256SUMS)
    for other in "$base.AppImage" sideband.AppImage; do
      cmp "$artifacts_dir/$image" "$artifacts_dir/$other" ||
        fail "$other is not the AppImage of tg"
    done

    # the shared smoke refuses the second names of the AppImage
    mkdir "$work/shared" "$work/appimage" "$work/deb" "$work/rpm"
    cp "$artifacts_dir/$image" "$artifacts_dir/$base".{deb,rpm} "$work/shared/"
    ${shared}/bin/linux-artifact-smoke \
      --artifacts-dir "$work/shared" --artifact-version "$version" \
      --executable-name sideband --commands tg \
      --usage-grep "$usage_grep" --smoke-args "$smoke_args"

    # wrapper ROOT STORE: under ROOT, tg is a shell wrapper of the closure in
    # STORE that sets both CA variables when they are unset, and the bundle it
    # names is in the file. Leaves the wrapper's path in $wrapped.
    wrapper() {
      local root=$1 store=$2 variable bundle
      wrapped=$(find "$root" -path '*-with-ca*/bin/tg' -type f -executable -print -quit)
      [ -n "$wrapped" ] || fail "no CA wrapper of tg in $root"
      grep -qE "^#! ?$store/.*bash" <(head -n 1 "$wrapped") ||
        fail "$wrapped is not a shell wrapper of the closure"
      for variable in SSL_CERT_FILE SYSTEM_CERTIFICATE_PATH; do
        grep -qF "$variable=\''${$variable-" "$wrapped" ||
          fail "the wrapper sets no default for $variable"
      done
      bundle=$(grep -F "SSL_CERT_FILE=\''${SSL_CERT_FILE-" "$wrapped" |
        grep -oE "$store/[^']*ca-bundle\.crt" | head -n 1)
      [ -n "$bundle" ] && [ -s "$root$bundle" ] ||
        fail "the CA bundle the wrapper names is not in the file: $bundle"
    }

    cp "$work/shared/$image" "$work/appimage/tg.AppImage"
    chmod +x "$work/appimage/tg.AppImage"
    (cd "$work/appimage" && ./tg.AppImage --appimage-extract >/dev/null)
    wrapper "$work/appimage/squashfs-root" /nix/store

    # `tg --help` works offline, with neither variable set, within ten seconds,
    # and lists the core commands
    SECONDS=0
    help=$(env -u SSL_CERT_FILE -u SYSTEM_CERTIFICATE_PATH "$wrapped" --help)
    [ "$SECONDS" -le 10 ] || fail "tg --help took $SECONDS s"
    for needle in send ask inbox daemon; do
      grep -qF -- "$needle" <<<"$help" || fail "tg --help does not list $needle"
    done

    # the installed packages run in the install test; here, what they hold
    dpkg-deb -x "$work/shared/$base.deb" "$work/deb"
    wrapper "$work/deb" /opt/sideband
    (cd "$work/rpm" && rpm2cpio "$work/shared/$base.rpm" | cpio -idm --quiet)
    wrapper "$work/rpm" /opt/sideband

    echo "linux-artifact-smoke: OK ($base)"
  '';
}
