#!/bin/bash
# Installs aic8800-pcie-combo through DKMS: Wi-Fi + Bluetooth for AIC8800D80
# PCIe cards, and the Wi-Fi + Bluetooth drivers for AIC8800 USB dongles. If Wi-Fi was connected before and does not come back with
# the new driver, the previous driver is put back.
#
# Usage: sudo ./install.sh [--no-reload] [--country XX]
#   --no-reload   install only; the new modules are used after a reboot
#   --country XX  regulatory country (two letters, e.g. NO); kept by later installs
set -u
export PATH=/usr/sbin:/usr/bin:/sbin:/bin

PKG=aic8800-pcie-combo
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
ROOT="$(dirname "$HERE")"
VER="$(sed -n 's/^PACKAGE_VERSION="\(.*\)"/\1/p' "$HERE/dkms.conf")"
SRC=/usr/src/$PKG-$VER
KVER="$(uname -r)"
OLD_PKG=aic8800-pcie-dkms
BACKUP=/var/backups/$PKG
LOG=/var/log/$PKG-install.log
FWROOT=/lib/firmware/aic8800_fw
OLD_USB_PKG=aic8800-usb-dkms
RELOAD=1
COUNTRY=""
while [ $# -gt 0 ]; do
	case "$1" in
		--no-reload) RELOAD=0 ;;
		--country) COUNTRY="$(printf '%s' "${2:-}" | tr a-z A-Z)"; [ $# -gt 1 ] && shift ;;
		--country=*) COUNTRY="$(printf '%s' "${1#--country=}" | tr a-z A-Z)" ;;
	esac
	shift
done
case "$COUNTRY" in ''|[A-Z][A-Z]) ;; *) echo "install.sh: --country takes a two-letter code (NO, DE, US, ...)" >&2; exit 1 ;; esac

[ "$(id -u)" = 0 ] || { echo "Run as root (sudo)."; exit 1; }
for t in dkms patch make; do
	command -v $t >/dev/null || { echo "Missing tool: $t"; exit 1; }
done
[ -d "/lib/modules/$KVER/build" ] || { echo "Kernel headers for $KVER are not installed."; exit 1; }
if command -v dpkg >/dev/null && ! dpkg -s linux-headers-amd64 >/dev/null 2>&1 && [ "$(dpkg --print-architecture 2>/dev/null)" = amd64 ]; then
	echo "Note: the metapackage linux-headers-amd64 is not installed. Without it a kernel"
	echo "      update arrives without headers and DKMS cannot rebuild this driver for it."
fi
exec > >(tee -a "$LOG") 2>&1
chmod 644 "$LOG"
echo "=== $(date) install $PKG $VER on $KVER ==="

# The previous Wi-Fi-only package, for rollback. Set AIC8800_OLD_DEB to
# point at it, or leave the .deb next to (or above) this repository.
OLD_DEB="${AIC8800_OLD_DEB:-$(ls "$ROOT"/../${OLD_PKG}_*.deb "$ROOT"/${OLD_PKG}_*.deb /var/cache/apt/archives/${OLD_PKG}_*.deb 2>/dev/null | sort -V | tail -1)}"
PREV_VERS="$(ls /var/lib/dkms/$PKG 2>/dev/null | grep -vx "$VER" | grep -v '^kernel-')"

