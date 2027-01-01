#!/bin/sh
# Used by the package workflow: fails unless DKMS built and installed the
# modules for at least one kernel.
PKG=aic8800-pcie-combo
dkms status
if dkms status | grep "$PKG" | grep -q installed && find /lib/modules -name 'aic8800D80_fdrv_pcie.ko*' | grep -q . \
	&& find /lib/modules -name 'aic_btusb.ko*' | grep -q .; then
	find /lib/modules -name 'aic*.ko*'
	echo "OK"
	exit 0
fi
echo "FAILED: modules were not built"; ls /lib/modules/*/ 2>/dev/null
for f in /var/lib/dkms/$PKG/*/build/make.log; do [ -f "$f" ] && { echo "== $f"; grep -nE "error|Error" "$f" | head -40; tail -20 "$f"; }; done
exit 1
