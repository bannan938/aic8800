# Working on this fork

## Branches

| Branch | What it is |
| --- | --- |
| `development` | **All further work happens here.** New patches, fixes for open issues, packaging changes. May be untested. |
| `main` | The latest state that was installed and tested on real hardware. Only moves forward by merging `development` after the test list below has passed. |
| `release2` | The source of release 2 (version 5.0.2). Frozen in the same way as `release1`; tags `release2.N`. |
| `release1` | The source of release 1 (version 5.0.1). Frozen: only a fix for a serious defect in that release goes here, followed by a new tag `release1.N`. |

Do not commit to `main` or a release branch directly. Start from
`development`, and open issues are the to-do list: the tracker lists every
known defect, closed ones are fixed, and #109 collects what was left and why.

## How the source is organised

The vendor sources under `src/` are never edited. Every change is a quilt
patch in `debian/patches/`, listed in `debian/patches/series`; upstream's own
patches come first, this fork's are appended.

- `combo/prepare.sh <dir>` applies the series to copies of the three driver
  directories (PCIe Wi-Fi, USB Wi-Fi, `aic_btusb`) and writes the result to
  `<dir>`.
- `combo/install.sh` builds and installs that through DKMS on the machine it
  runs on, with a rollback if Wi-Fi does not come back.
- `packaging/build.sh deb|rpm|generic <outdir>` makes the release packages.

To change the driver: run `prepare.sh` into a scratch directory, keep one
pristine copy and edit a second, build the edited copy against your kernel
(`make -C /lib/modules/$(uname -r)/build M=$PWD/PCIE modules`), and turn the
difference into a new patch with a DEP-3 header (`Description:`, `Author:`,
`Forwarded: no`), appended to `series`. Then check that `prepare.sh` from a
clean tree reproduces exactly what you tested. Several source files have CRLF
line endings; a patch must carry the line endings of the file it changes.

## Before something moves from `development` to `main`

On an AIC8800D80 PCIe card (the only hardware this fork is tested on):

1. `combo/install.sh` succeeds, both modules load, Wi-Fi connects.
2. A 100 MB download completes with the right checksum; throughput has not
   dropped.
3. Scan, disconnect/connect, radio off/on, `combo/reload.sh`.
4. Bluetooth: controller present and bound to `aic_btusb`; with a headset
   A2DP and HFP (CVSD and mSBC).
5. Two real suspend/resume cycles (`combo/pm-debug/pm-debug.sh setup`, then
   `real`): Wi-Fi and Bluetooth come back.
6. `iw reg get` shows the configured domain.
7. No `BUG`, `WARNING` or call trace in the kernel log.
8. The module builds on every kernel version the README claims.

State in the commit message and in the issue what was tested and what was
not. "Builds" is not "works": a change that could only be compiled says so.

## Things that were learned the hard way

- The vendor's suspend/resume callbacks hang the machine and can leave the
  card answering as `a69c:8820` until a full power-off. Do not re-enable them
  (`suspend_detach=0`) without `combo/pm-debug` armed.
- Do not hold the wiphy mutex around unregistering an interface that is up.
- The generic `btusb` also matches the card's Bluetooth function; tests made
  while it is bound say nothing about `aic_btusb`.
- The firmware is a closed binary. A change that depends on what a firmware
  message means needs a hardware test, not a guess.

## Releases

A release is a branch `releaseN` cut from `main` and a tag `releaseN` (or
`releaseN.M`) on it. Pushing the tag runs the "Combo DKMS packages" workflow,
which builds the packages, installs each in a container of its distribution,
checks that DKMS built the modules, and attaches them to the GitHub release.
Bump `PACKAGE_VERSION` in `combo/dkms.conf` first.
