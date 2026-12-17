#!/usr/bin/env bash
# Assemble the ESP staging directory (EFI/tw220, EFI/BOOT, EFI/Linux, loader).
# Usage: boot/make-esp.sh <esp-staging-dir> <uki.efi>...
# Env: KEYDIR (default ~/.tw220-keys),
#      SHIM   (path to Microsoft UEFI CA 2023 signed arm64 shim, e.g. openSUSE shim 16.1),
#      MM     (path to MokManager.efi signed by openSUSE/SUSE 2023 or MOK),
#      SDBOOT (path to systemd-bootaa64.efi),
#      EFIDL  (optional dir matching openSUSE shim + systemd-boot extract layout).
set -euo pipefail

ESP=${1:?esp staging dir}
shift
KEYDIR=${KEYDIR:-$HOME/.tw220-keys}
EFIDL=${EFIDL:-}

find_first() {
	for p in "$@"; do
		[ -n "$p" ] && [ -f "$p" ] && { echo "$p"; return 0; }
	done
	return 1
}

SHIM=$(find_first "${SHIM:-}" \
	"${EFIDL:+$EFIDL/suse/usr/share/efi/aarch64/shim-opensuse.efi}" \
	/usr/share/efi/aarch64/shim-opensuse.efi \
	/usr/share/efi/aarch64/shim.efi) || {
	echo "Microsoft UEFI CA 2023 signed arm64 shim not found; set SHIM=/path/to/shim-opensuse.efi (see docs/secure-boot.md)" >&2
	exit 1
}
MM=$(find_first "${MM:-}" \
	"${EFIDL:+$EFIDL/suse/usr/share/efi/aarch64/MokManager.efi}" \
	/usr/share/efi/aarch64/MokManager.efi \
	"$(dirname "$SHIM")/MokManager.efi") || {
	echo "MokManager.efi not found; set MM=/path/to/MokManager.efi (see docs/secure-boot.md)" >&2
	exit 1
}
SDBOOT=$(find_first "${SDBOOT:-}" \
	"${EFIDL:+$EFIDL/sd/usr/lib/systemd/boot/efi/systemd-bootaa64.efi}" \
	/usr/lib/systemd/boot/efi/systemd-bootaa64.efi) || {
	echo "systemd-bootaa64.efi not found; set SDBOOT=/path/to/systemd-bootaa64.efi (see docs/secure-boot.md)" >&2
	exit 1
}
[ -f "$KEYDIR/MOK.key" ] && [ -f "$KEYDIR/MOK.crt" ] && [ -f "$KEYDIR/MOK.cer" ] || {
	echo "MOK files missing in $KEYDIR; run boot/make-mok.sh or set KEYDIR=..." >&2
	exit 1
}

HERE=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$ESP/EFI/BOOT" "$ESP/EFI/tw220" "$ESP/EFI/Linux" "$ESP/loader"

# TW220 UEFI checks only the first Authenticode signature in shim; strip down to Microsoft UEFI CA 2023.
sig_idx=$(sbverify --list "$SHIM" 2>/dev/null | awk '/^signature /{s=$2-1} /CN=Microsoft UEFI CA 2023/{print s; exit}' || true)
sig_cnt=$(sbverify --list "$SHIM" 2>/dev/null | grep -c '^signature ' || true)
[ -n "$sig_idx" ] || {
	echo "shim $SHIM does not contain a Microsoft UEFI CA 2023 signature (see docs/secure-boot.md)" >&2
	exit 1
}
if [ "${sig_cnt:-0}" -gt 1 ]; then
	python3 -I "$HERE/shim-keep-signature.py" "$SHIM" "$ESP/EFI/tw220/shimaa64.efi" "$sig_idx"
else
	install -m644 "$SHIM" "$ESP/EFI/tw220/shimaa64.efi"
fi
sbverify --list "$ESP/EFI/tw220/shimaa64.efi" | grep -q 'CN=Microsoft UEFI CA 2023' || {
	echo "kept shim signature is not Microsoft UEFI CA 2023" >&2
	exit 1
}

install -m644 "$MM" "$ESP/EFI/tw220/MokManager.efi"
sbsign --key "$KEYDIR/MOK.key" --cert "$KEYDIR/MOK.crt" \
	--output "$ESP/EFI/tw220/grub.efi" "$SDBOOT"
install -m644 "$KEYDIR/MOK.cer" "$ESP/EFI/tw220/TW220-MOK.cer"
cp "$ESP/EFI/tw220/shimaa64.efi" "$ESP/EFI/BOOT/BOOTAA64.EFI"
cp "$ESP/EFI/tw220/MokManager.efi" "$ESP/EFI/tw220/grub.efi" "$ESP/EFI/tw220/TW220-MOK.cer" "$ESP/EFI/BOOT/"

for uki in "$@"; do
	install -m644 "$uki" "$ESP/EFI/Linux/"
done

cat > "$ESP/loader/loader.conf" <<'EOF'
timeout 10
console-mode keep
editor yes
EOF

find "$ESP" -type f | sort
