# Arch and CachyOS (x86-64)

Build in a clean, unprivileged Arch environment with base-devel, jq and makepkg.
Pass the digest from the trusted Linux release build, not one computed from an
unverified download. Nothing is installed and makepkg does not fetch dependencies.

```sh
tool/package_arch.sh VERSION /path/to/LieNetwork.AppImage EXPECTED_SHA256 ./dist
```

The version and core checksum must match the extracted release. Do not strip or
rewrite the Core: its SHA-256 is compiled into the Helper. For publication use a
clean builder, include the package in the authenticated release checksums and
sign it with the project's release key when available. A digest is not a signature.

The package installs the app under /usr/lib/lienetwork, a /usr/bin/lienetwork
launcher, and a desktop entry. It does not own /opt/LieNetwork, change a systemd
unit, request privileges, or touch routes during package installation. The app
can subsequently request ordinary system authorization to repair its paired
Helper. Start the new menu entry or /usr/bin/lienetwork, not the legacy lienet
wrapper, which may still select the old AppImage. Fully exit the old client only
when ready to switch. Desktop settings and profiles are not packaged.
