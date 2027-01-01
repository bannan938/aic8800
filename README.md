# aic8800 — Wi-Fi and Bluetooth for AIC8800D80 PCIe combo cards

A fork of [radxa-pkg/aic8800](https://github.com/radxa-pkg/aic8800), the
packaging of AICSemi's out-of-tree AIC8800 Linux drivers. Current release:
**release 2** (version 5.0.2). Packages are on the
**[releases page](../../releases)**.

## What you get compared with the driver this was forked from

- **Bluetooth works.** With the upstream PCIe driver the Bluetooth half of
  the card never appears. Here it does, including headset audio: A2DP, and
  HFP with both CVSD and mSBC (wideband speech).
- **Suspend and resume work.** The upstream suspend path hung the test
  machine and could leave the card unusable until a full power cycle.
- **The card follows the kernel's regulatory domain** (`iw reg set`, country
  setting, passive scan and radar flags) instead of a permissive built-in
  table.
- **Power save can be switched** through nl80211
  (`iw dev <if> set power_save on|off`).
- **More than a hundred bug fixes** from several review rounds of the PCIe
  Wi-Fi driver and the Bluetooth driver: memory safety, checks on data from
  the air and from the device, locking, teardown and error paths.
- **One DKMS package for Debian/Ubuntu, Fedora, openSUSE and other
  distributions.** It also contains the vendor's USB dongle drivers, and
  replaces Radxa's three separate packages.
- **Builds on kernels 6.8 to 7.3**, including distribution kernels with
  backported API changes.

## Why this was made

The AIC8800D80 PCIe/M.2 combo card (PCI ID `a69c:8d80`) has its Bluetooth
controller on the slot's USB lines. After power-on that controller sits in
its boot loader (USB `a69c:8d84`) and only becomes a Bluetooth device
(`a69c:8d85`) once the *PCIe Wi-Fi driver* has uploaded the Bluetooth
firmware. The code for that is in the vendor driver but compiled out, and
the Bluetooth driver did not know the resulting device ID. The fork started
as those two changes.

Getting it stable took more: the machine hung on suspend, headset audio
failed, and a review of the driver found many defects. All of that is fixed
here as patches on top of the untouched vendor sources.

## Install

Download the package for your system from the
**[releases page](../../releases)**, then:

```sh
# Debian, Ubuntu
sudo apt install linux-headers-$(uname -r) ./aic8800-pcie-combo-dkms_5.0.2-1_all.deb
# Fedora
sudo dnf install kernel-devel ./aic8800-pcie-combo-dkms-5.0.2-1.fc*.noarch.rpm
# openSUSE
sudo zypper install kernel-default-devel ./aic8800-pcie-combo-dkms-5.0.2-1.suse.noarch.rpm
# anything else with dkms, make, a C compiler and kernel headers
tar xf aic8800-pcie-combo-dkms-5.0.2.tar.gz && sudo aic8800-pcie-combo-dkms-5.0.2/install.sh
```

Reboot afterwards. The modules are compiled on your machine for every
installed kernel and rebuilt on kernel updates, **as long as the headers of
the new kernel are installed**: install your distribution's headers
metapackage (Debian: `linux-headers-amd64`) so they follow each update.

- The Debian package replaces Radxa's `aic8800-pcie-dkms`,
  `aic8800-usb-dkms` and `aic8800-firmware`.
- The rpm packages are not signed.
- To install from a clone instead: `cd combo && sudo ./install.sh`
  (needs `dkms`, `make`, a C compiler, `patch` and kernel headers).

After the reboot `lsusb -d a69c:` should show `a69c:8d85`, and
`bluetoothctl show` should list a controller.

## Using it

**Regulatory country.** Without one the card stays in the world domain,
which only scans passively on 5 GHz. Put
`options cfg80211 ieee80211_regdom=XX` (two-letter code) into a file in
`/etc/modprobe.d/`, or use `iw reg set XX`. The module parameter
`custregd=1` brings back the vendor's built-in table.

