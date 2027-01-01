#!/bin/sh
# Makes sure the Bluetooth function of the PCIe card (USB a69c:8d85) is
# driven by aic_btusb and not by the generic btusb driver, which also matches
# it. Prints which driver has it. Usage: sudo ./bt-claim.sh
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
for i in /sys/bus/usb/devices/*:1.0; do
	[ -e "$i" ] || continue
	d="$(dirname "$(readlink -f "$i")")"
	[ "$(cat "$d/idVendor" 2>/dev/null):$(cat "$d/idProduct" 2>/dev/null)" = "a69c:8d85" ] || continue
	k="$(basename "$i")"
	drv="$(basename "$(readlink "$i/driver" 2>/dev/null)")"
	if [ "$drv" != aic_btusb ]; then
		modprobe aic_btusb 2>/dev/null
		[ -n "$drv" ] && echo "$k" > "/sys/bus/usb/drivers/$drv/unbind" 2>/dev/null
		sleep 1
		echo "$k" > /sys/bus/usb/drivers/aic_btusb/bind 2>/dev/null
		sleep 1
		echo "bluetooth function $k: was '${drv:-none}', now '$(basename "$(readlink "$i/driver" 2>/dev/null)")'"
	else
		echo "bluetooth function $k: aic_btusb"
	fi
done
