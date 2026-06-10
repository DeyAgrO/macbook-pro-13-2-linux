#!/bin/sh
# Universal installer for the BCM43602 WiFi fix on MacBook Pro 2016/2017.
# Works on any distro with NetworkManager + linux-firmware (Debian/Ubuntu,
# Fedora, Arch, openSUSE, ...). Run as root:
#
#   sudo ./scripts/install.sh [--country XX] [--mac aa:bb:cc:dd:ee:ff]
#
#   --country XX   set the cfg80211 regulatory domain (e.g. FR, DE, US).
#                  Strongly recommended: unlocks the correct channels and
#                  TX power limits for your location.
#   --mac ...      MAC address to bake into the NVRAM. Defaults to the
#                  current address of your wifi interface, or a random
#                  locally-administered one if none is found.
set -eu

REPO_DIR="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
FWDIR="/usr/lib/firmware/brcm"
COUNTRY=""
MAC=""

while [ $# -gt 0 ]; do
    case "$1" in
        --country) COUNTRY="$2"; shift 2 ;;
        --mac)     MAC="$2"; shift 2 ;;
        *) echo "unknown option: $1" >&2; exit 1 ;;
    esac
done

[ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }

# --- 1. MAC address for the NVRAM -----------------------------------------
if [ -z "$MAC" ]; then
    for iface in /sys/class/net/wl*; do
        [ -e "$iface" ] && MAC="$(cat "$iface/address")" && break
    done
fi
if [ -z "$MAC" ]; then
    # random locally-administered address
    MAC="$(od -An -N5 -tx1 /dev/urandom | tr ' ' ':' | cut -c2-15)"
    MAC="02:$MAC"
fi
echo "using macaddr=$MAC"

# --- 2. NVRAM calibration file ---------------------------------------------
sed "s/^macaddr=.*/macaddr=$MAC/" "$REPO_DIR/firmware/brcmfmac43602-pcie.txt" \
    > "$FWDIR/brcmfmac43602-pcie.txt"
echo "installed $FWDIR/brcmfmac43602-pcie.txt"

# --- 3. Patch the firmware blob country code --------------------------------
sh "$REPO_DIR/scripts/patch-firmware-ccode.sh" "$FWDIR"

# --- 4. Module options -------------------------------------------------------
install -m 644 "$REPO_DIR/config/modprobe.d/brcmfmac.conf" /etc/modprobe.d/brcmfmac.conf
if [ -n "$COUNTRY" ]; then
    printf 'options cfg80211 ieee80211_regdom=%s\n' "$COUNTRY" > /etc/modprobe.d/cfg80211.conf
    command -v iw >/dev/null 2>&1 && iw reg set "$COUNTRY" || true
    echo "regulatory domain set to $COUNTRY"
fi

# --- 5. NetworkManager tweaks ------------------------------------------------
if [ -d /etc/NetworkManager ]; then
    install -m 644 "$REPO_DIR/config/NetworkManager/conf.d/"*.conf /etc/NetworkManager/conf.d/
    install -m 755 "$REPO_DIR/config/NetworkManager/dispatcher.d/99-wifi-txpower" \
        /etc/NetworkManager/dispatcher.d/99-wifi-txpower
fi

# --- 6. Refresh initramfs so early boot uses the new firmware ----------------
if command -v update-initramfs >/dev/null 2>&1; then update-initramfs -u
elif command -v dracut >/dev/null 2>&1; then dracut -f
elif command -v mkinitcpio >/dev/null 2>&1; then mkinitcpio -P
fi

# --- 7. Reload the driver -----------------------------------------------------
modprobe -r brcmfmac_wcc brcmfmac brcmutil 2>/dev/null || true
sleep 2
modprobe brcmfmac
command -v systemctl >/dev/null 2>&1 && systemctl try-restart NetworkManager || true

echo
echo "Done. If your router uses WPA2/WPA3 mixed mode, also disable PMF on"
echo "your connection profile:"
echo "  nmcli connection modify <name> 802-11-wireless-security.pmf disable"
