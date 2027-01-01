#!/bin/bash
# Tools for finding out why suspend/resume hangs a machine with an AIC8800
# PCIe card, and for getting the machine back when it does.
#
#   pm-debug.sh setup        load the guard module, make hangs panic and the
#                            panic reboot, switch on PM debug messages
#                            (all of it lasts until the next reboot)
#   pm-debug.sh status       show what is armed and what pstore holds
#   pm-debug.sh dryrun       let the guard fire once without a panic
#   pm-debug.sh collect      after a crash: copy the saved kernel log out of
#                            pstore into the log directory and show its end
#   pm-debug.sh card         show how the card answers on the PCI bus
#   pm-debug.sh card-reset   remove the card, reset its slot, rescan
#
# Tests, mildest first. Each can hang the machine; run "setup" first.
#   pm-debug.sh selftest         the driver's own suspend and resume, one
#                                step at a time, nothing else suspended
#   pm-debug.sh devices-nodrv    suspend/resume of all devices (pm_test),
#                                with the Wi-Fi and Bluetooth drivers unloaded
#   pm-debug.sh devices          the same with the drivers loaded
#   pm-debug.sh real [seconds]   a real suspend, woken by the clock
#
# Three things get the machine back without the reset button:
#   1. aic_pm_guard panics when a suspend/resume stays awake longer than
#      its timeout; kernel.panic makes the panic reboot, and the kernel log
#      of the hang is in pstore afterwards ("collect").
#   2. soft and hard lockups panic as well.
#   3. every test arms the chipset watchdog, which resets the machine if
#      even the kernel is dead. That leaves no kernel log, only the step
#      log this script writes to disk before each step.
#
# Everything is written to $AIC_PM_LOGDIR (default /var/log/aic8800-pm-debug).
# Must run as root.
set -u
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
export LC_ALL=C
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
LOGDIR="${AIC_PM_LOGDIR:-/var/log/aic8800-pm-debug}"
LOG="$LOGDIR/pm-debug.log"
WIFI_MOD=aic8800D80_fdrv
WIFI_KO=aic8800D80_fdrv_pcie
GUARD_TIMEOUT="${AIC_PM_GUARD_TIMEOUT:-90}"
WD_TIMEOUT="${AIC_PM_WD_TIMEOUT:-180}"
PANIC_REBOOT="${AIC_PM_PANIC_REBOOT:-20}"

[ "$(id -u)" = 0 ] || { echo "pm-debug.sh: must run as root" >&2; exit 1; }
mkdir -p "$LOGDIR"

say() { echo "$(date '+%F %T') $*" | tee -a "$LOG"; sync -d "$LOG" 2>/dev/null || sync; }

