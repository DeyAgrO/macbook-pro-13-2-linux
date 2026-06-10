#!/bin/sh
# Build macbook-bcm43602-fix.rpm — output lands in dist/
set -eu
HERE="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
REPO="$HERE/../.."
mkdir -p "$REPO/dist"
rpmbuild -bb \
    --define "_sourcedir $REPO" \
    --define "_rpmdir $REPO/dist" \
    --define "_topdir $REPO/dist/.rpmbuild" \
    "$HERE/macbook-bcm43602-fix.spec"
find "$REPO/dist" -name '*.rpm' -exec mv {} "$REPO/dist/" \; 2>/dev/null || true
rm -rf "$REPO/dist/.rpmbuild" "$REPO/dist/noarch"
echo "built:"; ls "$REPO"/dist/*.rpm
