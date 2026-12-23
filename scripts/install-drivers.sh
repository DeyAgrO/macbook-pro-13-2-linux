#!/bin/bash
# Install every hardware driver a MacBook Pro 2016/2017 (Touch Bar) needs on Linux:
#
#   wifi       Broadcom BCM43602 calibration and settings
#   audio      speakers, headphones and microphone (Cirrus CS8409)
#   touchbar   Touch Bar and FaceTime camera (Apple T1)
#   touchpad   tap to click and two-finger right click (X11 sessions)
#   keyboard   keyboard backlight, and keyboard/touchpad drivers at early boot
#
# Works on Debian-based (Debian, Ubuntu, Lubuntu, Mint...) and Fedora-based systems.
# Safe to run again, for example after a distribution upgrade.
#
#   sudo ./scripts/install-drivers.sh --country FR
#
#   --country XX    Wi-Fi country code (FR, DE, US...). Recommended.
#   --only LIST     install only these parts, e.g. --only audio,touchbar
#   --skip LIST     install everything except these parts
#   --dry-run       show what would be done and change nothing
#   --force         run on a Mac model this script does not know
#
# Touch ID is not included.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ALL=(wifi audio touchbar touchpad keyboard)
ONLY="" SKIP="" COUNTRY="" DRY=0 FORCE=0
K="$(uname -r)"

usage() { sed -n '2,/^set -euo/{/^set/d;s/^# \{0,1\}//;p}' "${BASH_SOURCE[0]}"; }
say()   { printf '\n\033[1;34m==>\033[0m %s\n' "$*"; }
die()   { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }
run()   { if [ "$DRY" = 1 ]; then printf '  would run: %s\n' "$*"; else "$@"; fi; }

check_parts() {
    local p; for p in ${1//,/ }; do
        [[ " ${ALL[*]} " == *" $p "* ]] || die "unknown part '$p' (choose from: ${ALL[*]})"
    done
}

while [ $# -gt 0 ]; do
    case "$1" in
        --country|--only|--skip) [ $# -ge 2 ] || die "$1 needs a value" ;;&
        --country) COUNTRY="$2"; [[ "$COUNTRY" =~ ^[A-Z]{2}$ ]] || die "--country needs two capital letters, e.g. FR"; shift 2 ;;
        --only)    ONLY="$2"; check_parts "$ONLY"; shift 2 ;;
        --skip)    SKIP="$2"; check_parts "$SKIP"; shift 2 ;;
        --dry-run) DRY=1; shift ;;
        --force)   FORCE=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown option: $1 (see --help)" ;;
    esac
done

wanted() {
    [ -z "$ONLY" ] || [[ ",$ONLY," == *",$1,"* ]] || return 1
    [[ ",$SKIP," != *",$1,"* ]]
}

# --- checks -------------------------------------------------------------------
if [ "$DRY" = 0 ]; then
    [ "$(id -u)" = 0 ] || die "run with sudo"
    [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != root ] || die "run with sudo from your normal account, not as root"
fi

MODEL="$(cat /sys/class/dmi/id/product_name 2>/dev/null || true)"
case "$MODEL" in
    MacBookPro13,[23]|MacBookPro14,[23]) ;;
    *) [ "$FORCE" = 1 ] || die "this is '${MODEL:-unknown}', not a 2016/2017 Touch Bar MacBook Pro (--force to continue)" ;;
esac

# shellcheck disable=SC1091
OS_IDS=" $(. /etc/os-release; echo "$ID ${ID_LIKE:-}") "
case "$OS_IDS" in
    *" debian "*|*" ubuntu "*) FAMILY=debian ;;
    *" fedora "*)              FAMILY=fedora ;;
    *) die "only Debian-based and Fedora-based systems are supported" ;;
esac
say "$MODEL, $FAMILY-based system, kernel $K"

# --- build tools --------------------------------------------------------------
version_ok() { [ "$(printf '1.88\n%s\n' "$1" | sort -V | head -n1)" = 1.88 ]; }