**Suspend.** The driver unbinds from the card before the system suspends
and binds again after resume. To the system the Wi-Fi interface disappears
and returns a few seconds after wake-up, as on a module reload;
NetworkManager reconnects by itself and the Bluetooth controller restarts
with it. `suspend_detach=0` selects the vendor's own path, which hung the
test machine.

**Bluetooth driver.** The kernel's generic `btusb` also matches the card,
but headset (SCO) audio fails with it. The package loads `aic_btusb` first
and hands the device over if `btusb` got it anyway.

**Secure Boot.** DKMS signs the modules with its own key, which has to be
enrolled once: `sudo /usr/share/aic8800-pcie-combo/secureboot-setup.sh`,
then reboot and confirm in the blue "MOK management" screen. Not tested.

**Helper scripts** are in `/usr/share/aic8800-pcie-combo/` (`combo/` in the
repository): `diag.sh` prints versions, devices, parameters and the driver's
kernel log for bug reports; `reload.sh` reloads the modules; `pm-debug/`
has tools for finding suspend hangs.

## What was tested

One machine: AIC8800D80 PCIe card, Debian testing, kernel 7.3.11, x86-64,
Secure Boot off, with the Debian package of release 2.

| | |
| --- | --- |
| Cold boot: modules load, Wi-Fi connects, Bluetooth controller present | works |
| Wi-Fi station, WPA2, 5 GHz, 80 MHz HE, DFS channel | works, 295-345 Mbit/s TCP download (1 spatial stream) |
| Scan, connect, disconnect, radio off/on, module reload | works |
| Disconnect, link down and PCI unbind during traffic, a scan or a download | works |
| Suspend/resume, also entered during a download | works |
| Regulatory domain (world domain, country set) | works |
| Power save on/off | accepted by the firmware; power draw not measured |
| Bluetooth A2DP while Wi-Fi is busy | works, about 270 Mbit/s Wi-Fi at the same time |
| Bluetooth HFP with CVSD and with mSBC | works; measured as signal level, not judged by ear |
| Package installation and DKMS build on Debian stable/testing, Ubuntu 24.04/rolling, Fedora, openSUSE Tumbleweed, Arch | works (in containers, no hardware) |

**Not tested:** USB dongles (no hardware; the drivers are built and packaged
as the vendor ships them, without the PCIe fixes), AP, P2P and monitor mode,
WPA3, Secure Boot with an enrolled key, 2.4 GHz Wi-Fi together with
Bluetooth, and real hardware on anything but Debian.

Known limitations and findings that are not fixed are collected in
[issue #109](../../issues/109). The
[closed issues](../../issues?q=is%3Aissue+is%3Aclosed) describe what was
fixed.

## A note on the firmware

The driver code was also reviewed for deliberately malicious behaviour, and
nothing of that kind was found. That says nothing about the binary firmware:
it runs on the card, sees all traffic and is a PCIe bus master. No open
replacement exists.

## How the repository is organised

- `src/` holds the untouched vendor sources; every change is a quilt patch
  in `debian/patches/`, each with a description of what it fixes.
- `combo/` builds the combined package from them; `packaging/` makes the
  deb, rpm and generic packages; a GitHub workflow builds them and installs
  each in a container of its distribution on every release tag.
- Branches: `development` for all new work, `main` for the latest state
  tested on hardware, `release1` and `release2` frozen. See
  [CONTRIBUTING.md](CONTRIBUTING.md) for the test list and release steps.
- Upstream's own Debian packaging (`make deb` in the devcontainer) still
  works and includes the patches, but for a PCIe combo card use the combined
  package above.

## License

The vendor drivers are GPL-licensed kernel modules; the packaging is GPL-3+.
The changes in this fork are under the same terms as the files they touch.
See `LICENSE` and `debian/copyright`.
