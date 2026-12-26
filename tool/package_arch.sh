#!/usr/bin/env bash
set -euo pipefail

if (( $# != 4 || EUID == 0 )); then
  printf 'Usage (unprivileged): %s VERSION VERIFIED_APPIMAGE EXPECTED_SHA256 OUTPUT_DIRECTORY\n' "$0" >&2
  exit 2
fi
version=$1
image=$(realpath -e -- "$2")
digest=$3
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && $digest =~ ^[a-f0-9]{64}$ ]] || exit 2
mkdir -p -- "$4"
output=$(realpath -e -- "$4")
template=$(dirname -- "$(realpath -- "$0")")/../linux/packaging/arch/PKGBUILD.in
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"
install -m700 -- "$image" LieNetwork.AppImage
printf '%s  LieNetwork.AppImage\n' "$digest" | sha256sum --check
sed -e "s/@VERSION@/$version/g" -e "s/@SHA256@/$digest/g" "$template" > PKGBUILD
# Keep the caller's makepkg hooks, output paths and identity out of release artifacts.
mkdir -p home
export HOME=$work/home XDG_CONFIG_HOME=$work/home/config PKGDEST=$work BUILDDIR=$work
export PACKAGER='LieNetwork maintainers <noreply@github.com>'
makepkg --noconfirm --nodeps --nosign --config /etc/makepkg.conf
pkg="$work/lienetwork-$version-1-x86_64.pkg.tar.zst"
test -f "$pkg"
dest="$output/${pkg##*/}"
[[ ! -e $dest ]] || { printf 'Output already exists: %s\n' "$dest" >&2; exit 1; }
install -m644 -- "$pkg" "$dest"
sha256sum "$dest"
