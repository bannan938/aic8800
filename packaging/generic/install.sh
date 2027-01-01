#!/bin/sh
# Installs aic8800-pcie-combo @VER@ on any distribution that has dkms, make,
# a C compiler and the headers of the running kernel.
#   sudo ./install.sh        sudo ./uninstall.sh
PATH=/usr/sbin:/usr/bin:/sbin:/bin; export PATH
HERE="$(cd "$(dirname "$0")" && pwd)"
[ "$(id -u)" = 0 ] || { echo "Run as root (sudo)."; exit 1; }
for t in dkms make; do command -v $t >/dev/null 2>&1 || { echo "Missing: $t. Install dkms, make, a C compiler and your kernel's headers first."; exit 1; }; done
# keep a list of what is installed, for uninstall.sh
mkdir -p /usr/share/aic8800-pcie-combo
( cd "$HERE/root" && find . -type f -o -type l ) | sed 's/^\.//' > /usr/share/aic8800-pcie-combo/files.list
# everything is below /usr, so this works with and without a merged /usr
cp -a "$HERE/root/usr/." /usr/
# the driver opens its firmware below /lib/firmware
if [ ! -e /lib/firmware/aic8800_fw ]; then
	mkdir -p /lib/firmware && ln -s /usr/lib/firmware/aic8800_fw /lib/firmware/aic8800_fw
fi
/usr/share/aic8800-pcie-combo/pkg-helper.sh install @VER@
echo "Done. dkms status:"; dkms status | grep aic8800
