#!/bin/sh
PATH=/usr/sbin:/usr/bin:/sbin:/bin; export PATH
[ "$(id -u)" = 0 ] || { echo "Run as root (sudo)."; exit 1; }
L=/usr/share/aic8800-pcie-combo/files.list
[ -x /usr/share/aic8800-pcie-combo/pkg-helper.sh ] && /usr/share/aic8800-pcie-combo/pkg-helper.sh remove @VER@
if [ -f "$L" ]; then
	while IFS= read -r f; do case "$f" in /usr/*|/lib/*) rm -f "$f" ;; esac; done < "$L"
fi
rm -rf /usr/src/aic8800-pcie-combo-@VER@ /usr/share/aic8800-pcie-combo /usr/share/doc/aic8800-pcie-combo
[ -L /lib/firmware/aic8800_fw ] && rm -f /lib/firmware/aic8800_fw
find /usr/lib/firmware/aic8800_fw -depth -type d -empty -delete 2>/dev/null
echo "Removed."
exit 0
