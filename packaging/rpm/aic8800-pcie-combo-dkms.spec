# Built by packaging/build.sh rpm, which passes pkgver and pkgrel and puts a
# tarball of the payload tree into SOURCES. Works on Fedora and openSUSE.
%global pkg aic8800-pcie-combo
%global debug_package %{nil}
%global __os_install_post %{nil}
%global __brp_mangle_shebangs %{nil}
%define _binaries_in_noarch_packages_terminate_build 0

Name:           %{pkg}-dkms
Version:        %{pkgver}
Release:        %{pkgrel}%{?dist}
Summary:        Wi-Fi and Bluetooth for AIC8800 PCIe cards and USB dongles (DKMS)
License:        GPL-2.0-only AND GPL-3.0-only AND LicenseRef-Proprietary-Firmware
URL:            https://github.com/bannan938/aic8800
Source0:        %{pkg}-%{version}.tar.gz
BuildArch:      noarch
AutoReqProv:    no

Requires:       dkms
Requires:       gcc
Requires:       make
%if 0%{?suse_version}
Requires:       kmod
Recommends:     kernel-default-devel
Recommends:     eject
Recommends:     iw
%else
Requires:       kmod
Requires:       kernel-devel
Recommends:     eject
Recommends:     iw
%endif
Requires(post): dkms
Requires(preun): dkms

%description
Kernel modules for AIC8800D80 PCIe combo cards (Wi-Fi a69c:8d80 with its
Bluetooth function a69c:8d85) and AIC8800 USB dongles, built by DKMS for
every installed kernel, together with the firmware they load.

Based on the vendor driver as packaged by Radxa, with fixes for suspend,
regulatory domains, Bluetooth audio and a large number of defects found in
review.

%prep
%setup -q -n %{pkg}-%{version}

%build

%install
mkdir -p %{buildroot}
cp -a usr %{buildroot}/

%post
/usr/share/%{pkg}/pkg-helper.sh install %{version} || :

%preun
# on upgrade the new package's %%post has taken over already
if [ "$1" = 0 ]; then
	/usr/share/%{pkg}/pkg-helper.sh remove %{version} || :
fi

%files
/usr/src/%{pkg}-%{version}
/usr/lib/firmware/aic8800_fw
/usr/lib/modprobe.d/%{pkg}.conf
/usr/lib/udev/rules.d/70-%{pkg}.rules
/usr/lib/modules-load.d/%{pkg}.conf
/usr/share/%{pkg}
%doc /usr/share/doc/%{pkg}
