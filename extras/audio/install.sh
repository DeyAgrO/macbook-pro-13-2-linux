#!/bin/sh
# Speakers, headphones and microphone (Cirrus CS8409) for the MacBook Pro 2016/2017.
# Builds davidjo/snd_hda_macbookpro through DKMS. Normally run by
# scripts/install-drivers.sh, which installs the build tools first.
#
# Usage: sudo ./install.sh
set -eu

HERE="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
REPO=https://github.com/davidjo/snd_hda_macbookpro.git
COMMIT=89b22ff                             # tested on kernel 7.0, MacBookPro13,2
SRC=/usr/src/snd_hda_macbookpro
MOD=snd_hda_macbookpro/0.1
K="$(uname -r)"

[ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }

# Ubuntu's HWE kernels have no linux-source package, so fetch the sound sources
# ourselves, now and before every future kernel update. Debian and Fedora
# kernels are close to mainline: the driver downloads those sources on its own.
if grep -qiE '^(ID|ID_LIKE)=.*ubuntu' /etc/os-release; then
    install -m 755 "$HERE/stage-kernel-source.sh" /usr/local/sbin/stage-cs8409-source
    install -D -m 755 "$HERE/aa-stage-cs8409-source" /etc/kernel/postinst.d/aa-stage-cs8409-source
    /usr/local/sbin/stage-cs8409-source "$K"
fi

if dkms status "$MOD" 2>/dev/null | grep -q .; then
    # Already registered. Rebuild: after a distribution upgrade the kernel can keep
    # its version number and still reject modules built for the old one.
    dkms build --force "$MOD" -k "$K"
    dkms install --force "$MOD" -k "$K"
else
    [ -d "$SRC/.git" ] || git clone "$REPO" "$SRC"
    git -C "$SRC" checkout -q "$COMMIT" 2>/dev/null || {
        git -C "$SRC" fetch -q origin
        git -C "$SRC" checkout -q "$COMMIT"
    }
    ( cd "$SRC" && ./install.cirrus.driver.sh -i -k "$K" )
fi

[ -n "$(find "/lib/modules/$K" -path '*kernel/*' -prune -o -name 'snd-hda-codec-cs8409.ko*' -print)" ] || {
    echo "ERROR: the sound driver was not installed for kernel $K"; exit 1; }

# The driver starts with the internal microphone muted.
CARD="$(sed -n 's/^ *\([0-9]*\) \[PCH.*/\1/p' /proc/asound/cards 2>/dev/null | head -n1)"
CARD="${CARD:-0}"
amixer -c "$CARD" sset 'Internal Mic' 79% cap >/dev/null 2>&1 || true
amixer -c "$CARD" sset 'Internal Mic Boost' 50% >/dev/null 2>&1 || true
alsactl store >/dev/null 2>&1 || true
echo "sound driver installed for $K (active after a restart)"
