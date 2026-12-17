#!/usr/bin/env bash
# Install Qualcomm firmware extracted by collect-tw220-firmware.ps1 into a Linux rootfs.
# Explicitly excludes qccdsp8280.mbn (starting CDSP hangs/resets the TW220).
# Usage: sudo bash firmware/install-firmware.sh <extracted-fw-dir> [rootfs]
set -euo pipefail

SRC=${1:?usage: $0 <extracted-fw-dir> [rootfs]}
ROOTFS=${2:-/}
ROOTFS=${ROOTFS%/}
[ -n "$ROOTFS" ] || ROOTFS=""

[ -d "$SRC" ] || { echo "firmware dir not found: $SRC" >&2; exit 1; }
if [ -z "$ROOTFS" ] && [ "$(id -u)" != 0 ]; then
	echo "run as root (or pass a writable rootfs dir)" >&2
	exit 1
fi

if [ -d "$ROOTFS/usr/lib/firmware" ] || [ -L "$ROOTFS/lib" ]; then
	FWBASE="$ROOTFS/usr/lib/firmware"
elif [ -d "$ROOTFS/lib/firmware" ]; then
	FWBASE="$ROOTFS/lib/firmware"
else
	FWBASE="$ROOTFS/usr/lib/firmware"
fi

DST="$FWBASE/qcom/sc8280xp/Ntmer/tw220"
mkdir -p "$DST"

installed=0
for f in "$SRC"/*.mbn "$SRC"/*.jsn; do
	[ -e "$f" ] || continue
	base=$(basename "$f")
	case "$base" in
		qccdsp8280.mbn)
			echo "skip  $base (starting CDSP triggers a watchdog reset on TW220)"
			continue
			;;
	esac
	install -m644 "$f" "$DST/$base"
	echo "ok    $DST/$base"
	installed=$((installed + 1))
done

rm -f "$DST/qccdsp8280.mbn"
[ "$installed" -gt 0 ] || { echo "ERROR: no .mbn or .jsn files found in $SRC" >&2; exit 1; }
