#!/bin/sh
# Touch Bar (T1 / iBridge) setup for MacBook Pro 2016-2017 on Linux.
# Builds parport0/mbp-t1-touchbar-driver via DKMS and installs the attach
# service. Run as root from this directory:  sudo ./install.sh
set -eu

HERE="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
SRC=/usr/src/mbp-t1-touchbar-driver-1.0

[ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }

# 1. fetch driver source and our DKMS recipe
if [ ! -d "$SRC" ]; then
    git clone --depth 1 https://github.com/parport0/mbp-t1-touchbar-driver "$SRC"
    rm -rf "$SRC/.git"
fi
install -m 644 "$HERE/dkms.conf" "$SRC/dkms.conf"

# 2. build + install for the running kernel (auto-rebuilds on kernel updates)
dkms add -m mbp-t1-touchbar-driver -v 1.0 2>/dev/null || true
dkms build -m mbp-t1-touchbar-driver -v 1.0
dkms install -m mbp-t1-touchbar-driver -v 1.0

# 3. module options, autoload, attach service
install -m 644 "$HERE/apple-touchbar.conf" /etc/modprobe.d/apple-touchbar.conf
printf 'apple-ibridge\napple-ib-tb\napple-ib-als\n' > /etc/modules-load.d/apple-touchbar.conf
install -m 755 "$HERE/touchbar-attach" /usr/local/sbin/touchbar-attach
install -m 644 "$HERE/touchbar.service" /etc/systemd/system/touchbar.service
systemctl daemon-reload
systemctl enable touchbar.service

# 4. initramfs
if command -v update-initramfs >/dev/null 2>&1; then update-initramfs -u
elif command -v dracut >/dev/null 2>&1; then dracut -f
elif command -v mkinitcpio >/dev/null 2>&1; then mkinitcpio -P
fi

echo
echo "Done. IMPORTANT: if 'lsusb' shows 'Apple Mobile Device [Recovery Mode]'"
echo "(05ac:1281) instead of 'iBridge' (05ac:8600), the T1 chip needs a FULL"
echo "POWER-OFF (not a reboot) to recover. Shut down, wait 15 seconds, boot."
