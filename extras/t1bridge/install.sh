#!/bin/bash
# Touch Bar and FaceTime camera (Apple T1) for the MacBook Pro 2016/2017.
# Builds the Touch Bar and camera parts of standardagents/t1bridge from source.
# Touch ID and the Secure Enclave services are deliberately NOT installed.
# Normally run by scripts/install-drivers.sh, which installs the build tools first.
#
# Usage: sudo ./install.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO=https://github.com/standardagents/t1bridge.git
COMMIT=9644ebb95e9be37bf77ca9d020c43cd31749c09d   # v0.1.11, tested on MacBookPro13,2
VER=0.1.11
RUST_MIN=1.88
MOD=t1bridge-dkms/$VER
K="$(uname -r)"

[ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
WHO="${SUDO_USER:-}"
[ -n "$WHO" ] && [ "$WHO" != root ] || { echo "run with sudo from your normal account"; exit 1; }

# Compile as the normal user; only the install steps need root.
BUILD="$(sudo -u "$WHO" mktemp -d /var/tmp/t1bridge.XXXXXX)"
trap 'rm -rf "$BUILD"' EXIT
as_user() { sudo -H -u "$WHO" env RUSTUP_HOME="$BUILD/rustup" CARGO_HOME="$BUILD/cargo" "$@"; }

as_user git clone -q "$REPO" "$BUILD/src"
as_user git -C "$BUILD/src" checkout -q "$COMMIT"
S="$BUILD/src"

rust_ok() {
    local v; v="$("$@" --version 2>/dev/null | awk '{print $2}')"
    [ -n "$v" ] && [ "$(printf '%s\n%s\n' "$RUST_MIN" "$v" | sort -V | head -n1)" = "$RUST_MIN" ]
}
if rust_ok cargo && rust_ok rustc; then
    CARGO=(cargo)
elif command -v rustup >/dev/null; then
    as_user rustup toolchain install "$RUST_MIN" --profile minimal
    CARGO=(rustup run "$RUST_MIN" cargo)
else
    echo "ERROR: Rust $RUST_MIN or newer is needed (install your distribution's cargo or rustup)"; exit 1
fi
( cd "$S"
  as_user "${CARGO[@]}" build --locked --release -p t1-touchbar-hw --bin t1-touchbar-hw --features service
  as_user "${CARGO[@]}" build --locked --release -p t1-touchbar --bin t1-touchbar )

# --- kernel modules -----------------------------------------------------------
D="/usr/src/t1bridge-dkms-$VER"
if ! dkms status "$MOD" 2>/dev/null | grep -q .; then
    rm -rf "$D"; mkdir -p "$D/kernel"
    cp -r "$S"/kernel/{t1-cfgsel,appletbdrm-t1,apple-t1-ncm,uvcvideo-t1,dkms} "$D/kernel/"
    install -m 644 "$S/kernel/dkms/dkms.conf" "$D/dkms.conf"
    dkms add "$MOD"
fi
dkms build --force "$MOD" -k "$K"
dkms install --force "$MOD" -k "$K"

# --- programs, services and device rules --------------------------------------
install -D -m 755 -t /usr/lib/t1bridge "$S"/target/release/{t1-touchbar-hw,t1-touchbar}
install -D -m 644 -t /usr/lib/systemd/system "$S"/systemd/t1-touchbar-hw.{service,socket}
install -D -m 644 "$S/systemd/user/t1-touchbar.service" /usr/lib/systemd/user/t1-touchbar.service
install -D -m 644 "$S/systemd/99-zz-t1bridge-touchbar.rules" /usr/lib/udev/rules.d/99-zz-t1bridge-touchbar.rules
install -D -m 644 "$HERE/90-t1-ncm-unmanaged.rules" /etc/udev/rules.d/90-t1-ncm-unmanaged.rules
install -D -m 644 "$HERE/t1bridge.modprobe.conf" /etc/modprobe.d/t1bridge.conf
echo t1_cfgsel > /etc/modules-load.d/t1bridge.conf

# usbmuxd (iPhone support) treats the T1 as a phone and switches its display off
# at every start. Override its rule without the T1; real iPhones are unaffected.
R=/usr/lib/udev/rules.d/39-usbmuxd.rules
if [ -f "$R" ] && grep -q '5ac/8600' "$R"; then
    { echo "# Local copy of $R without the Apple T1 (05ac:8600), which it would switch off."
      sed 's#|5ac/8600/\*##g' "$R"; } > /etc/udev/rules.d/39-usbmuxd.rules
    ! grep -v '^#' /etc/udev/rules.d/39-usbmuxd.rules | grep -q '5ac/8600' || {
        rm -f /etc/udev/rules.d/39-usbmuxd.rules
        echo "ERROR: could not take the T1 out of the usbmuxd rule"; exit 1; }
fi

# The older Touch Bar setup (extras/touchbar) fights over the same chip.
systemctl disable touchbar.service 2>/dev/null || true
[ ! -f /etc/modules-load.d/apple-touchbar.conf ] ||
    mv /etc/modules-load.d/apple-touchbar.conf /etc/modules-load.d/apple-touchbar.conf.disabled

# Without this group the Touch Bar stays dark: the display program is refused access.
getent group t1bridge >/dev/null || groupadd --system t1bridge
usermod -aG t1bridge "$WHO"

command -v restorecon >/dev/null && restorecon -RF /usr/lib/t1bridge /usr/lib/systemd /etc/udev/rules.d || true
systemctl daemon-reload
systemctl enable t1-touchbar-hw.service
systemctl --global enable t1-touchbar.service
udevadm control --reload
echo "Touch Bar and camera drivers installed for $K (active after a restart)"
