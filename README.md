# aic8800 — Wi-Fi **and Bluetooth** for AIC8800 PCIe cards and USB dongles

This is a fork of [radxa-pkg/aic8800](https://github.com/radxa-pkg/aic8800),
the Debian packaging of AICSemi's out-of-tree AIC8800 Linux drivers.

The upstream PCIe driver brings up Wi-Fi on AIC8800D80 PCIe/M.2 combo cards
(PCI ID `a69c:8d80`), but the Bluetooth half of the card never appears. This
fork makes both work with one DKMS package, and fixes a number of bugs found
while reviewing the driver. The same package also builds the vendor's drivers
for AIC8800 **USB dongles**, so one installation covers both kinds of device.

## What is different from upstream

Everything is kept as quilt patches in `debian/patches/`, on top of the
untouched vendor sources in `src/`, exactly like upstream does it.

| Patch | What it does |
| --- | --- |
| `feat-pcie-enable-bluetooth` | Builds the PCIe driver with `CONFIG_USB_BT = y`, so it uploads the Bluetooth patches and the combined Wi-Fi/Bluetooth firmware. |
| `feat-aic_btusb-add-pcie-combo-id` | Lets `aic_btusb` bind to the Bluetooth controller of the PCIe card (USB `a69c:8d85`). |
| `fix-aic_btusb-stability` | Double free in SCO transmit, broken close/disconnect paths, busy-wait loops, log noise. |
| `fix-pcie-probe-remove-firmware` | Probe/remove error handling, interrupt shutdown ordering, leaks, `mdelay()` → `msleep()`. |
| `fix-pcie-data-path` | Bounds checks in A-MSDU, defragmentation and reorder code, a use-after-free, DMA unmap direction, TCP-ACK filter, per-packet `printk()`s removed. |
| `fix-pcie-control-path` | cfg80211 connect/disconnect/scan state handling, firmware command queue leaks and races, validation of firmware-supplied indices. |
| `fix-pcie-harden-private-commands` | Capability check, argument and bounds checks in the private ioctl and vendor command handlers. |
| `fix-pcie-command-queue` | Firmware command queue: timed-out commands are unlinked, one timeout no longer disables the interface until reload, drained commands are freed. |
| `fix-pcie-rx-tx-path-2` | Reorder buffer without sleeping calls or timer races, A-MSDUs kept in sequence, TX-confirm leaks and races, RX buffers from the DMA32 zone, optional GRO (`rx_gro=1`). |
| `fix-pcie-teardown-firmware-loader` | Clean teardown on sysfs unbind, bounds-checked Bluetooth patch table parser, firmware images in `kvzalloc` memory, quieter start-up log. |
| `fix-pcie-cfg80211-2` | Error paths of the wiphy set-up, a watchdog for scans the firmware never finishes, locking of scan and remain-on-channel state. |
| `fix-pcie-private-commands-2` | Missing argument-count checks in private commands, netlink attribute validation in the keep-alive vendor command. |
| `fix-aic_btusb-probe-resume` | Probe error paths, controller re-initialisation after a reset-resume, sleeping instead of busy-waiting, opt-in wideband speech (`enable_wbs=1`). |
| `fix-pcie-resume-teardown` | The resume handler read device memory outside the mapped BAR on single-BAR cards (the machine never came back from suspend); resume sequence and teardown ordering. |
| `fix-pcie-untrusted-input-data-path` | Lengths and indices from the air and from the device in the RX path, the DHCP/ARP-offload hook and the TCP-ACK filter; several cases where the code did not do what it said (TCP-ACK filter, late-frame handling, orphan fragments). |
| `fix-pcie-untrusted-input-control-path` | Firmware confirms limited to the size of the caller's buffer, beacon length, range-checked interface/station lookups in all firmware message handlers, configuration file parser. |
| `fix-usb-private-command-capability` | USB driver: the private command ioctl (RF test, eFuse writes) was open to every local user. |
| `fix-aic_btusb-tx-in-flight` | Autosuspend accounting after a failed deferred transmit. |
| `fix-pcie-cfg80211-3` | Connection state reset when the interface goes down, `get_station` without a known rate, survey noise, module parameter descriptions that match the code. |
| `fix-pcie-data-path-3` | Frames without an LLC/SNAP header, the retry drop loop, three smaller memory fixes. |
| `fix-aic_btusb-sco-without-link` | SCO data that arrives without a SCO link is dropped instead of logged frame by frame. |
| `debug-pcie-pm-markers-selftest` | Log markers for every suspend/resume stage and a stepwise self-test (`pm_selftest`), see `combo/pm-debug`. |
| `fix-pcie-suspend-detach` | **Suspend works**: the driver unbinds from the card before the system suspends and binds again after resume (`suspend_detach=1`, default) instead of the vendor's in-place firmware restart, which hung the machine. Firmware files are read through the kernel's firmware loader when `filp_open()` is not usable. |
| `fix-aic_btusb-wbs-default` | Wideband speech (mSBC) advertised by default. |
| `fix-pcie-powersave-cfg80211-datapath-4` | Power save can be switched through nl80211 again (`iw dev … set power_save on\|off`; `ps_on=0` forces it off). Honest error returns for a disconnect that cannot be sent and for `get_key`, stream count and guard interval in `get_station`, frames pending in a reorder buffer dropped when their interface goes down, several smaller RX/TX corrections. |
| `fix-aic_btusb-patch-table-bounds` | Bounds checks in the patch table parser used for DC and D80N USB dongles (build-tested only). |
| `fix-pcie-regulatory-kernel-domain` | **The card follows the kernel's regulatory domain** (`custregd=0`, default): channel flags and power limits from cfg80211, passive scan and radar flags passed to the firmware. |

Three of upstream's USB patches had LF hunks for CRLF source files and were
rejected by GNU patch 2.8; their hunks now carry the line endings of the files
they change.

The [issue tracker](../../issues?q=is%3Aissue) lists every bug and
improvement that was found: closed issues are fixed in this fork, open
issues are known and not fixed yet.

### Why Bluetooth did not work

The Bluetooth controller of these cards is wired to the M.2 slot's USB
lines. After power-on it sits in its ROM boot loader and shows up as USB
device `a69c:8d84` ("AIC Wlan", vendor-specific class), which no driver can
use. It only becomes a Bluetooth controller once the *PCIe Wi-Fi driver* has
uploaded the Bluetooth patch files and `fmacfwbt_8800D80_pcie.bin`. The code
for that is in the vendor driver but compiled out. With it enabled the
device re-enumerates as `a69c:8d85`, a normal HCI-over-USB controller, and
`aic_btusb` (which only needed the new ID) drives it.

## Install from a release package

The [releases](../../releases) carry DKMS packages: the driver sources,
firmware and configuration. The modules are compiled on your machine for
every installed kernel, and again automatically when a kernel is updated.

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

Then reboot (or, on a first installation, the driver is loaded right away).
To set the regulatory country, put `options cfg80211 ieee80211_regdom=XX`
(two-letter code) into a file in `/etc/modprobe.d/`. The helper scripts
(`diag.sh`, `reload.sh`, `pm-debug/`) are in `/usr/share/aic8800-pcie-combo/`.
The Debian package replaces Radxa's `aic8800-pcie-dkms`, `aic8800-usb-dkms`
and `aic8800-firmware`.

Development happens on the `development` branch, see
[CONTRIBUTING.md](CONTRIBUTING.md).

## Install from the repository (PCIe combo card or USB dongle)

Requirements: kernel headers for the running kernel, `dkms`, `make`, a C
compiler and `patch`. On Debian/Ubuntu:

```sh
sudo apt install dkms build-essential patch linux-headers-$(uname -r)
git clone https://github.com/bannan938/aic8800.git
cd aic8800/combo
sudo ./install.sh
```

To set the regulatory country (recommended; without one the card stays in the
world domain, which only scans passively on 5 GHz):

```sh
sudo ./install.sh --country NO      # two-letter code; kept by later installs
```

`install.sh`

1. applies the patch series to a copy of the drivers and builds them with
   DKMS (nothing on the system is changed if the build fails),
2. installs the firmware from `src/PCIE/driver_fw/fw` and `src/USB/driver_fw/fw`
   (files that are already there are kept),
3. removes Radxa's `aic8800-pcie-dkms` and `aic8800-usb-dkms` packages if they
   are installed (this package provides the same modules),
4. installs the modules `aic8800D80_fdrv_pcie` and `aic_btusb` (PCIe card) and
   `aic_load_fw_usb` and `aic8800_fdrv_usb` (USB dongles), loads the PCIe ones
   at boot, gives `aic_btusb` priority over the generic `btusb`, disables USB
   autosuspend for the card's Bluetooth function, and adds a udev rule that
   ejects the "driver disk" USB dongles start up as,
5. reloads the driver and, if Wi-Fi was connected before and does not come
   back within 90 seconds, puts the previous driver back.

Afterwards `lsusb -d a69c:` should show `a69c:8d85` and `bluetoothctl show`
should list a controller.

DKMS rebuilds the modules on kernel updates, **but only if the headers of the
new kernel are installed**. Install the headers metapackage of your
distribution (Debian: `linux-headers-amd64`) so that they follow every kernel
update; otherwise the first boot into a new kernel has no Wi-Fi. If that
happened: install `linux-headers-$(uname -r)` and run
`sudo dkms autoinstall`.

### USB dongles

The USB modules load by themselves when a supported dongle is plugged in
(AIC8800, 8800DC/DW, 8800D80, 8800D80X2 and their variants; see the ID tables
in `src/USB/driver_fw/drivers/aic8800`). Two things to know:

- **This part is build-tested only** (kernels 7.2 and 7.3). No dongle was
  available, so nothing here has been run against hardware. It is the vendor
  driver with upstream's patches, as shipped in Radxa's `aic8800-usb-dkms`.
- The bug fixes listed above are for the PCIe Wi-Fi driver and for
  `aic_btusb`. The USB Wi-Fi driver is a separate copy of the vendor code and
  does not have the PCIe fixes.

Other scripts in `combo/`:

- `reload.sh` — reload both modules and print status and kernel log.
- `bt-claim.sh` — make `aic_btusb` (not the generic `btusb`) drive the
  card's Bluetooth function.
- `diag.sh` — print versions, devices, module parameters and the kernel log
  since the driver was loaded; attach its output to bug reports.
- `uninstall.sh` — remove the package (and reinstall a Radxa
  `aic8800-pcie-dkms_*.deb` if one is given).
- `prepare.sh` — only produce the patched sources (`combo/build/`), e.g. for
  a manual build: `make -C /lib/modules/$(uname -r)/build M=$PWD/build/PCIE modules`.
- `secureboot-setup.sh` — see below.

### Secure Boot

DKMS signs the modules with its own key (`/var/lib/dkms/mok.key`). For the
kernel to accept them with Secure Boot enabled, that key has to be enrolled
once as a Machine Owner Key:

```sh
sudo ./secureboot-setup.sh   # asks for a one-time password
sudo reboot                  # blue "MOK management" screen: Enroll MOK -> Continue -> Yes -> password
```

Then enable Secure Boot in the UEFI setup and check with `mokutil --sb-state`.

## Status

Tested on one machine: AIC8800D80 PCIe card (`a69c:8d80`, Bluetooth
`a69c:8d84` → `a69c:8d85`), Debian testing/unstable, kernels 7.2 and 7.3,
x86-64, Secure Boot off.

| | |
| --- | --- |
| Wi-Fi station mode (5 GHz, 80 MHz, HE) | works |
| Scan, connect, disconnect, aborted connection attempts | works |
| Bluetooth controller, power off/on, device discovery | works |
| Cold boot: both modules load, Wi-Fi connects, controller present | works |
| Modules signed by DKMS | works |
| Boot with Secure Boot enabled and the key enrolled | not tested |
| Suspend/resume (S3) | works: the interface goes away before suspend and is back a few seconds after resume; the Bluetooth controller restarts with it. The vendor's own suspend/resume callbacks (`suspend_detach=0`) hang the machine and can leave the card answering as `a69c:8820` until the next full power cycle |
| Regulatory domain (`iw reg set`, world domain, DFS channel as a station) | works |
| Power save on/off through nl80211 | accepted and confirmed by the firmware, throughput unchanged; the effect on power draw was not measured |
| Bluetooth pairing, A2DP playback (SBC) to a headset | works |
| Bluetooth HFP/HSP with CVSD (headset microphone and playback) | works with `aic_btusb`; fails with the generic `btusb` (every SCO frame is rejected) |
| Bluetooth HFP with mSBC (wideband speech) | works with `aic_btusb` (eSCO, transparent air mode); not judged by ear |
| AP, P2P and monitor mode | not tested |
| Kernel 7.2 and 7.3 (7.2.12, 7.3.11) | works |
| Module reload, and sysfs unbind/bind without reload | works |
| USB dongles | builds (7.2, 7.3); not run |

Throughput on the test machine is 270-345 Mbit/s of TCP download on an
80 MHz HE link (1 spatial stream, PHY rate 450-480 Mbit/s), and 170-260
Mbit/s while an A2DP stream is playing.

### Suspend and resume

The vendor driver suspends by putting the chip into D3 and restarting its
firmware in place on resume. On the single-BAR AIC8800D80 card that hangs the
machine without a trace, and the chip was seen to come back with another
device ID and BAR layout (`a69c:8820`, four BARs), which only a full power
cycle clears. This fork does not use that path: a PM notifier unbinds the
driver before the system suspends and binds it again afterwards, so a resume
is an ordinary `probe()`. To the system the interface disappears and returns,
as on a module reload; NetworkManager reconnects by itself.

`combo/pm-debug` holds what was used to find this out and is useful for any
suspend hang: `aic_pm_guard`, a module that panics with the blocked tasks in
the log when a suspend/resume cycle stays awake too long (Debian kernels have
no `CONFIG_DPM_WATCHDOG`), and `pm-debug.sh`, which arms it together with the
chipset watchdog, collects the log from pstore after the reboot and runs the
tests from a stepwise driver self-test up to a real suspend.

### Regulatory domain

`custregd=0` (default): the wiphy is an ordinary cfg80211 wiphy. `iw reg get`
shows the domain in use, `iw reg set XX` or `cfg80211.ieee80211_regdom=XX`
(written by `install.sh --country XX`) changes it, and channels the domain
marks as passive or radar are scanned passively. `custregd=1` brings back the
vendor behaviour: a self-managed wiphy with a permissive built-in table that
ignores all of the above.

### Code review

The PCIe driver and `aic_btusb` have been through three review passes, each
split over the bus/platform code, the data path and the control path:
memory safety (with `gcc -fanalyzer` on top), functional correctness ("does
it do what it says"), and a search for deliberately malicious code. The last
one found nothing that looks like a backdoor: no kernel sockets, no program
execution, no file writes, no hidden triggers in received traffic, no
hard-coded addresses or keys; the built modules import none of the kernel
functions such code would need. What it cannot cover is the binary firmware,
which runs on the card, sees all traffic, and is a PCIe bus master. Findings
that were confirmed are fixed in the patches above; the rest are open issues.

### Which driver has the Bluetooth function

The kernel's generic `btusb` driver matches the card's Bluetooth function
too, and the driver that was registered first gets it. With `btusb` the
controller works for most things, but SCO audio (headset profile) does not.
`install.sh` therefore loads `aic_btusb` first and installs a udev rule that
hands the interface over if `btusb` got it anyway. `sudo ./diag.sh` shows
which driver has it, and `sudo ./bt-claim.sh` moves it to `aic_btusb`.

The SDIO variant of the driver is not changed by this fork.

## Building the Debian packages (upstream workflow)

1. `git clone --recurse-submodules https://github.com/bannan938/aic8800.git`
2. Open in [`devcontainer`](https://code.visualstudio.com/docs/devcontainers/containers)
3. `make deb`

The patches above are part of `debian/patches/series`, so the resulting
`aic8800-pcie-dkms` and `aic8800-usb-dkms` packages contain them too. Note
that `aic8800-usb-dkms` installs its own copy of `aic_btusb`; for a PCIe
combo card use `combo/install.sh` instead of mixing the two.

## License

The vendor drivers are GPL-licensed kernel modules; the packaging is GPL-3+.
The changes in this fork are under the same terms as the files they touch.
See `LICENSE` and `debian/copyright`.
