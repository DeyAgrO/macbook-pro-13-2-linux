#!/bin/sh
# Revert everything install.sh changed and restore the stock firmware.
set -eu
[ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }

rm -f /usr/lib/firmware/brcm/brcmfmac43602-pcie.txt
# the stock blob still exists as .zst; remove our patched uncompressed copy
if [ -f /usr/lib/firmware/brcm/brcmfmac43602-pcie.bin.zst ]; then
    rm -f /usr/lib/firmware/brcm/brcmfmac43602-pcie.bin
fi
rm -f /etc/modprobe.d/brcmfmac.conf /etc/modprobe.d/cfg80211.conf
rm -f /etc/NetworkManager/conf.d/wifi-powersave.conf \
      /etc/NetworkManager/conf.d/no-mac-rand.conf \
      /etc/NetworkManager/dispatcher.d/99-wifi-txpower

if command -v update-initramfs >/dev/null 2>&1; then update-initramfs -u
elif command -v dracut >/dev/null 2>&1; then dracut -f
elif command -v mkinitcpio >/dev/null 2>&1; then mkinitcpio -P
fi

echo "Reverted. Reload the driver or reboot."
