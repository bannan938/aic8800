# aic8800 — Wi-Fi **and Bluetooth** for AIC8800D80 PCIe combo cards

This is a fork of [radxa-pkg/aic8800](https://github.com/radxa-pkg/aic8800),
the Debian packaging of AICSemi's out-of-tree AIC8800 Linux drivers.

The upstream PCIe driver brings up Wi-Fi on AIC8800D80 PCIe/M.2 combo cards
(PCI ID `a69c:8d80`), but the Bluetooth half of the card never appears. This
fork makes both work with one DKMS package, and fixes a number of bugs found
while reviewing the driver.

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

## Install (PCIe combo card)

Requirements: kernel headers for the running kernel, `dkms`, `make`, a C
compiler and `patch`. On Debian/Ubuntu:

```sh
sudo apt install dkms build-essential patch linux-headers-$(uname -r)
git clone https://github.com/bannan938/aic8800.git
cd aic8800/combo
sudo ./install.sh
```

`install.sh`

1. applies the patch series to a copy of the two drivers and builds them
   with DKMS (nothing on the system is changed if the build fails),
2. installs the firmware from `src/PCIE/driver_fw/fw` if it is not there yet,
3. removes Radxa's Wi-Fi-only `aic8800-pcie-dkms` package if it is installed,
4. installs the modules `aic8800D80_fdrv_pcie` and `aic_btusb`, loads them at
   boot, gives `aic_btusb` priority over the generic `btusb`, and disables
   USB autosuspend for the Bluetooth function,
5. reloads the driver and, if Wi-Fi was connected before and does not come
   back within 90 seconds, puts the previous driver back.

Afterwards `lsusb -d a69c:` should show `a69c:8d85` and `bluetoothctl show`
should list a controller. DKMS rebuilds the modules on kernel updates.

Other scripts in `combo/`:

- `reload.sh` — reload both modules and print status and kernel log.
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
`a69c:8d84` → `a69c:8d85`), Debian testing/unstable, kernel 7.2, x86-64,
Secure Boot off.

| | |
| --- | --- |
| Wi-Fi station mode (5 GHz, 80 MHz, HE) | works |
| Scan, connect, disconnect, aborted connection attempts | works |
| Bluetooth controller, power off/on, device discovery | works |
| Modules signed by DKMS | works |
| Boot with Secure Boot enabled and the key enrolled | not tested |
| Suspend/resume | not tested |
| Bluetooth audio (A2DP/HFP), pairing | not tested |
| AP, P2P and monitor mode | not tested |
| Kernel 7.3 and newer | not tested (upstream's build fixes are included) |

The SDIO and USB variants of the driver are not changed by this fork, apart
from the `aic_btusb` fixes, which the USB package shares.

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