install_packages() {
    local pkgs=() rust=(cargo) cand
    if [ "$FAMILY" = debian ]; then
        run apt-get update
        pkgs=(dkms build-essential "linux-headers-$K" git curl wget patch bzip2 xz-utils python3)
        if wanted audio; then pkgs+=(alsa-utils); fi
        if wanted touchbar; then
            # Older releases package a Rust that is too old: use rustup there.
            cand="$(apt-cache policy cargo | awk '/Candidate:/{print $2}')"
            version_ok "${cand:-0}" || rust=(rustup)
            command -v cargo >/dev/null || command -v rustup >/dev/null || pkgs+=("${rust[@]}")
            pkgs+=(pkg-config libsystemd-dev)
        fi
        run env DEBIAN_FRONTEND=noninteractive apt-get install -y "${pkgs[@]}"
    else
        pkgs=(dkms gcc make "kernel-devel-$K" git curl wget patch bzip2 xz python3)
        if wanted audio; then pkgs+=(alsa-utils); fi
        if wanted touchbar; then
            command -v cargo >/dev/null || command -v rustup >/dev/null || pkgs+=(cargo rust)
            pkgs+=(pkgconf-pkg-config systemd-devel)
        fi
        run dnf install -y "${pkgs[@]}"
    fi
}

# --- parts --------------------------------------------------------------------
part_wifi() {
    lspci -n 2>/dev/null | grep -qi '14e4:43ba' || { echo "no BCM43602 Wi-Fi chip found, skipped"; return 0; }
    run sh "$REPO_DIR/scripts/install.sh" ${COUNTRY:+--country "$COUNTRY"}
}
part_audio()    { run sh "$REPO_DIR/extras/audio/install.sh"; }
part_touchbar() { run bash "$REPO_DIR/extras/t1bridge/install.sh"; }
part_touchpad() {
    run install -D -m 644 "$REPO_DIR/extras/touchpad/30-apple-trackpad.conf" /etc/X11/xorg.conf.d/30-apple-trackpad.conf
}
part_keyboard() {
    run install -D -m 644 "$REPO_DIR/extras/keyboard-backlight/99-kbd-backlight.rules" /etc/udev/rules.d/99-kbd-backlight.rules
}

# Early-boot drivers: the built-in keyboard (to type a disk password) and the
# module that puts the T1 chip into Touch Bar mode before anything else claims it.
refresh_boot_image() {
    local mods=() m f
    if wanted keyboard; then mods+=(applespi intel_lpss_pci spi_pxa2xx_platform); fi
    if wanted touchbar; then mods+=(t1_cfgsel); fi
    [ ${#mods[@]} -gt 0 ] || wanted audio || return 0
    say "Boot image"
    if [ ${#mods[@]} -gt 0 ]; then
        if command -v dracut >/dev/null; then
            f=/etc/dracut.conf.d/macbook-drivers.conf
            if [ "$DRY" = 1 ]; then echo "  would add to $f: ${mods[*]}"; else
                mkdir -p "${f%/*}"
                for m in "${mods[@]}"; do
                    grep -qsF "add_drivers+=\" $m \"" "$f" || echo "add_drivers+=\" $m \"" >> "$f"
                done
            fi
        elif [ -d /etc/initramfs-tools ]; then
            f=/etc/initramfs-tools/modules
            if [ "$DRY" = 1 ]; then echo "  would add to $f: ${mods[*]}"; else
                for m in "${mods[@]}"; do grep -qxsF "$m" "$f" || echo "$m" >> "$f"; done
            fi
        fi
    fi
    if command -v update-initramfs >/dev/null; then run update-initramfs -u -k "$K"
    else run dracut --force --kver "$K"; fi
}

# --- run ----------------------------------------------------------------------
if wanted audio || wanted touchbar; then
    say "Build tools"
    install_packages
fi

FAILED=()
# The Wi-Fi part restarts the network, so it goes last.
for p in audio touchbar touchpad keyboard wifi; do
    wanted "$p" || continue
    say "Part: $p"
    # "set -e" is off inside a condition, so each part reports its own failure.
    if ! "part_$p"; then FAILED+=("$p"); echo "part '$p' failed, continuing with the rest"; fi
done
refresh_boot_image || FAILED+=("boot image")

if [ ${#FAILED[@]} -gt 0 ]; then
    die "these parts failed: ${FAILED[*]}. The messages above say why. Fix that, then run this again with --only"
fi
if [ "$DRY" = 1 ]; then say "Dry run finished, nothing was changed"; else
    say "All done. Restart to start using the drivers."
    echo "If the Touch Bar stays dark, shut down completely, wait 15 seconds and start again."
fi
