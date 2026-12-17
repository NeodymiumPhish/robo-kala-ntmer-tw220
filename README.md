# Robo & Kala / Ntmer TW220 (`sc8280xp`) on Linux

Kernel patches, config, firmware installers, Secure Boot UKI tooling, audio profiles, and hardware notes to run Linux on the **Robo & Kala / Ntmer TW220** (Snapdragon 8cx Gen 3 / `sc8280xp`) with internal display, Wi-Fi/Bluetooth, audio, touchscreen, and `AOSD` deep sleep (`s2idle`) on any ARM64 distribution.

> **Warning — never install `qccdsp8280.mbn` (CDSP firmware):**
> Remoteproc starts the Compute DSP automatically if `qccdsp8280.mbn` exists in `/lib/firmware` (or `/usr/lib/firmware`), which hangs/resets the TW220 via watchdog. [firmware/install-firmware.sh](./firmware/install-firmware.sh) skips and removes it automatically.

## Feature Support

| Feature | Status | Notes |
|---|---|---|
| Audio (Speakers, Mic & DP/HDMI) | Works | Dual WSA8830 amps (`MultiMedia2`), VA DMICs (`MultiMedia4`), and DisplayPort/HDMI audio (`MultiMedia5`/`6`, `DP0`/`DP1 Jack`) via patch `0042` + stock X13s topology and [alsa-ucm-conf/install-ucm.sh](./alsa-ucm-conf/install-ucm.sh) |
| Backlight & Internal Display | Works | Bonded dual-DSI Raydium RM69380 Sharp N1 panel via native `msm` (`kernel/patches/0010`–`0012`, `0020`–`0022`, `0024`; upstream refactor in [display/panel-sharp-n1-rm69380.c](./display/panel-sharp-n1-rm69380.c)) |
| Battery / USB-C Charging | Works | `qcom_battmgr` + `pmic_glink` via ADSP (`qcadsp8280.mbn` + `*.jsn`) |
| Bluetooth | Works | WCN6855 over QCA UART (`988000.serial`); deterministic init with Wi-Fi rail fix (`0035`) |
| GPU (Adreno + GMU) | Works | Loads GMU v3.1.10 cleanly with `qcdxkmsuc8280.mbn` + minimal `adreno-gmu` driver (`0038`) |
| Keyboard & Touchpad | Works | `KB051` magnetic cover over pogo-pin USB (`usb1`) |
| Lid / Power & Volume Keys | Works | Supported out of the box |
| PCIe NVMe | Works | Supported out of the box |
| Suspend (`s2idle` / `AOSD`) | Works | Clean `AOSD` sleep (`60.73 s` continuous on `rtcwake -m freeze -s 60`; ~`0.108 W` measured in a 30-min unplugged battery soak); see [docs/suspend.md](./docs/suspend.md) |
| Touchscreen | Works | Goodix GT9916 over SPI + GPI DMA (`0023`) |
| USB & Type-C | Works | USB PHYs + UCSI `pmic_glink`; PHY clocks gate cleanly across suspend (`0037`) |
| - USB-C DP Alt Mode | Works | Patches `0041`–`0043` ([devicetree/sc8280xp-ntmer-tw220.dts](./devicetree/sc8280xp-ntmer-tw220.dts) backports: `mode-switch;` on `usb_0_qmpphy`/`usb_1_qmpphy`, `gpio167`/`gpio50` mux `control-pins`, 4-lane `link-frequencies`, DP audio DAI links in `0042`, and `dp_display` runtime-PM refcount balance in `0043`); verified live at `2560x1440@60` HBR3 on `card1-DP-2` alongside internal `DSI-1` with clean `AOSD` sleep preserved |
| Wi-Fi | Works | WCN6855 (`ath11k_pci`); patch `0042` sets `qcom,calibration-variant = "NTM_TW220"` matching upstream `linux-firmware` out of the box, with deterministic boot (`0035` + `pwrseq_qcom_wcn`/`pci_pwrctrl_pwrseq` in initramfs) |
| Video Acceleration (`iris`) | Works | `VIDEO_QCOM_IRIS=m` + `qcvss8280.mbn` exposes `/dev/video0` (`Iris Decoder`: H.264/HEVC/VP9) and `/dev/video1` (`Iris Encoder`: H.264/HEVC); verified live with `ffmpeg -c:v vp9_v4l2m2m` (`22.5x` 720p decode), clean autosuspend (`aa00000.video-codec`), and `AOSD` preserved |
| Sensors (`SLPI`) | Partial | `qcslpi8280.mbn` boots cleanly via sysfs, but starting `SLPI` without SSC userspace (`hexagonrpcd` + `libssc` + sensor registry) blocks `DDR` low-power and `AOSD` sleep (even after stopping `remoteproc0`, until reboot); keep `qcslpi8280.mbn` out of the initramfs and `SLPI` unstarted until SSC userspace is configured |
| Cameras (`gc5035`/`ov9234`/`ov13b10`) | In progress | Needs CAMSS/CCI DT description plus OF/out-of-tree sensor drivers ([Camera specs](#camera); `aeob/` has Windows sensor configs) |
| EL2 / Hypervisor | In progress | See [Secure Boot & EL2 notes](#secure-boot--el2) |

## Bring Your Own Distro Quick Start

1. **Windows prep & firmware extraction:** Back up BitLocker/Secure Boot keys, ensure `Microsoft UEFI CA 2023` is in `db`, and run [firmware/collect-tw220-firmware.ps1](./firmware/collect-tw220-firmware.ps1) in an elevated PowerShell on the tablet. See [docs/secure-boot.md](./docs/secure-boot.md).
2. **Build the kernel (on an `aarch64` host or cross-compile on `x86_64`):** Apply the 23-patch series onto Linux `v7.4-rc7` with [kernel/apply-patches.sh](./kernel/apply-patches.sh) and build `Image`, `sc8280xp-ntmer-tw220.dtb`, and modules with [kernel/build.sh](./kernel/build.sh).
3. **Install firmware, Wi-Fi `board-2.bin`, and ALSA UCM2 into your distro rootfs:**
   - Install vendor DSP/GPU/video firmware via `sudo bash firmware/install-firmware.sh <extracted-fw-dir> [rootfs]` (never copies `qccdsp8280.mbn`; keep `qcslpi8280.mbn` unstarted / out of initramfs until SSC userspace is set up).
   - Install your distro's `linux-firmware` / Qualcomm `WCN6855` package (patch `0042` sets `qcom,calibration-variant = "NTM_TW220"` matching upstream `linux-firmware` out of the box; see [docs/install-guide.md](./docs/install-guide.md#3c-wi-fi-board-2bin-wcn6855) for older distros).
   - Ensure the Lenovo X13s AudioReach topology is present from `linux-firmware` / `kernel-firmware-qcom`, then run `sudo bash alsa-ucm-conf/install-ucm.sh [rootfs]`.
4. **Configure a slim initramfs:** Use the matching template in [initramfs/](./initramfs/) (`dracut`, `mkinitcpio`, or `initramfs-tools`) so the signed UKI stays within the ~256 MB internal ESP.
5. **Sign UKI & install bootloader onto the internal ESP:** Generate a MOK (`boot/make-mok.sh`), build/sign your UKI (`boot/make-uki.sh`), stage the single-signature shim + `systemd-boot` (`boot/make-esp.sh`), and install to the internal ESP (`boot/install-internal-esp.ps1`). Enroll `TW220-MOK.cer` once in MokManager on first boot.

Full step-by-step instructions: [docs/install-guide.md](./docs/install-guide.md) | [docs/secure-boot.md](./docs/secure-boot.md) | [docs/suspend.md](./docs/suspend.md).

## Secure Boot Overview

Unfortunately the Robo & Kala is locked in Secure Boot (no firmware UI toggle to disable it), and its UEFI checks only the **first** Authenticode signature on EFI binaries and ignores `BootNext` / USB boot entries. Booting Linux cleanly requires:
1. Enrolling `Microsoft UEFI CA 2023` into UEFI `db` (see [docs/secure-boot.md](./docs/secure-boot.md) for the Windows manual `DBUpdate3P2023` workaround for Qualcomm 8cx `KI_10`).
2. Using openSUSE `shim` 16.1 + `MokManager.efi` stripped down to the single `Microsoft UEFI CA 2023` signature ([boot/shim-keep-signature.py](./boot/shim-keep-signature.py)), plus MOK-signed `systemd-boot` (`grub.efi`) and MOK-signed UKIs on the internal EFI partition ([boot/install-internal-esp.ps1](./boot/install-internal-esp.ps1)).

## Display

See [display/panel-sharp-n1-rm69380.c](./display/panel-sharp-n1-rm69380.c) for upstream's panel driver work and `kernel/patches/0010`–`0012`, `0020`–`0022`, `0024` for the verified `v7.4-rc7` dual-DSI patches. DSI configuration and init sequence were extracted from `panel.xml`.

## Altmode

In upstream [devicetree/sc8280xp-ntmer-tw220.dts](./devicetree/sc8280xp-ntmer-tw220.dts), USB-C DisplayPort Alt Mode requires:
1. Adding `mode-switch;` on `&usb_0_qmpphy` and `&usb_1_qmpphy` (commit `4529922`) so `phy-qcom-qmp-combo` registers as a Type-C mode mux and switches out of 2-lane `USB3DP` mode (without it, 4-lane link training fails with `ret=-110` and wedges DPU with `vblank timeout`), and
2. Driving each SBU mux `control-pins` high with `bias-pull-up` (`gpio167` for USB0, `gpio50` for USB1) plus advertising all 4 DP `data-lanes` and `RBR`–`HBR3` `link-frequencies` (commit `7d79650`):
```dts
control-pins {
	pins = "gpio167"; /* or "gpio50" on usb1_sbu_default */
	function = "gpio";
	bias-pull-up;
	drive-strength = <2>;
	output-high;
};
```
`kernel/patches/0041-arm64-dts-qcom-sc8280xp-ntmer-tw220-enable-dp-alt-mode.patch` backports both fixes into the `v7.4-rc7` patch series and was verified live on hardware (`2560x1440@60` HBR3 on `card1-DP-2` alongside internal `2560x1600@60` `DSI-1`, zero DP/DPU errors, and clean `20.49 s` / `21.34 s` `AOSD` deep sleep after unplug with zero `ss_phy_*` IRQs). Without `0041`, earlier tests logged `dpu_dp_aux: 0x00102 AUX -> (ret=-110)`.

## Camera

### Front
The front camera uses a `gc5035` sensor. Two drivers exist:
- https://lore.kernel.org/all/20200902224813.14283-4-tfiga@chromium.org/
- https://lore.kernel.org/all/20261009072733.39877-1-nicfio@gmail.com/

Specifications:
- `l3q`: 1.8V -> `iovdd`
- `l2q`: 1.2V -> `dvdd`
- `l5q`: 2.8V -> `avdd`
- `tlmm`: `reset => 15`, `pwdn => 67`
- `clk`: `mclk3`, `24000000`
- `link-frequency`: `438000000`

### IR
The IR camera uses an `ov9234` sensor (monochrome version of `ov9734`). The upstream `ov9734` driver misses:
- OF support
- Monochrome mode
- Regulator/clk setup
- Assumes `192000000` clk (see https://github.com/carboniste-it/ipu6-ir-face/blob/main/dkms/ov9234.c)

Specifications:
- `l3q`: 1.8V -> `dovdd`
- `l6q`: 2.8V -> `avdd`
- `l2q`: 1.2V -> `dvdd`
- `tlmm`: `reset => 7`
- `clk`: `mclk4`, `24000000`
- `link-frequency`: `180000000`

### Back
The back camera uses an `ov13b10` sensor. The upstream driver misses OF support and assumes `192000000` clk.

Specifications:
- `l1q`: 1.2V -> `dvdd`
- `l7q`: 2.8V -> `avdd`
- `l3q`: 1.8V -> `dovdd`
- `tlmm`: `reset => 59`, `pwdn => 42`
- `mclk2`: `24000000`
- `link-frequency`: `560000000`

## Wifi & Bluetooth

Support is upstream in `linux-firmware`. Needed binaries:
- `ath11k/WCN6855/hw2.1/board-2.bin`
- `ath11k/WCN6855/hw2.1/amss.bin`
- `ath11k/WCN6855/hw2.1/m3.bin`
- `qca/wcnhpbtfw21.tlv`
- `qca/wcnhpnv21g.bin`
- `qca/hpnv21g.bin`
- `qcom/a660_gmu.bin`
- `qcom/a660_sqe.fw`

MAC addresses for Wi-Fi and Bluetooth can be extracted from Windows and set in the devicetree.

## Secure Boot & EL2

Loading unsigned drivers under Secure Boot is not possible (`sltest.efi`/`slbounce.efi` cannot be loaded directly without signing with your MOK via [boot/make-mok.sh](./boot/make-mok.sh) or integrating `slbounce` into `systemd`).
- Loading `adsp`/`cdsp`/`slpi` from EL2 uses `qebspil` (needs `systemd` integration).
- Device-specific MAC addresses use `dtbloader` (needs `systemd` integration).
