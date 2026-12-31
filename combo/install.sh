#!/bin/bash
# Installs aic8800-pcie-combo (Wi-Fi + Bluetooth for AIC8800D80 PCIe cards)
# through DKMS. If Wi-Fi was connected before and does not come back with
# the new driver, the previous driver is put back.
#
# Usage: sudo ./install.sh [--no-reload]
#   --no-reload   install only; the new modules are used after a reboot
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
FWDIR=/lib/firmware/aic8800_fw/PCIE
RELOAD=1
[ "${1:-}" = "--no-reload" ] && RELOAD=0

[ "$(id -u)" = 0 ] || { echo "Run as root (sudo)."; exit 1; }
for t in dkms patch make; do
	command -v $t >/dev/null || { echo "Missing tool: $t"; exit 1; }
done
[ -d "/lib/modules/$KVER/build" ] || { echo "Kernel headers for $KVER are not installed."; exit 1; }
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
	modprobe aic8800D80_fdrv_pcie || return 1
	modprobe aic_btusb 2>/dev/null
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
cp -r "$STAGE/PCIE" "$STAGE/aic_btusb" "$STAGE/dkms.conf" "$SRC/"
dkms add "$PKG/$VER" || { echo "dkms add failed"; exit 1; }
if ! dkms build "$PKG/$VER" -k "$KVER"; then
	echo "Build failed - see /var/lib/dkms/$PKG/$VER/build/make.log"
	cp "/var/lib/dkms/$PKG/$VER/build/make.log" "$LOG.make" 2>/dev/null
	dkms remove "$PKG/$VER" --all 2>/dev/null
	rm -rf "$SRC"
	exit 1
fi

# 2. Firmware (shipped in this repository; kept if already installed).
if [ ! -f "$FWDIR/aic8800D80/fmacfwbt_8800D80_pcie.bin" ]; then
	echo "Installing firmware to $FWDIR"
	mkdir -p "$FWDIR"
	cp -rn "$ROOT/src/PCIE/driver_fw/fw/." "$FWDIR/"
fi

# 3. Move older pieces out of the way.
mkdir -p "$BACKUP"
OLD_BT="/lib/modules/$KVER/kernel/drivers/net/wireless/aic8800/aic_btusb.ko"
[ -f "$OLD_BT" ] && mv "$OLD_BT" "$BACKUP/aic_btusb.ko.manual-$KVER"
if command -v dpkg >/dev/null && dpkg -s "$OLD_PKG" >/dev/null 2>&1; then
	HAD_OLD_PKG=1
	[ -n "$OLD_DEB" ] || echo "Note: no $OLD_PKG .deb found, automatic rollback to it is not possible."
	dpkg -r "$OLD_PKG" || rollback "could not remove $OLD_PKG"
fi

# Older versions of this package: unregister them now (their sources stay
# in /usr/src until the new driver has proven itself).
for v in $PREV_VERS; do
	dkms remove "$PKG/$v" --all 2>/dev/null
done

# 4. Install the new modules.
dkms install "$PKG/$VER" -k "$KVER" --force || rollback "dkms install failed"
depmod -a

# 5. Configuration.
cat > /etc/modprobe.d/$PKG.conf <<'EOC'
# Let aic_btusb claim a69c:8d85 before the generic btusb driver does.
softdep btusb pre: aic_btusb
EOC
cat > /etc/udev/rules.d/70-$PKG.rules <<'EOC'
# AIC8800D80 PCIe combo card: keep the Bluetooth USB function awake.
ACTION=="add|bind", SUBSYSTEM=="usb", ATTR{idVendor}=="a69c", ATTR{idProduct}=="8d85", TEST=="power/control", ATTR{power/control}="on"
EOC
udevadm control --reload 2>/dev/null
mkdir -p /etc/modules-load.d
printf 'aic8800D80_fdrv_pcie\naic_btusb\n' > /etc/modules-load.d/$PKG.conf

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
