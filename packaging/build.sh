#!/bin/bash
# Builds the release packages of aic8800-pcie-combo (DKMS sources, firmware
# and configuration; the modules are compiled on the target machine).
#
#   packaging/build.sh tree    <dir> [firmware-prefix]   payload tree only
#   packaging/build.sh deb     <outdir>    .deb        (needs dpkg-deb)
#   packaging/build.sh rpm     <outdir>    .rpm        (needs rpmbuild; run it on
#                                          the distribution the rpm is for)
#   packaging/build.sh generic <outdir>    .tar.gz with install.sh for any
#                                          distribution that has dkms
# No root needed.
set -eu
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
ROOT="$(dirname "$HERE")"
PKG=aic8800-pcie-combo
VER="$(sed -n 's/^PACKAGE_VERSION="\(.*\)"/\1/p' "$ROOT/combo/dkms.conf")"
REL="${AIC8800_PKG_RELEASE:-1}"

# tree <dir> <firmware-prefix>: everything a package installs, below <dir>
tree() {
	local d="$1" fw="${2:-/usr/lib/firmware}" stage
	stage="$(mktemp -d)"
	"$ROOT/combo/prepare.sh" "$stage" >/dev/null
	mkdir -p "$d/usr/src/$PKG-$VER" "$d$fw/aic8800_fw/PCIE" "$d$fw/aic8800_fw/USB" \
		"$d/usr/lib/modprobe.d" "$d/usr/lib/udev/rules.d" "$d/usr/lib/modules-load.d" \
		"$d/usr/share/$PKG" "$d/usr/share/doc/$PKG"
	cp -r "$stage/PCIE" "$stage/USB" "$stage/aic_btusb" "$stage/dkms.conf" "$d/usr/src/$PKG-$VER/"
	rm -rf "$stage"
	cp -r "$ROOT/src/PCIE/driver_fw/fw/." "$d$fw/aic8800_fw/PCIE/"
	cp -r "$ROOT/src/USB/driver_fw/fw/." "$d$fw/aic8800_fw/USB/"
	cp "$HERE/files/modprobe.conf" "$d/usr/lib/modprobe.d/$PKG.conf"
	cp "$HERE/files/udev.rules" "$d/usr/lib/udev/rules.d/70-$PKG.rules"
	cp "$HERE/files/modules-load.conf" "$d/usr/lib/modules-load.d/$PKG.conf"
	cp "$HERE/pkg-helper.sh" "$ROOT/combo/diag.sh" "$ROOT/combo/reload.sh" "$ROOT/combo/bt-claim.sh" "$ROOT/combo/secureboot-setup.sh" "$d/usr/share/$PKG/"
	cp -r "$ROOT/combo/pm-debug" "$d/usr/share/$PKG/"
	chmod 755 "$d/usr/share/$PKG/"*.sh "$d/usr/share/$PKG/pm-debug/pm-debug.sh"
	cp "$ROOT/README.md" "$ROOT/LICENSE" "$d/usr/share/doc/$PKG/"
	find "$d" -type d -exec chmod 755 {} +
	find "$d" -type f ! -perm -100 -exec chmod 644 {} +
}

case "${1:-}" in
tree)
	tree "$2" "${3:-/usr/lib/firmware}" ;;
deb)
	out="$(mkdir -p "$2" && cd "$2" && pwd)"; w="$(mktemp -d)"; trap 'rm -rf "$w"' EXIT
	tree "$w/pkg" /usr/lib/firmware
	mkdir -p "$w/pkg/DEBIAN"
	sed -e "s/@VER@/$VER/g" -e "s/@REL@/$REL/g" -e "s/@SIZE@/$(du -sk "$w/pkg" | cut -f1)/" "$HERE/deb/control" > "$w/pkg/DEBIAN/control"
	for s in postinst prerm; do sed "s/@VER@/$VER/g" "$HERE/deb/$s" > "$w/pkg/DEBIAN/$s"; chmod 755 "$w/pkg/DEBIAN/$s"; done
	dpkg-deb --root-owner-group --build "$w/pkg" "$out/${PKG}-dkms_${VER}-${REL}_all.deb" ;;
rpm)
	out="$(mkdir -p "$2" && cd "$2" && pwd)"; w="$(mktemp -d)"; trap 'rm -rf "$w"' EXIT
	mkdir -p "$w/SOURCES" "$w/src/$PKG-$VER"
	tree "$w/src/$PKG-$VER" /usr/lib/firmware
	tar -C "$w/src" -czf "$w/SOURCES/$PKG-$VER.tar.gz" "$PKG-$VER"
	rpmbuild -bb --define "_topdir $w" --define "pkgver $VER" --define "pkgrel $REL" "$HERE/rpm/$PKG-dkms.spec"
	find "$w/RPMS" -name '*.rpm' -exec cp {} "$out/" \; ;;
generic)
	out="$(mkdir -p "$2" && cd "$2" && pwd)"; w="$(mktemp -d)"; trap 'rm -rf "$w"' EXIT
	n="$PKG-dkms-$VER"
	mkdir -p "$w/$n"
	tree "$w/$n/root" /usr/lib/firmware
	sed "s/@VER@/$VER/g" "$HERE/generic/install.sh" > "$w/$n/install.sh"
	sed "s/@VER@/$VER/g" "$HERE/generic/uninstall.sh" > "$w/$n/uninstall.sh"
	chmod 755 "$w/$n/install.sh" "$w/$n/uninstall.sh"
	cp "$ROOT/README.md" "$ROOT/LICENSE" "$w/$n/"
	tar -C "$w" --owner=0 --group=0 -czf "$out/$n.tar.gz" "$n" ;;
*)
	sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
