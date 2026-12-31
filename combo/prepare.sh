#!/bin/bash
# Assembles the patched driver sources for the PCIe combo package:
#   <out>/PCIE       Wi-Fi driver for PCIe cards (src/PCIE/.../aic8800_fdrv)
#   <out>/USB        Wi-Fi driver and firmware loader for USB dongles
#                    (src/USB/.../aic8800: aic_load_fw + aic8800_fdrv)
#   <out>/aic_btusb  Bluetooth driver, shared by both (src/USB/.../aic_btusb)
# each with the patches from debian/patches applied.
# Usage: ./prepare.sh [output-directory]     (default: combo/build)
# Needs only bash, patch and coreutils. Does not need root.
set -eu
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
ROOT="$(dirname "$HERE")"
OUT="${1:-$HERE/build}"
WIFI=src/PCIE/driver_fw/driver/aic8800/aic8800_fdrv
USBWIFI=src/USB/driver_fw/drivers/aic8800
BT=src/USB/driver_fw/drivers/aic_btusb

command -v patch >/dev/null || { echo "prepare.sh: 'patch' is not installed" >&2; exit 1; }
[ -d "$ROOT/$WIFI" ] && [ -d "$ROOT/$BT" ] && [ -d "$ROOT/$USBWIFI" ] || { echo "prepare.sh: driver sources not found under $ROOT/src" >&2; exit 1; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/$(dirname "$WIFI")" "$TMP/$(dirname "$BT")"
cp -r "$ROOT/$WIFI" "$TMP/$(dirname "$WIFI")/"
cp -r "$ROOT/$BT" "$TMP/$(dirname "$BT")/"
cp -r "$ROOT/$USBWIFI" "$TMP/$(dirname "$USBWIFI")/"

# Apply the whole series. Patches for files outside the two directories
# copied above (the SDIO driver) are skipped by patch(1); a hunk that fails
# on a file we do have is an error.
cd "$TMP"
while read -r p; do
	case "$p" in ''|'#'*) continue ;; esac
	if ! log="$(LC_ALL=C patch -p1 -N -f -r - --no-backup-if-mismatch < "$ROOT/debian/patches/$p" 2>&1)"; then
		if printf '%s\n' "$log" | grep -Eq 'FAILED|malformed|Reversed'; then
			printf '%s\n' "$log" >&2
			echo "prepare.sh: $p did not apply" >&2
			exit 1
		fi
	fi
done < "$ROOT/debian/patches/series"

rm -rf "$OUT/PCIE" "$OUT/USB" "$OUT/aic_btusb"
mkdir -p "$OUT"
cp -r "$TMP/$WIFI" "$OUT/PCIE"
cp -r "$TMP/$USBWIFI" "$OUT/USB"
cp -r "$TMP/$BT" "$OUT/aic_btusb"
cp "$HERE/dkms.conf" "$OUT/dkms.conf"
echo "Sources ready in $OUT"
