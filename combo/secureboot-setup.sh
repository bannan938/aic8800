#!/bin/bash
# Enrols the DKMS module signing key as a Machine Owner Key so that the
# modules load with Secure Boot enabled.
# Usage: sudo ./secureboot-setup.sh
set -u
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
KEY=/var/lib/dkms/mok.pub
[ "$(id -u)" = 0 ] || { echo "Run as root (sudo)."; exit 1; }
command -v mokutil >/dev/null || { echo "mokutil is not installed."; exit 1; }
[ -f "$KEY" ] || { echo "$KEY not found (DKMS creates it on the first module build)."; exit 1; }

for m in aic8800D80_fdrv_pcie aic_btusb aic_load_fw_usb aic8800_fdrv_usb; do
	printf '%-24s signed by: %s\n' "$m" "$(modinfo -F signer "$m" 2>/dev/null || echo '??')"
done

if mokutil --test-key "$KEY" 2>&1 | grep -q 'already enrolled'; then
	echo "The key is already enrolled."
else
	echo
	echo "Choose a one-time password (you type it once more after the reboot):"
	mokutil --import "$KEY" || exit 1
	echo
	echo "Next steps:"
	echo " 1. Reboot. In the blue 'MOK management' screen: Enroll MOK -> Continue -> Yes -> the password."
fi
echo " 2. Enable Secure Boot in the UEFI setup."
echo " 3. Check afterwards with: mokutil --sb-state"
