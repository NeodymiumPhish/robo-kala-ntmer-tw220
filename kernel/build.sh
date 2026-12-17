#!/usr/bin/env bash
# Build the TW220 Linux kernel (cross-compile on x86_64 or build natively on arm64).
# Usage: kernel/build.sh /path/to/linux [make targets...]
#   default targets: Image modules qcom/sc8280xp-ntmer-tw220.dtb
#   Env: CROSS_COMPILE (default aarch64-linux-gnu- when host != aarch64)
#        EXTRA_CONFIG  optional extra kconfig fragment(s), e.g. kernel/tw220-debug.config
# Output: <tree>/out/{Image,sc8280xp-ntmer-tw220.dtb,modules/,kernelrelease}
set -euo pipefail

TREE=${1:?usage: $0 /path/to/linux [targets]}
shift || true
TARGETS=${*:-"Image modules qcom/sc8280xp-ntmer-tw220.dtb"}
HERE=$(cd "$(dirname "$0")" && pwd)

export ARCH=arm64
if [ "$(uname -m)" != "aarch64" ]; then
	export CROSS_COMPILE=${CROSS_COMPILE:-aarch64-linux-gnu-}
fi

FRAGS=("$HERE/tw220.config")
EXTRA_SPEC=${EXTRA_CONFIG:-}
if [ -n "$EXTRA_SPEC" ]; then
	for f in $EXTRA_SPEC; do
		case "$f" in
			/*) FRAGS+=("$f") ;;
			*)  [ -f "$f" ] && FRAGS+=("$(cd "$(dirname "$f")" && pwd)/$(basename "$f")") || FRAGS+=("$f") ;;
		esac
	done
fi

cd "$TREE"

need_cfg=0
if [ ! -f .config ] || [ "$EXTRA_SPEC" != "$(cat .tw220-extra-cfg 2>/dev/null || true)" ]; then
	need_cfg=1
else
	for frag in "${FRAGS[@]}"; do
		[ "$frag" -nt .config ] && { need_cfg=1; break; }
	done
fi

if [ "$need_cfg" = 1 ]; then
	make -s defconfig
	scripts/kconfig/merge_config.sh -m -O . .config "${FRAGS[@]}" >/dev/null
	make -s olddefconfig
	printf '%s\n' "$EXTRA_SPEC" > .tw220-extra-cfg
	# Report fragment options that did not stick (renamed or missing symbols)
	grep -h -E '^CONFIG_' "${FRAGS[@]}" | while IFS= read -r line; do
		sym=${line%%=*}; want=${line#*=}
		have=$(grep -E "^$sym=" .config | cut -d= -f2- || true)
		[ "$want" = "n" ] && { [ -z "$have" ] || [ "$have" = n ]; } && continue
		[ "$have" = "$want" ] || echo "config: $sym wanted $want, got ${have:-unset}"
	done
fi

make -j"$(nproc)" $TARGETS

mkdir -p out
[ -f arch/arm64/boot/Image ] && cp arch/arm64/boot/Image out/
[ -f arch/arm64/boot/dts/qcom/sc8280xp-ntmer-tw220.dtb ] && cp arch/arm64/boot/dts/qcom/sc8280xp-ntmer-tw220.dtb out/
if [[ " $TARGETS " == *" modules "* ]]; then
	rm -rf out/modules
	make -s INSTALL_MOD_PATH="$PWD/out/modules" INSTALL_MOD_STRIP=1 modules_install
fi
make -s kernelrelease > out/kernelrelease
echo "kernel release: $(cat out/kernelrelease)"
ls -la out
