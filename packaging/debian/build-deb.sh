#!/bin/sh
# Build macbook-bcm43602-fix.deb (no debhelper needed, plain dpkg-deb).
# Usage: ./build-deb.sh [version]    — output lands in dist/
set -eu

VERSION="${1:-1.0.0}"
HERE="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
REPO="$HERE/../.."
OUT="$REPO/dist"
PKG="$OUT/macbook-bcm43602-fix_${VERSION}_all"

rm -rf "$PKG"
mkdir -p "$PKG/DEBIAN" \
         "$PKG/usr/share/macbook-bcm43602-fix" \
         "$PKG/etc/modprobe.d" \
         "$PKG/etc/NetworkManager/conf.d" \
         "$PKG/etc/NetworkManager/dispatcher.d"

install -m 644 "$REPO/firmware/brcmfmac43602-pcie.txt" "$PKG/usr/share/macbook-bcm43602-fix/"
install -m 755 "$REPO/scripts/patch-firmware-ccode.sh" "$PKG/usr/share/macbook-bcm43602-fix/"
install -m 644 "$REPO/config/modprobe.d/brcmfmac.conf" "$PKG/etc/modprobe.d/"
install -m 644 "$REPO/config/NetworkManager/conf.d/"*.conf "$PKG/etc/NetworkManager/conf.d/"
install -m 755 "$REPO/config/NetworkManager/dispatcher.d/99-wifi-txpower" "$PKG/etc/NetworkManager/dispatcher.d/"

cat > "$PKG/DEBIAN/control" <<EOF
Package: macbook-bcm43602-fix
Version: $VERSION
Section: kernel
Priority: optional
Architecture: all
Depends: zstd, python3
Recommends: network-manager, iw
Maintainer: macbook-pro-13-2-linux contributors
Homepage: https://github.com/DeyAgrO/macbook-pro-13-2-linux
Description: WiFi fix for Broadcom BCM43602 on MacBook Pro 2016/2017
 Installs the community NVRAM calibration for the Apple BCM43602
 (brcmfmac), patches the firmware locale, disables WiFi power saving
 and applies known-good brcmfmac module options. Fixes association
 failures (status_code=16), weak signal, missing 5GHz and periodic
 disconnects on MacBookPro13,x / 14,x running Linux.
EOF

cat > "$PKG/DEBIAN/conffiles" <<EOF
/etc/modprobe.d/brcmfmac.conf
/etc/NetworkManager/conf.d/wifi-powersave.conf
/etc/NetworkManager/conf.d/no-mac-rand.conf
EOF

cat > "$PKG/DEBIAN/postinst" <<'EOF'
#!/bin/sh
set -e
SHARE=/usr/share/macbook-bcm43602-fix
FWDIR=/usr/lib/firmware/brcm

MAC=""
for iface in /sys/class/net/wl*; do
    [ -e "$iface" ] && MAC="$(cat "$iface/address")" && break
done
[ -n "$MAC" ] || MAC="02:$(od -An -N5 -tx1 /dev/urandom | tr ' ' ':' | cut -c2-15)"

sed "s/^macaddr=.*/macaddr=$MAC/" "$SHARE/brcmfmac43602-pcie.txt" \
    > "$FWDIR/brcmfmac43602-pcie.txt"
sh "$SHARE/patch-firmware-ccode.sh" "$FWDIR" || true

command -v update-initramfs >/dev/null 2>&1 && update-initramfs -u || true
echo "macbook-bcm43602-fix: installed (macaddr=$MAC). Reboot, then if your"
echo "router uses WPA2/WPA3 mixed mode run:"
echo "  nmcli connection modify <wifi-name> 802-11-wireless-security.pmf disable"
EOF
chmod 755 "$PKG/DEBIAN/postinst"

cat > "$PKG/DEBIAN/postrm" <<'EOF'
#!/bin/sh
set -e
if [ "$1" = "remove" ] || [ "$1" = "purge" ]; then
    rm -f /usr/lib/firmware/brcm/brcmfmac43602-pcie.txt
    if [ -f /usr/lib/firmware/brcm/brcmfmac43602-pcie.bin.zst ]; then
        rm -f /usr/lib/firmware/brcm/brcmfmac43602-pcie.bin
    fi
    command -v update-initramfs >/dev/null 2>&1 && update-initramfs -u || true
fi
EOF
chmod 755 "$PKG/DEBIAN/postrm"

dpkg-deb --build --root-owner-group "$PKG" "$OUT/macbook-bcm43602-fix_${VERSION}_all.deb"
rm -rf "$PKG"
echo "built: $OUT/macbook-bcm43602-fix_${VERSION}_all.deb"
