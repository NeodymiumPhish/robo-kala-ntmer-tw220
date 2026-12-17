#!/usr/bin/env bash
# Install DMI-matched ALSA UCM2 files and the TW220 AudioReach topology symlink.
# Usage: sudo bash alsa-ucm-conf/install-ucm.sh [rootfs]
set -euo pipefail

ROOTFS=${1:-/}
ROOTFS=${ROOTFS%/}
[ -n "$ROOTFS" ] || ROOTFS=""
HERE=$(cd "$(dirname "$0")" && pwd)

if [ -z "$ROOTFS" ] && [ "$(id -u)" != 0 ]; then
	echo "run as root (or pass a writable rootfs dir)" >&2
	exit 1
fi

UCM_BASE="$ROOTFS/usr/share/alsa/ucm2"
UCM_DIR="$UCM_BASE/Qualcomm/sc8280xp"
CONFD_DIR="$UCM_BASE/conf.d/sc8280xp"

mkdir -p "$UCM_DIR" "$CONFD_DIR"
if [ -f "$UCM_DIR/sc8280xp.conf" ] && [ ! -f "$UCM_DIR/sc8280xp.conf.orig" ] && ! grep -q "NTMERTW220" "$UCM_DIR/sc8280xp.conf"; then
	cp -a "$UCM_DIR/sc8280xp.conf" "$UCM_DIR/sc8280xp.conf.orig"
fi

install -m644 "$HERE/sc8280xp.conf" "$UCM_DIR/sc8280xp.conf"
install -m644 "$HERE/NTMER-TW220.conf" "$UCM_DIR/NTMER-TW220.conf"
install -m644 "$HERE/NTMER-TW220-HiFi.conf" "$UCM_DIR/NTMER-TW220-HiFi.conf"
ln -sfn ../../Qualcomm/sc8280xp/sc8280xp.conf "$CONFD_DIR/sc8280xp.conf"

# Reuse the Lenovo X13s AudioReach topology packaged by linux-firmware / kernel-firmware-qcom
linked=0
for fwbase in usr/lib/firmware lib/firmware; do
	[ -d "$ROOTFS/$fwbase/qcom/sc8280xp" ] || continue
	[ "$fwbase" = "lib/firmware" ] && [ -L "$ROOTFS/lib" ] && continue
	for ext in .xz .zst ""; do
		src="$ROOTFS/$fwbase/qcom/sc8280xp/SC8280XP-LENOVO-X13S-tplg.bin$ext"
		if [ -f "$src" ]; then
			dstdir="$ROOTFS/$fwbase/updates/qcom/sc8280xp"
			mkdir -p "$dstdir"
			ln -sfn "../../../qcom/sc8280xp/SC8280XP-LENOVO-X13S-tplg.bin$ext" \
				"$dstdir/SC8280XP-NTMER-TW220-tplg.bin$ext"
			echo "linked $dstdir/SC8280XP-NTMER-TW220-tplg.bin$ext -> X13S topology"
			linked=1
			break
		fi
	done
	[ "$linked" = 1 ] && break
done

if [ "$linked" = 0 ]; then
	echo "WARNING: SC8280XP-LENOVO-X13S-tplg.bin{,.xz,.zst} not found under $ROOTFS/usr/lib/firmware or $ROOTFS/lib/firmware" >&2
	echo "Install linux-firmware / kernel-firmware-qcom and re-run this script for audio topology." >&2
fi
echo "UCM2 installed under $UCM_DIR"
