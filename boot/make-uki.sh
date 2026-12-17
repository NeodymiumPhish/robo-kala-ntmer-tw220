#!/usr/bin/env bash
# Build and sign a Unified Kernel Image (kernel + DTB + initramfs + cmdline).
# Usage: boot/make-uki.sh <kernel-out-dir> <initramfs> <output.efi> [extra cmdline...]
#   <kernel-out-dir> is the out/ folder kernel/build.sh produces (Image + dtb).
# Env: KEYDIR (default ~/.tw220-keys), STUB (auto-detected arm64 systemd EFI stub),
#      ROOT (default PARTLABEL=tw220-linux),
#      IGNORE_UNUSED (default empty; pass "clk_ignore_unused pd_ignore_unused" for early bring-up),
#      DEBUG_ARGS, OS_NAME (default Linux), OS_ID (default linux)
set -euo pipefail

OUT=${1:?kernel out dir}
INITRD=${2:?initramfs}
UKI=${3:?output .efi}
shift 3
KEYDIR=${KEYDIR:-$HOME/.tw220-keys}
ROOT=${ROOT:-PARTLABEL=tw220-linux}

if [ -z "${STUB:-}" ]; then
	for p in \
		/usr/lib/systemd/boot/efi/linuxaa64.efi.stub \
		/usr/lib/gummiboot/linuxaa64.efi.stub; do
		if [ -f "$p" ]; then
			STUB=$p
			break
		fi
	done
fi
[ -n "${STUB:-}" ] && [ -f "$STUB" ] || {
	echo "systemd-boot arm64 EFI stub not found; install systemd-boot/systemd-ukify or set STUB=/path/to/linuxaa64.efi.stub" >&2
	exit 1
}
[ -f "$KEYDIR/MOK.key" ] && [ -f "$KEYDIR/MOK.crt" ] || {
	echo "MOK key/cert missing in $KEYDIR; run boot/make-mok.sh or set KEYDIR=..." >&2
	exit 1
}

# Boot cmdline defaults:
#  IGNORE_UNUSED                      - empty by default; native msm + patch 0038 (adreno-gmu)
#                                       boot and enter AOSD cleanly without clk_ignore_unused or
#                                       pd_ignore_unused. Pass IGNORE_UNUSED="clk_ignore_unused
#                                       pd_ignore_unused" only if needed for early efifb bring-up.
#  arm64.nopauth efi=noruntime        - SC8280XP Qualcomm UEFI firmware quirks
#  DEBUG_ARGS                         - empty by default; e.g. DEBUG_ARGS="drm.debug=0x1e log_buf_len=16M"
IGNORE_UNUSED=${IGNORE_UNUSED-}
DEBUG_ARGS=${DEBUG_ARGS-}
CMDLINE="root=$ROOT rw rootwait console=tty0 $IGNORE_UNUSED arm64.nopauth efi=noruntime $DEBUG_ARGS $*"
CMDLINE=$(echo $CMDLINE)

KREL=$(cat "$OUT/kernelrelease" 2>/dev/null || echo unknown)
OS_NAME=${OS_NAME:-Linux}
OS_ID=${OS_ID:-linux}
OSREL=$(printf 'NAME="%s"\nID=%s\nPRETTY_NAME="%s (TW220, %s)"\n' "$OS_NAME" "$OS_ID" "$OS_NAME" "$KREL")

UNSIGNED=$(mktemp --suffix=.efi)
trap 'rm -f "$UNSIGNED"' EXIT

ukify build \
	--stub "$STUB" \
	--efi-arch aa64 \
	--linux "$OUT/Image" \
	--devicetree "$OUT/sc8280xp-ntmer-tw220.dtb" \
	--initrd "$INITRD" \
	--cmdline "$CMDLINE" \
	--uname "$KREL" \
	--os-release "$OSREL" \
	--output "$UNSIGNED"

sbsign --key "$KEYDIR/MOK.key" --cert "$KEYDIR/MOK.crt" --output "$UKI" "$UNSIGNED"
sbverify --cert "$KEYDIR/MOK.crt" "$UKI"
echo "cmdline: $CMDLINE"
