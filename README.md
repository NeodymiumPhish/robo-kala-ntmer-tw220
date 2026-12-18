# Robo & Kala / Ntmer TW220 (`sc8280xp`) on Linux

Kernel patches, config, firmware installers, Secure Boot UKI tooling, audio profiles, and hardware notes to run Linux on the **Robo & Kala / Ntmer TW220** (Snapdragon 8cx Gen 3 / `sc8280xp`) with internal display, Wi-Fi/Bluetooth, audio, touchscreen, and `AOSD` deep sleep (`s2idle`) on any ARM64 distribution.

> **Note — keep `qccdsp8280.mbn` and `qcslpi8280.mbn` out of the initramfs:**
> Patch `0044` fixes Compute DSP (`CDSP`) boot by enabling `cx`/`mxc` proxy power domains (`sensors/tw220-cdsp.service` starts it once `/` is mounted). Only start `SLPI` (`qcslpi8280.mbn`) once SSC userspace ([sensors/](./sensors/) + Windows sensor config/registry/`socinfo`) is installed, otherwise `SLPI` blocks `AOSD` deep sleep.

## Feature Support

| Feature | Status | Notes |
|---|---|---|
| Audio (Speakers, Mic & DP/HDMI) | Works | Dual WSA8830 amps (`MultiMedia2`), VA DMICs (`MultiMedia4`), and DisplayPort/HDMI audio (`MultiMedia5`/`6`, `DP0`/`DP1 Jack`) enabled in `SectionVerb` (`DISPLAY_PORT_RX_0/1 Audio Mixer MultiMedia5/6 = 1`) via patch `0042`, stock X13s topology, kernel patch `0052` (TW220-scoped WSA8830 cap `PA <= 23` / `Digital <= 84`, UCM2 defaults `PA=21`/`Digital=84`, recommended with a userspace HPF + limiter), and [alsa-ucm-conf/install-ucm.sh](./alsa-ucm-conf/install-ucm.sh) |
| Backlight & Internal Display | Works | Bonded dual-DSI Raydium RM69380 Sharp N1 panel via native `msm` (`kernel/patches/0010`–`0012`, `0020`–`0022`, `0024`; upstream refactor in [display/panel-sharp-n1-rm69380.c](./display/panel-sharp-n1-rm69380.c)) |
| Battery / USB-C Charging | Works | `qcom_battmgr` + `pmic_glink` via ADSP (`qcadsp8280.mbn` + `*.jsn`) |
| Bluetooth | Works | WCN6855 over QCA UART (`988000.serial`); deterministic init with Wi-Fi rail fix (`0035`) |
| Compute DSP (`CDSP`) | Works | `qccdsp8280.mbn` + `cdspr.jsn` via patch `0044` (`cx`/`mxc` proxy PDs) and [sensors/tw220-cdsp.service](./sensors/tw220-cdsp.service); exposes `/dev/fastrpc-cdsp*` and sleeps across `AOSD` |
| GPU (Adreno + GMU) | Works | Loads GMU v3.1.10 cleanly with `qcdxkmsuc8280.mbn` + minimal `adreno-gmu` driver (`0038`) |
| Keyboard & Touchpad | Works | `KB051` magnetic cover over pogo-pin USB (`usb1`) |
| Lid / Power & Volume Keys | Works | Supported out of the box |
| PCIe NVMe | Works | Supported out of the box |
| Suspend (`s2idle` / `AOSD`) | Works | Clean `AOSD` sleep (`60.73 s` continuous on `rtcwake -m freeze -s 60`; ~`0.108 W` measured in a 30-min unplugged battery soak; verified at cold boot with `CDSP` + `SLPI`/SSC running); see [docs/suspend.md](./docs/suspend.md) |
| Touchscreen | Works | Goodix GT9916 over SPI + GPI DMA (`0023`) |
| USB & Type-C | Works | USB PHYs + UCSI `pmic_glink`; PHY clocks gate cleanly across suspend (`0037`) |
| - USB-C DP Alt Mode | Works | Patches `0041`–`0043` ([devicetree/sc8280xp-ntmer-tw220.dts](./devicetree/sc8280xp-ntmer-tw220.dts) backports: `mode-switch;` on `usb_0_qmpphy`/`usb_1_qmpphy`, `gpio167`/`gpio50` mux `control-pins`, 4-lane `link-frequencies`, DP audio DAI links in `0042`, and `dp_display` runtime-PM refcount balance in `0043`); verified live at `2560x1440@60` HBR3 on `card1-DP-2` alongside internal `DSI-1` with clean `AOSD` sleep preserved |
| Wi-Fi | Works | WCN6855 (`ath11k_pci`); patch `0042` sets `qcom,calibration-variant = "NTM_TW220"` matching upstream `linux-firmware` out of the box, with deterministic boot (`0035` + `pwrseq_qcom_wcn`/`pci_pwrctrl_pwrseq` in initramfs) |
| Video Acceleration (`iris`) | Works | `VIDEO_QCOM_IRIS=m` + `qcvss8280.mbn` exposes `/dev/video0` (`Iris Decoder`: H.264/HEVC/VP9) and `/dev/video1` (`Iris Encoder`: H.264/HEVC); verified live with `ffmpeg -c:v vp9_v4l2m2m` (`22.5x` 720p decode), clean autosuspend (`aa00000.video-codec`), and `AOSD` preserved |
| Sensors (`SLPI` / Auto-rotate) | Works | `qcslpi8280.mbn` + `hexagonrpc` + `libssc` + `iio-sensor-proxy` + [sensors/](./sensors/) (`81-tw220-iio-sensor-proxy.rules` with `ACCEL_MOUNT_MATRIX`) + Windows `sensors/config`/`registry`/`socinfo`; exposes accelerometer (`normal`/`tilted-up`), ambient light, and compass with cold-boot `AOSD` preserved |
| Cameras (`ov13b10`/`gc5035`/`ov9234` + IR LED) | Works | Rear `ov13b10` (`4208x3120`, `CSIPHY2`), front `gc5035` (`2592x1944`, `CSIPHY3` lower half), and front IR `ov9234` (`1296x734`, `CSIPHY3` combo upper half, `Y10`->`Y16` RDI unpack for `libcamera`/`omaface`) + paired PM8350C IR flood LED (`ov9234-ir` trigger) (`0045`–`0051`, `0053`–`0055`: `camcc-sc8280xp` `titan_top_gdsc` power-cycle fix, `gc5035` `SGRBG10` crop X alignment, `ov13b10` 30 fps default VTS + 1.0x digital gain) |
| EL2 / Hypervisor | Deferred | See [Secure Boot & EL2 notes](#secure-boot--el2) for verified blockers (`tcblaunch.exe` `10.0.26100.9818`, `SecureBoot enabled`, `/efi` `20M` free, QHEE/PAS remoteproc impact) |

## Bring Your Own Distro Quick Start

1. **Windows prep & firmware extraction:** Back up BitLocker/Secure Boot keys, ensure `Microsoft UEFI CA 2023` is in `db`, and run [firmware/collect-tw220-firmware.ps1](./firmware/collect-tw220-firmware.ps1) in an elevated PowerShell on the tablet. See [docs/secure-boot.md](./docs/secure-boot.md).
2. **Build the kernel (on an `aarch64` host or cross-compile on `x86_64`):** Apply the 35-patch series onto Linux `v7.4-rc7` with [kernel/apply-patches.sh](./kernel/apply-patches.sh) and build `Image`, `sc8280xp-ntmer-tw220.dtb`, and modules with [kernel/build.sh](./kernel/build.sh).
3. **Install firmware, Wi-Fi `board-2.bin`, ALSA UCM2, and optional SSC sensors into your distro rootfs:**
   - Install vendor DSP/GPU/video firmware via `sudo bash firmware/install-firmware.sh <extracted-fw-dir> [rootfs]` (keep `qccdsp8280.mbn` and `qcslpi8280.mbn` out of initramfs, and keep `SLPI` unstarted unless SSC userspace is configured).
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

Enabled by kernel patches `0045`–`0051`, `0053`–`0055`, and `CONFIG_SC_CAMCC_8280XP=m`, `CONFIG_VIDEO_QCOM_CAMSS=m`, `CONFIG_I2C_QCOM_CCI=m`, `CONFIG_VIDEO_OV13B10=m`, `CONFIG_VIDEO_OV9734=m`, `CONFIG_VIDEO_GC5035=m`, `CONFIG_LEDS_CLASS_FLASH=m`, `CONFIG_LEDS_QCOM_FLASH=m`, `CONFIG_LEDS_TRIGGERS=y`, `CONFIG_DMABUF_HEAPS=y`, `CONFIG_DMABUF_HEAPS_SYSTEM=m` in [kernel/tw220.config](./kernel/tw220.config) (plus loading `system_heap` with `GROUP="video", MODE="0660", TAG+="uaccess"` on `/dev/dma_heap/system` for non-root `libcamera`):
- `0045`: fixes a mainline `i2c-qcom-cci` NULL-pointer dereference by initializing `irq_complete` for all masters.
- `0046`: adds OF/DT support, power sequencing, `19.2 MHz` XVCLK handling for `ov13b10`, and `ov9234` mono support for `ov9734`.
- `0047`: adds OF-native `gc5035` driver (`drivers/media/i2c/gc5035.c`).
- `0048`: fixes PM8008 `vreg_l3q` (`1.8 V`) / `vreg_l5q` (`2.8 V`) rails and wires `&camss`, rear `ov13b10`, and front `gc5035`. Note that `v4l2-ctl`/`media-ctl` pipeline links must use `SGRBG10_1X10` (`pgAA`) across every pad.
- `0049`: adds `sc8280xp` combo `CSIPHY3` split support (`DL2` + `CLK1` on `DL3`), mutable `gc5035`/`ov9234` sensor links on `msm_csiphy3:0` with `csid_set_stream()` PHY/lane refresh, and `Y10_1X10` -> `Y16_1X16` (`V4L2_PIX_FMT_Y16`) MSB-aligned RDI unpack in `camss-csid-gen2`/`camss-vfe`.
- `0050`: registers `"ov9234-ir"` LED trigger in `ov9734.c` when `mbus_code == MEDIA_BUS_FMT_Y10_1X10` (`LED_FULL` while streaming, `LED_OFF` on stop/power-off/remove).
- `0051`: adds `pmc8280c_flash` (`qcom,pm8350c-flash-led`) in `sc8280xp-pmics.dtsi`, enables `&cci0` (`cci0_i2c1`) + `camera@36` (`ov9234` on `CSIPHY3` `endpoint@1` `clock-lanes = <6>; data-lanes = <2>;`, `180 MHz`), and enables the PM8350C IR flood LED on paired channels `<1>, <4>` (`350 mA` torch max, `700 mA` flash max, `linux,default-trigger = "ov9234-ir"`).
- `0053`: switches 20 PLL-parented RCGs in `camcc-sc8280xp` to `clk_rcg2_shared_ops`, fixes `DT_SLEEP_CLK`/`DT_BI_TCXO_AO` parent indices, and marks `camcc_sleep_clk` critical, preventing `titan_top_gdsc` `-110` hangs on repeated camera power cycles (rebuild initramfs/UKI if `drivers/clk/*` is bundled in the initramfs).
- `0054`: aligns `gc5035` page-1 crop X offsets (`0x94`) to even values (`0x08`/`0x04`/`0x0c`) so all modes preserve `SGRBG10` Bayer phase.
- `0055`: defaults `ov13b10` binned `2104x1560`/`2080x1170` modes to `OV13B10_VTS_30FPS` (33.5 ms exposure ceiling, keeping `vts_min` at 60 fps) and sets `OV13B10_DGTL_GAIN_DEFAULT=1024` (1.0x) to eliminate indoor grain.

### Front (Works — `gc5035`)
The front camera uses a `gc5035` sensor on `cci2_i2c1` (`0x37`) routed to `CSIPHY3` lower half (`2592x1944` `SGRBG10_1X10`/`pgAA` RAW capture verified live alongside privacy LED `flash_camf`, and switches cleanly to/from `ov9234`). With `libcamera`, use a `4:3` stream such as `1280x960` (matching the binned `1296x972` mode) to preserve full FOV and avoid `DebayerEGL`'s non-centered 16:9 crop.
- `l3q`: 1.8V -> `dovdd`
- `l2q`: 1.2V -> `dvdd`
- `l5q`: 2.8V -> `avdd`
- `tlmm`: `reset => 15`, `pwdn => 67`
- `clk`: `mclk3`, `24000000`
- `link-frequency`: `438000000`

### IR (Works — `ov9234` + PM8350C IR flood LED)
The IR camera uses a monochrome `ov9234` sensor on `cci0_i2c1` (`0x36`, chip ID `0x9734`, `1296x734`) routed to `CSIPHY3` combo upper half (`clock-lanes = <6>; data-lanes = <2>`), auto-unpacking `Y10_1X10` to `Y16` (`9,512,640` B per 5 frames, `low6_nz = 0`) and `Y10P` (`5,989,440` B) with automatic `ov9234-ir` illumination on PM8350C flash channels `<1>, <4>`. All 3 `libcamera` cameras enumerate under WirePlumber without `dma-buf provider` errors once `system_heap` is loaded with `video` group permissions.
- `l3q`: 1.8V -> `dovdd`
- `l6q`: 2.8V -> `avdd`
- `l2q`: 1.2V -> `dvdd`
- `tlmm`: `reset => 7`
- `clk`: `mclk4`, `19200000`
- `link-frequency`: `180000000`
- `ir-flash`: `pmc8280c_flash` channels `<1>, <4>` (`trigger = "ov9234-ir"`)

### Back (Works — `ov13b10`)
The back camera uses an `ov13b10` sensor on `cci1_i2c0` (`0x36`) routed to `CSIPHY2` (`4208x3120` `SGRBG10_1X10`/`pgAA` RAW capture verified live alongside privacy LED `flash_camr`). With `libcamera`, use a `4:3` stream such as `1600x1200` (selecting the full-FOV binned `2104x1560` mode) rather than `1280x720`, which picks the cropped `1364x768_120fps` mode (8.25 ms exposure cap).
- `l1q`: 1.2V -> `dvdd`
- `l7q`: 2.8V -> `avdd`
- `l3q`: 1.8V -> `dovdd`
- `tlmm`: `reset => 59`, `pwdn => 66`
- `mclk2`: `19200000`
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

EL2 / KVM via `slbounce` is currently **deferred** due to verified blockers on this unit:
- `SecureBoot enabled` with no firmware UI toggle; `systemd-boot` loads EFI drivers via UEFI `LoadImage` (enforcing UEFI `db`, not shim MOK).
- Tight internal `/efi` space (`~20 MB` free alongside both Linux UKIs).
- Extracted Windows 11 24H2 `tcblaunch.exe` (`10.0.26100.9818`) falls in the build range `slbounce` warns removed the early transition-back path.
- Booting into EL2 tears down QHEE, affecting PAS remoteprocs (`adsp`, `cdsp`, `slpi`, `qcom-iris`) unless pre-booted via `qebspil`.
- Device-specific MAC addresses use `dtbloader` (needs `systemd` integration).
