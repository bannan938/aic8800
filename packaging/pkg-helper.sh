#!/bin/sh
# Called by the package scripts (deb, rpm, generic tarball):
#   pkg-helper.sh install <version>   register with DKMS, build, install
#   pkg-helper.sh remove  <version>   unregister from DKMS
# Never fails the package operation: a machine without kernel headers gets
# the sources now and the modules as soon as headers are installed.
PATH=/usr/sbin:/usr/bin:/sbin:/bin; export PATH
PKG=aic8800-pcie-combo
VER="${2:-}"
[ -n "$VER" ] || { echo "pkg-helper.sh: version missing" >&2; exit 0; }
command -v dkms >/dev/null 2>&1 || { echo "$PKG: dkms is not installed, the modules were not built" >&2; exit 0; }

case "${1:-}" in
install)
	# Registrations of other versions (an earlier package, or combo/install.sh).
	for v in $(ls "/var/lib/dkms/$PKG" 2>/dev/null | grep -v '^kernel-' | grep -vx "$VER"); do
		dkms remove "$PKG/$v" --all >/dev/null 2>&1
		case "$v" in ''|*/*) ;; *) rm -rf "/usr/src/$PKG-$v" ;; esac
	done
	[ -e "/var/lib/dkms/$PKG/$VER" ] || dkms add "$PKG/$VER" || { echo "$PKG: dkms add failed" >&2; exit 0; }

	built=""
	for kdir in /lib/modules/*/build; do
		[ -e "$kdir/Makefile" ] || continue
		k="$(basename "$(dirname "$kdir")")"
		if dkms install "$PKG/$VER" -k "$k" --force >/dev/null 2>&1; then
			echo "$PKG: modules built and installed for kernel $k"
			built="$built $k"
		else
			echo "$PKG: build for kernel $k failed, see /var/lib/dkms/$PKG/$VER/build/make.log" >&2
		fi
	done
	if [ -z "$built" ]; then
		echo "$PKG: no kernel headers found. Install the headers of your kernel"
		echo "  (linux-headers-\$(uname -r), kernel-devel, kernel-default-devel);"
		echo "  DKMS then builds the modules, or run: dkms autoinstall"
	fi
	udevadm control --reload >/dev/null 2>&1

	# First installation on a running system: start using the card now.
	run="$(uname -r)"
	case " $built " in
	*" $run "*)
		if [ -d /sys/module/aic8800D80_fdrv ] || [ -d /sys/module/aic8800_fdrv ] || [ -d /sys/module/aic_btusb ]; then
			echo "$PKG: an older build of the driver is loaded; reboot to use the new one"
		elif grep -qs '^0xa69c$' /sys/bus/pci/devices/*/vendor; then
			modprobe aic_btusb >/dev/null 2>&1
			modprobe aic8800D80_fdrv_pcie >/dev/null 2>&1 && echo "$PKG: driver loaded"
		fi ;;
	esac
	;;
remove)
	dkms remove "$PKG/$VER" --all >/dev/null 2>&1
	;;
esac
exit 0
