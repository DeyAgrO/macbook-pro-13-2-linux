#!/bin/sh
# Patch the country code embedded in the Broadcom BCM43602 firmware blob.
#
# Apple units ship with the OEM locale "ccode=X0 / regrev=15" baked into the
# blob's default NVRAM. The generic linux-firmware build has no regulatory
# data for "X0", which cripples transmit power and hides channels. This
# rewrites it to the worldwide default "ccode=0 / regrev=0".
#
# The replacement is done by searching for the string (not fixed offsets), so
# it keeps working if the blob layout shifts between linux-firmware releases.
#
# Usage: patch-firmware-ccode.sh [firmware-dir]   (default: /usr/lib/firmware/brcm)
set -eu

FWDIR="${1:-/usr/lib/firmware/brcm}"
BIN="$FWDIR/brcmfmac43602-pcie.bin"
ZST="$BIN.zst"

if [ ! -f "$BIN" ]; then
    if [ -f "$ZST" ]; then
        zstd -d -k -f "$ZST" -o "$BIN.tmp"
        mv "$BIN.tmp" "$BIN"
    else
        echo "error: $BIN(.zst) not found — is linux-firmware installed?" >&2
        exit 1
    fi
fi

python3 - "$BIN" <<'EOF'
import sys

path = sys.argv[1]
with open(path, "rb") as f:
    blob = f.read()

# Same byte length on both sides so no offsets shift.
old = b"ccode=X0\x00regrev=15\x00"
new = b"ccode=0\x00\x00regrev=0\x00\x00"
assert len(old) == len(new)

if new in blob:
    print("already patched, nothing to do")
elif old in blob:
    with open(path, "wb") as f:
        f.write(blob.replace(old, new))
    print("patched ccode=X0 -> ccode=0 (%d occurrence(s))" % blob.count(old))
else:
    print("warning: ccode=X0 pattern not found; blob unchanged "
          "(different firmware version, or not an Apple-locale blob)")
EOF
