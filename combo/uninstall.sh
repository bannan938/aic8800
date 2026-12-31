#!/bin/bash
# Removes aic8800-pcie-combo. If a Radxa aic8800-pcie-dkms .deb is given
# (or found next to this repository) the Wi-Fi-only driver is put back.
# Usage: sudo ./uninstall.sh [path/to/aic8800-pcie-dkms_*.deb]
set -u
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
PKG=aic8800-pcie-combo
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
ROOT="$(dirname "$HERE")"
OLD_DEB="${1:-$(ls "$ROOT"/../aic8800-pcie-dkms_*.deb "$ROOT"/aic8800-pcie-dkms_*.deb 2>/dev/null | sort -V | tail -1)}"

[ "$(id -u)" = 0 ] || { echo "Run as root (sudo)."; exit 1; }

for v in $(ls /var/lib/dkms/$PKG 2>/dev/null | grep -v '^kernel-'); do
	dkms remove "$PKG/$v" --all
	rm -rf "/usr/src/$PKG-$v"
done
rm -f /etc/modprobe.d/$PKG.conf /etc/udev/rules.d/70-$PKG.rules /etc/modules-load.d/$PKG.conf
if [ -n "$OLD_DEB" ] && [ -f "$OLD_DEB" ]; then
	dpkg -i "$OLD_DEB"
else
	echo "No aic8800-pcie-dkms .deb found - no Wi-Fi driver is installed now."
fi
depmod -a
echo "Done. Reboot the machine."
