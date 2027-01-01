#!/bin/bash
# Reloads the Wi-Fi and Bluetooth modules and prints their status.
# Usage: sudo ./reload.sh [number-of-log-lines]
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
[ "$(id -u)" = 0 ] || { echo "Run as root (sudo)."; exit 1; }
T0=$(awk '{print int($1)}' /proc/uptime)
rmmod -v aic_btusb
rmmod -v aic8800D80_fdrv; echo "rmmod wifi rc=$?"
sleep 2
# aic_btusb first, so that it is there when the Bluetooth function appears
modprobe -v aic_btusb
modprobe -v aic8800D80_fdrv_pcie; echo "modprobe wifi rc=$?"
for i in $(seq 1 60); do
	nmcli -t -f TYPE,STATE dev 2>/dev/null | grep -q '^wifi:connected$' && break
	sleep 1
done
sleep 6
"$(dirname "$(readlink -f "$0")")/bt-claim.sh"
echo "--- status ---"
nmcli -t -f DEVICE,TYPE,STATE dev 2>/dev/null | grep wifi
lsusb -d a69c:
echo "bluetooth: $(ls /sys/class/bluetooth 2>/dev/null | tr '\n' ' ')"
echo "--- kernel log since the reload ---"
dmesg | awk -v t="$T0" -F'[][]' '{ if ($2+0 >= t) print }' | tail -"${1:-120}"
