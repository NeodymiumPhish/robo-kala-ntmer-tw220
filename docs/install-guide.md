# Distro-Agnostic Installation Guide (Ntmer TW220 / Robo & Kala)

Because the TW220 requires an out-of-tree DTB + kernel patches, device-signed Windows firmware, and a MOK-signed Unified Kernel Image (`UKI`) inside the internal EFI partition, any `aarch64` Linux distribution (Arch Linux ARM, Omarchy, openSUSE, Fedora, Debian, Ubuntu, Void, etc.) follows the same 6 steps.

---

## Step 1 — Collect Windows firmware & prepare Secure Boot

On the tablet in Windows (elevated PowerShell):

```powershell
powershell -ExecutionPolicy Bypass -File .\firmware\collect-tw220-firmware.ps1 -Dest D:\tw220-fw
```

Follow [docs/secure-boot.md](./secure-boot.md) to ensure `Microsoft UEFI CA 2023` is in `db` and back up BitLocker if enabled.

---

## Step 2 — Build the kernel (`v7.4-rc7`)

On an `aarch64` host or an `x86_64` cross-build host (needs `aarch64-linux-gnu-` toolchain, `bc`, `bison`, `flex`, `openssl`, `python3`, `systemd-ukify`, `sbsigntool`):

```bash
git clone --depth 1 --branch v7.4-rc7 https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git tw220-linux
bash kernel/apply-patches.sh ./tw220-linux
bash kernel/build.sh ./tw220-linux
```

- On `x86_64`, `kernel/build.sh` automatically sets `ARCH=arm64` and `CROSS_COMPILE=aarch64-linux-gnu-`.
- Output goes to `./tw220-linux/out/{Image,sc8280xp-ntmer-tw220.dtb,modules/,kernelrelease}`.
- Pass `EXTRA_CONFIG=kernel/tw220-debug.config` only if you need ftrace / PM-debug / pstore during power debugging.

---

## Step 3 — Populate your distro rootfs

Whether installing to a shrunk internal NVMe partition (`PARTLABEL=tw220-linux`, recommended for clean dual boot) or a USB drive:

### 3a. Install kernel modules & lock out the distro's stock kernel
Copy `./tw220-linux/out/modules/lib/modules/<kver>` into `<rootfs>/usr/lib/modules/<kver>` (or `/lib/modules/<kver>` on split-`/usr` distros), remove the `build`/`source` symlinks if copying off-host, and run `depmod -a -b <rootfs> <kver>` (or `depmod -a <kver>` inside chroot).

Prevent your distro package manager from replacing `<rootfs>/EFI/Linux` or installing an unsigned/unpatched kernel (e.g. `zypper al kernel-default` on openSUSE, `IgnorePkg = linux-aarch64` on Arch, `apt-mark hold` on Debian/Ubuntu).

### 3b. Install Qualcomm device firmware & enable CDSP (`0044`)
```bash
sudo bash firmware/install-firmware.sh /path/to/tw220-fw [rootfs]
sudo install -Dm644 sensors/tw220-cdsp.service /etc/systemd/system/tw220-cdsp.service
sudo systemctl enable --now tw220-cdsp.service
```
> **Note:** Patch `0044` fixes `CDSP` boot (`cx`/`mxc` proxy PDs). Still keep both `qccdsp8280.mbn` and `qcslpi8280.mbn` **out** of the initramfs, and do **not** start `SLPI` until step 3e below is configured.

