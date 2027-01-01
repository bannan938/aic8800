#!/bin/bash
# Prints the state of the driver and the kernel log since it was last loaded.
# Meant for bug reports: sudo ./diag.sh > report.txt
# Usage: sudo ./diag.sh [max-log-lines]      (default 300)
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
MAX="${1:-300}"
[ "$(id -u)" = 0 ] || echo "(not root: the kernel log and debugfs will be missing)"

echo "--- system ---"
uname -srm
grep -h PRETTY_NAME /etc/os-release 2>/dev/null
command -v mokutil >/dev/null && mokutil --sb-state 2>/dev/null
echo "--- package ---"
dkms status 2>/dev/null | grep -i aic8800
for m in aic8800D80_fdrv_pcie aic_btusb aic_load_fw_usb aic8800_fdrv_usb; do
	printf '%-22s %s  signer: %s\n' "$m" "$(modinfo -F srcversion $m 2>/dev/null)" "$(modinfo -F signer $m 2>/dev/null)"
done
echo "--- devices ---"
lspci -nnk -d a69c: 2>/dev/null
lsusb -d a69c: 2>/dev/null
lsusb -d 368b: 2>/dev/null
echo "loaded: $(lsmod | awk '/^aic/ {printf "%s ", $1}')"
echo "bluetooth: $(ls /sys/class/bluetooth 2>/dev/null | tr '\n' ' ')"
for i in /sys/bus/usb/devices/*:1.0; do
	d="$(dirname "$(readlink -f "$i")")"
	[ "$(cat "$d/idProduct" 2>/dev/null)" = 8d85 ] && echo "bluetooth function driven by: $(basename "$(readlink "$i/driver" 2>/dev/null)")"
done
nmcli -t -f DEVICE,TYPE,STATE dev 2>/dev/null | grep wifi
for w in /sys/class/net/*/wireless; do
	[ -d "$w" ] || continue
	i="$(basename "$(dirname "$w")")"
	command -v iw >/dev/null && iw dev "$i" link 2>/dev/null | grep -E 'freq|signal|bitrate'
done
echo "--- module parameters (non-default ones matter) ---"
for p in rx_gro aicwf_dbg_level testmode; do
	[ -r /sys/module/aic8800D80_fdrv/parameters/$p ] && echo "$p=$(cat /sys/module/aic8800D80_fdrv/parameters/$p)"
done
[ -r /sys/module/aic_btusb/parameters/enable_wbs ] && echo "enable_wbs=$(cat /sys/module/aic_btusb/parameters/enable_wbs)"
if [ -r /sys/kernel/debug/swiotlb/io_tlb_used ]; then
	echo "--- swiotlb (bounce buffer slots in use / high-water mark) ---"
	echo "used=$(cat /sys/kernel/debug/swiotlb/io_tlb_used) hiwater=$(cat /sys/kernel/debug/swiotlb/io_tlb_used_hiwater 2>/dev/null)"
fi
echo "--- kernel log since the driver was loaded (last $MAX lines) ---"
dmesg 2>/dev/null | awk '/aic8800: probing|aicwf_usb_probe|aic_load_fw.*init/ { start = NR } { line[NR] = $0 } END { for (i = (start ? start : 1); i <= NR; i++) print line[i] }' | tail -n "$MAX"