card_bdf() {
	local d
	for d in /sys/bus/pci/devices/*; do
		[ "$(cat "$d/vendor" 2>/dev/null)" = 0xa69c ] && { basename "$d"; return 0; }
	done
	return 1
}

card_show() {
	local bdf; bdf="$(card_bdf)" || { say "card: no device with vendor a69c on the PCI bus"; return 1; }
	say "card: $bdf id $(cat /sys/bus/pci/devices/$bdf/vendor):$(cat /sys/bus/pci/devices/$bdf/device) driver $(basename "$(readlink /sys/bus/pci/devices/$bdf/driver 2>/dev/null)" 2>/dev/null || echo none) power $(cat /sys/bus/pci/devices/$bdf/power_state 2>/dev/null)"
	lspci -vv -s "$bdf" 2>/dev/null | grep -E "Region|Status: D|LnkSta:|Kernel driver" | sed 's/^/    /' | tee -a "$LOG"
	lsusb -d a69c: 2>/dev/null | sed 's/^/    usb: /' | tee -a "$LOG"
	[ "$(cat /sys/bus/pci/devices/$bdf/device)" = 0x8d80 ] || [ "$(cat /sys/bus/pci/devices/$bdf/device)" = 0x8d90 ]
}

guard_loaded() { [ -d /sys/module/aic_pm_guard ]; }

setup() {
	local k b
	k="$(uname -r)"
	if ! guard_loaded; then
		b="$(mktemp -d)"
		cp "$HERE/guard/aic_pm_guard.c" "$HERE/guard/Makefile" "$b/"
		if ! make -C "/lib/modules/$k/build" M="$b" modules > "$LOGDIR/guard-build.log" 2>&1; then
			say "setup: building aic_pm_guard failed, see $LOGDIR/guard-build.log"; rm -rf "$b"; return 1
		fi
		insmod "$b/aic_pm_guard.ko" timeout="$GUARD_TIMEOUT" || { say "setup: insmod aic_pm_guard failed"; rm -rf "$b"; return 1; }
		rm -rf "$b"
	fi
	echo "$GUARD_TIMEOUT" > /sys/module/aic_pm_guard/parameters/timeout
	echo Y > /sys/module/aic_pm_guard/parameters/panic
	sysctl -q -w kernel.panic="$PANIC_REBOOT" kernel.softlockup_panic=1 kernel.hardlockup_panic=1 kernel.sysrq=1 kernel.printk_devkmsg=on 2>>"$LOG"
	echo 1 > /sys/power/pm_debug_messages
	echo 1 > /sys/power/pm_print_times
	modprobe efi_pstore 2>/dev/null
	mountpoint -q /sys/fs/pstore || mount -t pstore pstore /sys/fs/pstore 2>>"$LOG"
	say "setup: done"
	status
}

status() {
	say "status: kernel $(uname -r), guard $(guard_loaded && echo "loaded, timeout $(cat /sys/module/aic_pm_guard/parameters/timeout) s, panic $(cat /sys/module/aic_pm_guard/parameters/panic)" || echo "NOT loaded")"
	say "status: kernel.panic=$(sysctl -n kernel.panic) softlockup_panic=$(sysctl -n kernel.softlockup_panic) hardlockup_panic=$(sysctl -n kernel.hardlockup_panic) nmi_watchdog=$(sysctl -n kernel.nmi_watchdog)"
	say "status: pm_debug_messages=$(cat /sys/power/pm_debug_messages) pm_print_times=$(cat /sys/power/pm_print_times) mem_sleep=$(cat /sys/power/mem_sleep)"
	say "status: pstore backend $(cat /sys/module/pstore/parameters/backend 2>/dev/null), $(ls /sys/fs/pstore 2>/dev/null | wc -l) record(s) in /sys/fs/pstore, $(find /var/lib/systemd/pstore -type f 2>/dev/null | wc -l) archived"
	local w
	for w in /sys/class/watchdog/watchdog*; do
		[ -e "$w" ] && say "status: $(basename "$w") $(cat "$w/identity" 2>/dev/null) state $(cat "$w/state" 2>/dev/null) timeout $(cat "$w/timeout" 2>/dev/null)"
	done
	card_show || true
}

# ---- chipset watchdog -------------------------------------------------
WD_DEV=""
WD_PID=""
wd_find() {
	local w
	for w in /sys/class/watchdog/watchdog*; do
		if [ "$(cat "$w/identity" 2>/dev/null)" = iTCO_wdt ]; then WD_DEV="/dev/$(basename "$w")"; return 0; fi
	done
	return 1
}
# Holds the watchdog open and feeds it every 5 s. When this script (or all of
# user space, or the whole kernel) stops, the feeding stops and the chipset
# resets the machine after WD_TIMEOUT seconds.
wd_start() {
	wd_find || { say "watchdog: no iTCO_wdt, going on without a hardware watchdog"; return 0; }
	wdctl -s "$WD_TIMEOUT" "$WD_DEV" >/dev/null 2>&1
	(
		exec 3> "$WD_DEV" || exit 1
		trap 'printf V >&3; exec 3>&-; exit 0' TERM
		while :; do printf . >&3; sleep 5 & wait $!; done
	) &
	WD_PID=$!
	sleep 1
	say "watchdog: $WD_DEV armed, resets the machine after $WD_TIMEOUT s without a sign of life"
}
wd_stop() {
	[ -n "$WD_PID" ] || return 0
	kill -TERM "$WD_PID" 2>/dev/null; wait "$WD_PID" 2>/dev/null
	WD_PID=""
	say "watchdog: disarmed"
}

# ---- kernel log to disk while a test runs --------------------------------
KM_PID=""; SY_PID=""
kmsg_start() {
	dmesg -w --time-format iso >> "$LOGDIR/kmsg-live.log" 2>/dev/null &
	KM_PID=$!
	( while sleep 0.3; do sync -d "$LOGDIR/kmsg-live.log" 2>/dev/null; done ) &
	SY_PID=$!
}
kmsg_stop() {
	sleep 1
	[ -n "$KM_PID" ] && kill "$KM_PID" 2>/dev/null
	[ -n "$SY_PID" ] && kill "$SY_PID" 2>/dev/null
	KM_PID=""; SY_PID=""
	sync
}

need_setup() {
	guard_loaded || { say "the guard module is not loaded: run '$0 setup' first"; exit 1; }
	[ "$(sysctl -n kernel.panic)" -gt 0 ] || { say "kernel.panic is 0, a panic would not reboot: run '$0 setup' first"; exit 1; }
}

after_test() {
	local i
	for i in $(seq 1 45); do nmcli -t -f DEVICE,STATE dev 2>/dev/null | grep -q '^wl[^:]*:connected$' && break; sleep 1; done
	say "after: wifi $(nmcli -t -f DEVICE,STATE dev 2>/dev/null | grep '^wl' | tr '\n' ' ')(waited ${i} s), bluetooth $(ls /sys/class/bluetooth 2>/dev/null | tr '\n' ' ')"
	card_show || say "after: the card does NOT answer with its normal id"
}

dryrun() {
	guard_loaded || { say "run setup first"; return 1; }
	echo N > /sys/module/aic_pm_guard/parameters/panic
	echo 2 > /sys/module/aic_pm_guard/parameters/arm
	sleep 4
	echo Y > /sys/module/aic_pm_guard/parameters/panic
	dmesg | grep -A3 "aic_pm_guard" | tail -12 | tee -a "$LOG"
	dmesg | grep -q "aic_pm_guard: panic=0, carrying on" && say "dryrun: the guard fired as it should" || say "dryrun: the guard did NOT fire"
}

collect() {
	local n=0 f dst
	dst="$LOGDIR/pstore-$(date +%Y%m%d-%H%M%S)"
	mountpoint -q /sys/fs/pstore || mount -t pstore pstore /sys/fs/pstore 2>/dev/null
	for f in /sys/fs/pstore/* $(find /var/lib/systemd/pstore -type f 2>/dev/null); do
		[ -f "$f" ] || continue
		mkdir -p "$dst"; cp -a "$f" "$dst/" && n=$((n+1))
	done
	if [ "$n" = 0 ]; then say "collect: pstore is empty (no panic was recorded)"; return 0; fi
	# efi-pstore splits one dump into parts, the highest part number is the oldest text
	ls "$dst" | sort -t- -k4,4nr -k3,3n | while read -r f; do cat "$dst/$f"; done > "$dst/ALL.txt" 2>/dev/null
	say "collect: $n record(s) copied to $dst"
	grep -nE "aic_pm_guard|aic8800: pm:|PM: |calling |Call Trace|panic|RIP:|BUG|watchdog" "$dst/ALL.txt" | tail -60 | tee -a "$LOG"
	echo "Full text: $dst/ALL.txt"
	echo "To free the firmware's storage again: rm /sys/fs/pstore/*"
}

card_reset() {
	local bdf parent
	bdf="$(card_bdf)" || { say "card-reset: card not found"; return 1; }
	parent="$(basename "$(dirname "$(readlink -f /sys/bus/pci/devices/$bdf)")")"
	say "card-reset: $bdf behind $parent"
	card_show || true
	rmmod "$WIFI_MOD" 2>/dev/null
	echo 1 > "/sys/bus/pci/devices/$bdf/remove"
	sleep 1
	if [ -e "/sys/bus/pci/devices/$parent/reset_subordinate" ]; then
		echo 1 > "/sys/bus/pci/devices/$parent/reset_subordinate" 2>>"$LOG" && say "card-reset: slot reset done" || say "card-reset: slot reset refused"
	else
		say "card-reset: this kernel has no reset_subordinate, rescanning only"
	fi
	sleep 2
	echo 1 > /sys/bus/pci/rescan
	sleep 3
	if card_show; then
		say "card-reset: the card is back with its normal id"
		modprobe "$WIFI_KO" 2>>"$LOG"
	else
		say "card-reset: the card still does not answer with its normal id; switch the machine off completely (power off, a few seconds, on)"
		return 1
	fi
}

selftest() {
	local s rc p=/sys/module/$WIFI_MOD/parameters
	need_setup
	[ -e "$p/pm_selftest" ] || { say "selftest: the loaded Wi-Fi driver has no pm_selftest (install the pm-debug build)"; exit 1; }
	say "=== selftest begins"; card_show || { say "selftest: card is not in its normal state, not starting"; exit 1; }
	echo 1500 > "$p/pm_step_delay_ms"
	kmsg_start; wd_start
	for s in 1 2 3 4 5; do
		say "selftest: about to run step $s"
		echo 60 > /sys/module/aic_pm_guard/parameters/arm
		echo "$s" > "$p/pm_selftest"; rc=$?
		echo 0 > /sys/module/aic_pm_guard/parameters/arm
		say "selftest: step $s finished, rc=$rc"
		card_show || true
		[ "$rc" = 0 ] || { say "selftest: stopping at step $s"; break; }
		sleep 2
	done
	echo 0 > "$p/pm_step_delay_ms"
	wd_stop; kmsg_stop
	after_test
	say "=== selftest ends"
}

devices() {
	local nodrv="$1" rc
	need_setup
	say "=== pm_test=devices begins (drivers $([ "$nodrv" = 1 ] && echo unloaded || echo loaded))"
	card_show || true
	if [ "$nodrv" = 1 ]; then
		rmmod "$WIFI_MOD" 2>>"$LOG"; rmmod aic_btusb 2>>"$LOG"
		say "devices: $(lsmod | grep -cE '^aic') aic module(s) still loaded"
	fi
	say "devices: suspend_detach=$(cat /sys/module/$WIFI_MOD/parameters/suspend_detach 2>/dev/null || echo n/a)"
	wd_start
	echo devices > /sys/power/pm_test
	say "devices: suspending now"
	echo mem > /sys/power/state; rc=$?
	echo none > /sys/power/pm_test
	say "devices: back, rc=$rc"
	wd_stop
	if [ "$nodrv" = 1 ]; then modprobe aic_btusb 2>>"$LOG"; modprobe "$WIFI_KO" 2>>"$LOG"; fi
	dmesg | grep -iE "aic8800: |PM: suspend|PM: resume|BUG|WARN|Oops|timed out|fail" | tail -40 >> "$LOG"
	after_test
	say "=== pm_test=devices ends"
}

real() {
	local secs="${1:-40}" rc
	need_setup
	say "=== real suspend begins ($secs s)"; card_show || true
	say "real: suspend_detach=$(cat /sys/module/$WIFI_MOD/parameters/suspend_detach 2>/dev/null || echo n/a)"
	wd_start
	say "real: suspending now"
	rtcwake -m mem -s "$secs"; rc=$?
	say "real: back, rc=$rc"
	wd_stop
	dmesg | grep -iE "aic8800: |PM: suspend|PM: resume|BUG|WARN|Oops|timed out|fail" | tail -60 >> "$LOG"
	after_test
	say "=== real suspend ends"
}

case "${1:-}" in
	setup) setup ;;
	status) status ;;
	dryrun) dryrun ;;
	collect) collect ;;
	card) card_show ;;
	card-reset) card_reset ;;
	selftest) selftest ;;
	devices-nodrv) devices 1 ;;
	devices) devices 0 ;;
	real) real "${2:-40}" ;;
	*) sed -n '2,33p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