### 3c. Wi-Fi `board-2.bin` (`WCN6855`)
1. Recent upstream `linux-firmware` (Dec 2026+) includes `NTM_TW220` in `ath11k/WCN6855/hw2.1/board-2.bin` (matching upstream [../devicetree/sc8280xp-ntmer-tw220.dts](../devicetree/sc8280xp-ntmer-tw220.dts)).
2. Patch `0042-arm64-dts-qcom-sc8280xp-ntmer-tw220-enable-dp-audio-and-ntm-wifi.patch` sets `qcom,calibration-variant = "NTM_TW220"` in the devicetree, so **recent upstream `linux-firmware` works out of the box** with zero manual `board-2.bin` patching.
3. **On older `linux-firmware` lacking `NTM_TW220`:** use `ath11k-bdencoder` to add a `variant=NTM_TW220` entry (`qmi-board-id=255`) aliasing `LE_X13S` in `<rootfs>/usr/lib/firmware/updates/ath11k/WCN6855/hw2.0/board-2.bin` (and symlink `hw2.1/board-2.bin` to `../hw2.0/board-2.bin` if your distro doesn't already).

### 3d. Install distro firmware packages & TW220 ALSA UCM2
Install your distro's `linux-firmware` / Qualcomm / `ath11k` / Bluetooth (`wcnhpbtfw21.tlv`, `wcnhpnv21g.bin`) / RTL8153 packages (plus `zram-generator`, `iio-sensor-proxy`, `alsa-utils` as desired), then install DMI-matched audio UCM2 + the X13s topology symlink:

```bash
sudo bash alsa-ucm-conf/install-ucm.sh [rootfs]
```

This avoids version-pinned card names (`NtmerCorporation-TW220-NTM_N1_*`), sets speaker amplifier defaults to `SpkrLeft/Right PA Volume 21` (`+6 dB`) and `WSA_RX0/1 Digital Volume 84` (`0 dB`) paired with kernel patch `0052` (recommended alongside a userspace HPF + lookahead limiter), and exposes USB-C DisplayPort/HDMI audio (`HDMI0` = `MultiMedia5`/`DP0 Jack`, `HDMI1` = `MultiMedia6`/`DP1 Jack`, enabled by patch `0042`) reusing the stock X13s AudioReach topology.

### 3e. Sensors & Auto-Rotate (`SLPI` + `hexagonrpcd` + `libssc` + `iio-sensor-proxy`)
With `qcslpi8280.mbn` in `/usr/lib/firmware/qcom/sc8280xp/Ntmer/tw220/`, stage the Windows sensor artifacts under `/usr/share/qcom/sc8280xp/Ntmer/tw220/`:
- `sensors/config/*.json` (26 JSONs from Windows DriverStore `qcsensors` package)
- `sensors/registry/*` (live Windows sensor registry files)
- LF-normalized `sensors/sns_reg.conf`
- 6 LF-normalized `socinfo/*` files (`hw_platform=QRD`, `soc_id=449`, `platform_subtype=Unknown`, `platform_subtype_id=0`, `platform_version=65536`, `revision=3.1`)

Build/install `hexagonrpc`, `libssc`, and `iio-sensor-proxy` (with SSC support enabled), then install the verified systemd units and udev rule from [../sensors/](../sensors/):

```bash
sudo install -Dm644 sensors/tw220-slpi.service /etc/systemd/system/tw220-slpi.service
sudo install -Dm644 sensors/hexagonrpcd-sdsp.service /etc/systemd/system/hexagonrpcd-sdsp.service
sudo install -Dm644 sensors/iio-sensor-proxy-ssc.conf /etc/systemd/system/iio-sensor-proxy.service.d/10-local-ssc.conf
sudo install -Dm644 sensors/81-tw220-iio-sensor-proxy.rules /etc/udev/rules.d/81-tw220-iio-sensor-proxy.rules
sudo systemctl daemon-reload
sudo systemctl enable --now tw220-slpi.service hexagonrpcd-sdsp.service
```

Note that `hexagonrpcd` rejects `SLPI`'s initial read-only registry write probes (`temp.json`, `sns_reg_version`), so `SLPI` takes ~48 s at boot to complete its handshake before accelerometer (`normal`/`tilted-up`), ambient light, and compass sensors appear; `AOSD` deep sleep remains intact once running.

### 3f. Cameras (`ov13b10`, `gc5035`, `ov9234` IR + IR Flood LED)
Patches `0045`–`0051`, `0053`–`0055`, and [../kernel/tw220.config](../kernel/tw220.config) enable `qcom-camss`, `i2c-qcom-cci`, rear `ov13b10` (`CSIPHY2`, `4208x3120`), front `gc5035` (`CSIPHY3` lower half, `2592x1944`), and front IR `ov9234` (`cci0_i2c1` `0x36` -> `CSIPHY3` combo upper half, `1296x734`, auto-unpacking `Y10_1X10` to MSB-aligned `Y16` in `camss-csid-gen2` + `camss-vfe` for `libcamera`/`omaface`) along with the paired PM8350C IR flood LED (`led-sources = <1>, <4>`, automatic `ov9234-ir` trigger). Patch `0053` fixes `camcc-sc8280xp` `titan_top_gdsc` `-110` hangs on repeated camera power cycles (rebuild initramfs/UKI if `drivers/clk/*` is bundled in the initramfs), `0054` aligns `gc5035` crop X offsets to `SGRBG10` Bayer phase, and `0055` defaults `ov13b10` binned modes to 30 fps VTS and 1.0x digital gain. With `libcamera`, prefer full-FOV `4:3` resolutions (`1280x960` front, `1600x1200` back). Raw `media-ctl`/`v4l2-ctl` pipeline links must use `SGRBG10_1X10` (FourCC `pgAA`) for `ov13b10`/`gc5035` and `Y10_1X10` -> `Y16_1X16` (FourCC `'Y16 '`) for `ov9234`.

For `libcamera` (`SimpleIsp` / WirePlumber) without root, ensure the `system_heap` module loads at boot and users in group `video` (or active seat sessions via `uaccess`) can access `/dev/dma_heap/system`:

```bash
echo system_heap | sudo tee /etc/modules-load.d/tw220-camera.conf
echo 'SUBSYSTEM=="dma_heap", KERNEL=="system", GROUP="video", MODE="0660", TAG+="uaccess"' | sudo tee /etc/udev/rules.d/60-tw220-dma-heap.rules
```

---

## Step 4 — Generate a compact initramfs (~25 MB)

Because the internal ESP is ~256 MB alongside Windows, **do not** build a bloated `hostonly=no` initramfs with all Qualcomm GPU/Wi-Fi/CDSP firmware (~60+ MB). Only the USB-C PHYs, Type-C (`pmic_glink`/`ucsi_glink`/`qcom_battmgr`), ADSP (`qcadsp8280.mbn` + `adspr.jsn`, `adspua.jsn`, `battmgr.jsn`), `nvme`, and `pwrseq_qcom_wcn` / `pci_pwrctrl_pwrseq` are needed at early boot.

Use the matching config under [../initramfs/](../initramfs/):
- **`dracut` (openSUSE / Fedora / Void):** Copy `initramfs/dracut/90-tw220.conf` to `/etc/dracut.conf.d/90-tw220.conf`, run `mkdir -p /usr/lib/firmware/tw220-initrd-empty`, and build `dracut -f --kver <kver> /boot/initramfs-<kver>.img`.
- **`mkinitcpio` (Arch Linux ARM / Omarchy):** Copy `initramfs/mkinitcpio/tw220.conf` to `/etc/mkinitcpio.d/tw220.conf` and run `mkinitcpio -c /etc/mkinitcpio.d/tw220.conf -k <kver> -g /boot/initramfs-<kver>.img`.
- **`initramfs-tools` (Debian / Ubuntu):** Append `initramfs/initramfs-tools/modules` to `/etc/initramfs-tools/modules`, install `initramfs/initramfs-tools/hooks/tw220-firmware` executable (`chmod +x`) to `/etc/initramfs-tools/hooks/`, set `MODULES=dep` and `COMPRESS=zstd` in `/etc/initramfs-tools/initramfs.conf`, and run `mkinitramfs -o /boot/initramfs-<kver>.img <kver>`.

Verify that **neither** `qccdsp8280.mbn` (triggers a CDSP watchdog reset) **nor** `qcslpi8280.mbn` is inside your generated initramfs (`lsinitrd` / `lsinitcpio` / `lsinitramfs`). Starting `SLPI` (`qcslpi8280.mbn`) without SSC userspace (`hexagonrpcd` + `libssc` + sensor registry) blocks `DDR` low-power and `AOSD` deep sleep even after stopping `remoteproc0`, until a clean reboot; if your distro auto-loads `SLPI` after mounting `/`, keep `qcslpi8280.mbn` outside `/usr/lib/firmware/qcom/sc8280xp/Ntmer/tw220/` until SSC userspace is configured.

---

## Step 5 — Build & sign UKI, stage ESP, and install to the tablet

```bash
bash boot/make-mok.sh

ROOT=PARTLABEL=tw220-linux \
OS_NAME="MyDistro" \
OS_ID="mydistro" \
bash boot/make-uki.sh ./tw220-linux/out /boot/initramfs-<kver>.img ./tw220-linux.efi

SHIM=/path/to/shim-opensuse.efi \
MM=/path/to/MokManager.efi \
SDBOOT=/path/to/systemd-bootaa64.efi \
bash boot/make-esp.sh ./esp ./tw220-linux.efi
```

Make sure your Linux `/` partition has GPT `PARTLABEL=tw220-linux` (or pass `ROOT=UUID=...` / `ROOT=PARTUUID=...` / `ROOT=PARTLABEL=...` matching `/etc/fstab`). Also keep `/efi` (`PARTLABEL=<internal ESP>`) mounted with `nofail` (or overwrite the UKI carefully if `/efi` free space is tight).

Then on Windows (elevated PowerShell):

```powershell
powershell -ExecutionPolicy Bypass -File .\boot\install-internal-esp.ps1 -Stage C:\path\to\esp -LinuxFirst
```

Reboot and enroll `EFI\tw220\TW220-MOK.cer` once in MokManager.

---

## Step 6 — Distro updates & maintenance

- Whenever you update the initramfs (e.g. `fstab`, encryption/UUID changes) or kernel/DTB, regenerate and re-sign the UKI (`boot/make-uki.sh`) and overwrite `/efi/EFI/Linux/*.efi` on the internal ESP.
- Add `pacman` hooks (`libalpm`), `dpkg` `initramfs-tools` post-update hooks, or a helper script if you want UKI re-signing automated on initramfs rebuilds.
