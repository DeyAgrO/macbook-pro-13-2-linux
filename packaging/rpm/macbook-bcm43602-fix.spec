Name:           macbook-bcm43602-fix
Version:        1.0.0
Release:        1%{?dist}
Summary:        WiFi fix for Broadcom BCM43602 on MacBook Pro 2016/2017
License:        MIT
URL:            https://github.com/DeyAgrO/macbook-pro-13-2-linux
BuildArch:      noarch
Requires:       zstd, python3
Recommends:     NetworkManager, iw

# Build from a checkout:  rpmbuild -bb --build-in-place \
#   --define "_sourcedir $(pwd)/../.." macbook-bcm43602-fix.spec
# or use packaging/rpm/build-rpm.sh

%description
Installs the community NVRAM calibration for the Apple Broadcom BCM43602
(brcmfmac), patches the firmware locale, disables WiFi power saving and
applies known-good brcmfmac module options. Fixes association failures
(status_code=16), weak signal, missing 5GHz and periodic disconnects on
MacBookPro13,x / 14,x running Linux.

%install
REPO=%{_sourcedir}
install -D -m 644 $REPO/firmware/brcmfmac43602-pcie.txt \
    %{buildroot}%{_datadir}/%{name}/brcmfmac43602-pcie.txt
install -D -m 755 $REPO/scripts/patch-firmware-ccode.sh \
    %{buildroot}%{_datadir}/%{name}/patch-firmware-ccode.sh
install -D -m 644 $REPO/config/modprobe.d/brcmfmac.conf \
    %{buildroot}%{_sysconfdir}/modprobe.d/brcmfmac.conf
install -D -m 644 $REPO/config/NetworkManager/conf.d/wifi-powersave.conf \
    %{buildroot}%{_sysconfdir}/NetworkManager/conf.d/wifi-powersave.conf
install -D -m 644 $REPO/config/NetworkManager/conf.d/no-mac-rand.conf \
    %{buildroot}%{_sysconfdir}/NetworkManager/conf.d/no-mac-rand.conf
install -D -m 755 $REPO/config/NetworkManager/dispatcher.d/99-wifi-txpower \
    %{buildroot}%{_sysconfdir}/NetworkManager/dispatcher.d/99-wifi-txpower

%post
FWDIR=/usr/lib/firmware/brcm
MAC=""
for iface in /sys/class/net/wl*; do
    [ -e "$iface" ] && MAC="$(cat "$iface/address")" && break
done
[ -n "$MAC" ] || MAC="02:$(od -An -N5 -tx1 /dev/urandom | tr ' ' ':' | cut -c2-15)"
sed "s/^macaddr=.*/macaddr=$MAC/" %{_datadir}/%{name}/brcmfmac43602-pcie.txt \
    > "$FWDIR/brcmfmac43602-pcie.txt"
sh %{_datadir}/%{name}/patch-firmware-ccode.sh "$FWDIR" || true
command -v dracut >/dev/null 2>&1 && dracut -f || true

%postun
if [ "$1" = 0 ]; then
    rm -f /usr/lib/firmware/brcm/brcmfmac43602-pcie.txt
    if [ -f /usr/lib/firmware/brcm/brcmfmac43602-pcie.bin.zst ]; then
        rm -f /usr/lib/firmware/brcm/brcmfmac43602-pcie.bin
    fi
    command -v dracut >/dev/null 2>&1 && dracut -f || true
fi

%files
%{_datadir}/%{name}/
%config(noreplace) %{_sysconfdir}/modprobe.d/brcmfmac.conf
%config(noreplace) %{_sysconfdir}/NetworkManager/conf.d/wifi-powersave.conf
%config(noreplace) %{_sysconfdir}/NetworkManager/conf.d/no-mac-rand.conf
%{_sysconfdir}/NetworkManager/dispatcher.d/99-wifi-txpower

%changelog
* Wed Jun 10 2026 macbook-pro-13-2-linux contributors - 1.0.0-1
- Initial release