wifi_connected() { nmcli -t -f TYPE,STATE dev 2>/dev/null | grep -q '^wifi:connected$'; }
wifi_present() { ls -d /sys/class/net/*/wireless >/dev/null 2>&1; }
HAD_OLD_PKG=0
WAS_CONNECTED=0; wifi_connected && WAS_CONNECTED=1
wait_wifi() {
	local i
	for i in $(seq 1 "$1"); do
		if [ "$WAS_CONNECTED" = 1 ]; then wifi_connected && return 0
		else wifi_present && return 0; fi
		sleep 1
	done
	return 1
}
reload_modules() {
	rmmod aic_btusb 2>/dev/null
	# The module is called aic8800D80_fdrv internally, whatever the file name.
	rmmod aic8800D80_fdrv 2>/dev/null
	sleep 2
	# aic_btusb first: the Bluetooth function only appears once the Wi-Fi
	# driver has started the firmware, and it should find aic_btusb waiting.
	modprobe aic_btusb 2>/dev/null
	modprobe aic8800D80_fdrv_pcie || return 1
	sleep 3
	"$HERE/bt-claim.sh" 2>/dev/null
	return 0
}
rollback() {
	echo "!!! Rolling back: $1"
	dkms remove "$PKG/$VER" --all 2>/dev/null
	rm -rf "$SRC"
	local v restored=0
	for v in $PREV_VERS; do
		dkms add "$PKG/$v" 2>/dev/null
		dkms install "$PKG/$v" -k "$KVER" --force && restored=1 && break
	done
	if [ "$restored" = 0 ]; then
		rm -f /etc/modprobe.d/$PKG.conf /etc/udev/rules.d/70-$PKG.rules
		if [ "$HAD_OLD_PKG" = 1 ] && [ -n "$OLD_DEB" ] && [ -f "$OLD_DEB" ]; then
			dpkg -i "$OLD_DEB"
		elif [ "$HAD_OLD_PKG" = 1 ]; then
			echo "The old $OLD_PKG .deb was not found - reinstall it manually."
		fi
	fi
	depmod -a
	reload_modules
	wait_wifi 60 && echo "Previous driver restored, Wi-Fi is back." \
		|| echo "Wi-Fi is still down - reboot the machine."
	exit 1
}

# 1. Sources + build. Nothing else is touched until this has succeeded.
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
"$HERE/prepare.sh" "$STAGE" || { echo "Preparing the sources failed - nothing was changed."; exit 1; }
if [ -d "/var/lib/dkms/$PKG/$VER" ]; then
	dkms remove "$PKG/$VER" --all
fi
rm -rf "$SRC"
mkdir -p "$SRC"
cp -r "$STAGE/PCIE" "$STAGE/USB" "$STAGE/aic_btusb" "$STAGE/dkms.conf" "$SRC/"
dkms add "$PKG/$VER" || { echo "dkms add failed"; exit 1; }
if ! dkms build "$PKG/$VER" -k "$KVER"; then
	echo "Build failed - see /var/lib/dkms/$PKG/$VER/build/make.log"
	cp "/var/lib/dkms/$PKG/$VER/build/make.log" "$LOG.make" 2>/dev/null
	dkms remove "$PKG/$VER" --all 2>/dev/null
	rm -rf "$SRC"
	exit 1
fi

# 2. Firmware (shipped in this repository; files that are already installed
#    are kept).
mkdir -p "$FWROOT/PCIE" "$FWROOT/USB"
cp -rn "$ROOT/src/PCIE/driver_fw/fw/." "$FWROOT/PCIE/"
cp -rn "$ROOT/src/USB/driver_fw/fw/." "$FWROOT/USB/"

# 3. Move older pieces out of the way.
mkdir -p "$BACKUP"
OLD_BT="/lib/modules/$KVER/kernel/drivers/net/wireless/aic8800/aic_btusb.ko"
[ -f "$OLD_BT" ] && mv "$OLD_BT" "$BACKUP/aic_btusb.ko.manual-$KVER"
if command -v dpkg >/dev/null && dpkg -s "$OLD_PKG" >/dev/null 2>&1; then
	HAD_OLD_PKG=1
	[ -n "$OLD_DEB" ] || echo "Note: no $OLD_PKG .deb found, automatic rollback to it is not possible."
	dpkg -r "$OLD_PKG" || rollback "could not remove $OLD_PKG"
fi
# Radxa's USB package installs the same module files.
if command -v dpkg >/dev/null && dpkg -s "$OLD_USB_PKG" >/dev/null 2>&1; then
	echo "Removing $OLD_USB_PKG (its modules are part of this package)"
	dpkg -r "$OLD_USB_PKG" || rollback "could not remove $OLD_USB_PKG"
fi

# Older versions of this package: unregister them now (their sources stay
# in /usr/src until the new driver has proven itself).
for v in $PREV_VERS; do
	dkms remove "$PKG/$v" --all 2>/dev/null
done

# 4. Install the new modules.
dkms install "$PKG/$VER" -k "$KVER" --force || rollback "dkms install failed"
depmod -a

# Other installed kernels that have headers (e.g. the previous one, kept as
# a fallback in the boot menu) get the modules too. Best effort.
for kdir in /lib/modules/*/build; do
	[ -e "$kdir/Makefile" ] || continue
	k="$(basename "$(dirname "$kdir")")"
	[ "$k" = "$KVER" ] && continue
	echo "Also building for kernel $k"
	dkms install "$PKG/$VER" -k "$k" --force >/dev/null 2>&1 || echo "  (skipped: build for $k failed)"
done

# 5. Configuration.
# The regulatory country set by an earlier install stays unless a new one is given.
[ -n "$COUNTRY" ] || COUNTRY="$(sed -n 's/^options cfg80211 ieee80211_regdom=\([A-Z][A-Z]\)$/\1/p' /etc/modprobe.d/$PKG.conf 2>/dev/null | head -1)"
cat > /etc/modprobe.d/$PKG.conf <<'EOC'
# Let aic_btusb claim a69c:8d85 before the generic btusb driver does.
softdep btusb pre: aic_btusb
EOC
if [ -n "$COUNTRY" ]; then
	cat >> /etc/modprobe.d/$PKG.conf <<EOC
# Regulatory domain (install.sh --country). The Wi-Fi driver follows it.
options cfg80211 ieee80211_regdom=$COUNTRY
EOC
	command -v iw >/dev/null && iw reg set "$COUNTRY" 2>/dev/null || true
	echo "Regulatory country: $COUNTRY"
else
	echo "No regulatory country set: the card uses the world domain (passive scan on 5 GHz) until one is known. Set one with: install.sh --country XX"
fi
cat > /etc/udev/rules.d/70-$PKG.rules <<'EOC'
# AIC8800D80 PCIe combo card: keep the Bluetooth USB function awake.
ACTION=="add|bind", SUBSYSTEM=="usb", ATTR{idVendor}=="a69c", ATTR{idProduct}=="8d85", TEST=="power/control", ATTR{power/control}="on"

# The generic btusb driver matches the card's Bluetooth function as well, and
# whichever of the two drivers was registered first gets it. With btusb the
# controller comes up, but SCO audio (HFP) does not work. If btusb won, hand
# the interface over to aic_btusb.
ACTION=="bind", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_interface", DRIVER=="btusb", ATTRS{idVendor}=="a69c", ATTRS{idProduct}=="8d85", ATTR{bInterfaceNumber}=="00", RUN+="/bin/sh -c '/sbin/modprobe aic_btusb; echo %k > /sys/bus/usb/drivers/btusb/unbind; echo %k > /sys/bus/usb/drivers/aic_btusb/bind'"

# AIC8800 USB dongles first show up as a small USB disk holding the Windows
# driver. Ejecting that disk makes them come back as the network device.
ACTION=="add", KERNEL=="sd*", ATTRS{idVendor}=="a69c", ATTRS{idProduct}=="572[0-9a-f]", RUN+="/usr/bin/eject /dev/%k"
EOC
[ -x /usr/bin/eject ] || echo "Note: /usr/bin/eject is missing; USB dongles that start in disk mode will not switch (install 'eject')."
udevadm control --reload 2>/dev/null
mkdir -p /etc/modules-load.d
printf 'aic_btusb\naic8800D80_fdrv_pcie\n' > /etc/modules-load.d/$PKG.conf

# 6. Reload and check Wi-Fi.
if [ "$RELOAD" = 1 ]; then
	echo "Reloading the driver - Wi-Fi drops for a moment..."
	reload_modules || rollback "the new Wi-Fi module did not load"
	wait_wifi 90 || rollback "Wi-Fi did not come back within 90 s"
	echo "Wi-Fi is up with the new driver."
	sleep 5
fi

# 7. Drop older versions of this package.
for v in $PREV_VERS; do
	rm -rf "/usr/src/$PKG-$v"
done

echo "--- status ---"
dkms status
lsusb -d a69c: 2>/dev/null
echo "bluetooth: $(ls /sys/class/bluetooth 2>/dev/null | tr '\n' ' ')"
echo "=== done. A full power cycle gives the Bluetooth controller a clean start. ==="
