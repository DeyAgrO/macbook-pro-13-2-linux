#!/bin/sh
# stage-kernel-source.sh — stage the kernel `sound/hda` source tree that the
# snd_hda_macbookpro (cs8409) DKMS module needs to build on Ubuntu **HWE**
# kernels.
#
# WHY THIS EXISTS
#   davidjo/snd_hda_macbookpro's DKMS PRE_BUILD extracts the codec source from
#   /usr/src/linux-source-<ver>.tar.bz2. Ubuntu ships NO linux-source package
#   for HWE kernels, and cdn.kernel.org is unreachable from some networks (this
#   machine gets 403/404). So we fetch just the `sound/hda` subtree from the
#   GitHub torvalds/linux mirror (raw.githubusercontent.com — NOT kernel.org)
#   at the matching tag and repackage it in the exact layout DKMS expects:
#
#       linux-source-<kv>/sound/hda/...
#
#   The davidjo installer runs:  tar --strip-components=2 -xf \
#       /usr/src/linux-source-<kv>.tar.bz2 --directory=build/ \
#       linux-source-<kv>/sound/hda
#   so the internal top path MUST be linux-source-<kv>/sound/hda/... .
#
# USAGE
#   ./stage-kernel-source.sh [kernel-uname]     # default: uname -r
#   FORCE=1 ./stage-kernel-source.sh            # rebuild even if present
#   DEST_DIR=/somewhere ./stage-kernel-source.sh <ver>   # test into another dir
#
# Idempotent: if a valid tarball already exists it does nothing (unless FORCE=1).
# Exits non-zero on genuine failure when run directly; the kernel postinst hook
# wrapper (aa-stage-cs8409-source) swallows that so it can never block a kernel
# install.
#
# Refs: davidjo/snd_hda_macbookpro#168, Dunedan/mbp-2016-linux#209
set -eu

REPO="torvalds/linux"
UNAME="${1:-$(uname -r)}"
KV=$(echo "$UNAME" | cut -d- -f1)          # e.g. 6.17.0
MAJ=$(echo "$KV" | cut -d. -f1)            # 6
MIN=$(echo "$KV" | cut -d. -f2)            # 17
PATCHLVL=$(echo "$KV" | cut -d. -f3)       # 0
DEST_DIR="${DEST_DIR:-/usr/src}"
OUT="${DEST_DIR}/linux-source-${KV}.tar.bz2"
MARKER="sound/hda/codecs/cirrus/cs8409.c"  # sanity: the file the driver patches

log() { echo "[stage-cs8409] $*"; }

# --- idempotency -----------------------------------------------------------
if [ "${FORCE:-0}" != "1" ] && [ -f "$OUT" ] && \
   tar tjf "$OUT" 2>/dev/null | grep -q "$MARKER"; then
    log "already staged and valid: $OUT (set FORCE=1 to rebuild)"
    exit 0
fi

command -v curl >/dev/null 2>&1 || { log "ERROR: curl not found"; exit 1; }

# --- pick an upstream tag --------------------------------------------------
# The torvalds mirror carries mainline + rc tags only (stable point releases
# live in the stable tree). Ubuntu's trailing ".0" is an ABI number, not an
# upstream patchlevel, so v<maj>.<min> is what we want for 6.17.0-XX kernels.
# Still try a specific patchlevel first for non-Ubuntu callers, then fall back.
if [ -z "$PATCHLVL" ] || [ "$PATCHLVL" = "0" ]; then
    TAGS="v${MAJ}.${MIN}"
else
    TAGS="v${MAJ}.${MIN}.${PATCHLVL} v${MAJ}.${MIN}"
fi

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

TAG_OK=""
for TAG in $TAGS; do
    log "trying upstream tag $TAG ..."
    if curl -fsSL --retry 3 --retry-delay 2 \
        "https://api.github.com/repos/${REPO}/git/trees/${TAG}:sound/hda?recursive=1" \
        -o "$TMP/tree.json"; then
        TAG_OK="$TAG"; break
    fi
done
[ -n "$TAG_OK" ] || { log "ERROR: could not fetch sound/hda tree for any of: $TAGS"; exit 1; }

# --- list blob paths (files only, not the tree/dir entries) ----------------
if command -v python3 >/dev/null 2>&1; then
    python3 - "$TMP/tree.json" > "$TMP/paths" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
for e in d.get("tree", []):
    if e.get("type") == "blob":
        print(e["path"])
PY
else
    # Fallback: pull "path" values that are immediately followed by a blob type.
    # (grep/sed only — good enough for the flat, well-formed GitHub tree JSON.)
    tr -d '\n' < "$TMP/tree.json" \
      | grep -oE '"path": *"[^"]*"[^}]*"type": *"blob"' \
      | sed -E 's/"path": *"([^"]*)".*/\1/' > "$TMP/paths"
fi

COUNT=$(wc -l < "$TMP/paths" | tr -d ' ')
[ "$COUNT" -gt 0 ] || { log "ERROR: no blob paths parsed from tree JSON"; exit 1; }
log "tag $TAG_OK: $COUNT files to fetch"

# --- download each blob from the raw mirror --------------------------------
STAGE="$TMP/linux-source-${KV}/sound/hda"
mkdir -p "$STAGE"
n=0
while IFS= read -r p; do
    [ -n "$p" ] || continue
    dest="$STAGE/$p"
    mkdir -p "$(dirname "$dest")"
    curl -fsSL --retry 3 --retry-delay 2 \
        "https://raw.githubusercontent.com/${REPO}/${TAG_OK}/sound/hda/$p" -o "$dest" \
        || { log "ERROR: failed to download sound/hda/$p"; exit 1; }
    n=$((n + 1))
done < "$TMP/paths"
log "downloaded $n/$COUNT files"

[ -f "$STAGE/codecs/cirrus/cs8409.c" ] || { log "ERROR: cs8409.c missing after fetch"; exit 1; }

# --- package (atomic install) ----------------------------------------------
mkdir -p "$DEST_DIR"
TARTMP="$TMP/out.tar.bz2"
tar cjf "$TARTMP" -C "$TMP" "linux-source-${KV}"
tar tjf "$TARTMP" | grep -q "$MARKER" || { log "ERROR: sanity check on new tarball failed"; exit 1; }
mv -f "$TARTMP" "$OUT"
log "staged $OUT (tag $TAG_OK, $n files)"
