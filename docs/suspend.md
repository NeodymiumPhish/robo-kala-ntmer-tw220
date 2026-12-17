# Deep Sleep (`s2idle` / `AOSD`) on the Ntmer TW220

Out of the box on mainline `sc8280xp`, `s2idle` on the TW220 hangs/resets or fails to enter SoC deep sleep (`qcom_stats/aosd` and `cxsd` stay at `0`), draining ~`0.8`–`1.2 W` with the screen off.

With the release patch series (`0026`, `0028`, `0030`, `0031`, `0036`–`0038`, `0040`, `0043`–`0044`) and `CONFIG_HOTPLUG_PCI_PCIE=y` in [kernel/tw220.config](../kernel/tw220.config), the tablet enters full `AOSD` (`bi_tcxo` `xo.lvl` off, `DDR` self-refresh, `ADSP`/`CDSP`/`SLPI` asleep, `CX` at retention `hlvl 1`) out of the box with all USB wakeups enabled.

---

## Root causes and fixes included in `kernel/patches/`

| Area | Patch / Config | Why it is required |
|---|---|---|
| Native PCIe hotplug (`D3cold`) | `CONFIG_HOTPLUG_PCI_PCIE=y` (`tw220.config`) | With `CONFIG_ACPI=y`, PCIe root ports reporting hotplug stay in `D0` unless `pciehp` is built in, keeping NVMe/Wi-Fi links and `DDR` interconnect votes up. |
| PCIe GDSC collapse | `0026-clk-qcom-gcc-sc8280xp-let-the-PCIe-GDSCs-collapse-in.patch` | Marks PCIe GDSCs `PWRSTS_OFF_ON` so they power off instead of staying powered when the links enter D3. |
| PCIe `PCI0` BCM wake vote | `0040-tw220-interconnect-qcom-sc8280xp-mark-pci0-keepalive.patch` | Once both PCIe links power off and call `icc_disable()`, waking without a `PCI0` vote in the RPMh wake set resets the board. `bcm_pci0.keepalive = true` holds `PCI0` = 1 in `AMC`/`WAKE` while keeping `SLEEP = 0`. |
| USB `dwc3` CX rail vote | `0028-usb-dwc3-qcom-legacy-drop-the-CX-performance-vote-ac.patch` | `dwc3` forbids host-mode runtime PM, leaving `CX` pinned at nominal `256` across system suspend; `0028` drops/restores the glue performance vote across suspend/resume. |
| PCIe `qcom` CX rail vote | `0030-PCI-qcom-drop-the-rail-vote-in-suspend-when-there-is.patch` | `sc8280xp` PCIe nodes have bare `required-opps` without OPP tables (`use_pm_opp == false`); `0030` drops/restores the genpd performance vote when `pcie->pci->suspended`. |
| DSI PHY `iface` XO ref | `0036-tw220-drm-msm-dsi-phy-unprepare-iface-clk-on-suspend.patch` | `dsi_phy.c` left `disp0_cc_mdss_ahb_clk` prepared across suspend (`pm_clk_suspend()` disables without unpreparing), keeping `bi_tcxo` (`xo.lvl`) ON. |
| USB PHY XO refs & spurious wakes | `0037-tw220-phy-qcom-usb-unprepare-clks-on-system-suspend.patch` | All 10 QCOM USB PHYs kept `bi_tcxo` prepared across `s2idle`. Gates `snps-femto-v2`, `qmp-usb`, and `qmp-combo` clocks in `suspend_late`/`resume_early` **without** enabling autonomous mode (which triggered spurious level-high `ss_phy_*` PDC wakeups). |
| `gcc`/`gpucc` `sync_state()` | `0038-tw220-drm-msm-adreno-attach-gmu-driver-for-sync-state.patch` | Attaches a minimal `adreno-gmu` platform driver (`.driver_managed_dma = true`) to `3d6a000.gmu` so `gcc`/`gpucc` reach `sync_state()` at boot and unused `ufs_*` / `hlos1_vote_*_mmu_tbu*` GDSCs power off. |
| `sc8280xp` `CX` sleep retention | `0031-tw220-pmdomain-qcom-rpmhpd-sc8280xp-cx-retention.patch` | Full CX collapse (`hlvl 0`) survives sleep entry but triggers a firmware reset on wake on the TW220. Scoped to `sc8280xp_cx` only: sets `sleep_ret_corner = 1` (retention) and `keep_wake_on_off = true`. |
| DP hot-unplug runtime PM | `0043-drm-msm-dp-balance-pm-runtime-refcount-on-repeated-plug-and-detect.patch` | Both `msm_dp_hpd_plug_handle()` and `msm_dp_bridge_detect()` acquire `pm_runtime_resume_and_get()`, while `msm_dp_hpd_unplug_handle()` drops a single reference when clearing `dp->plugged`. Balancing duplicate plug/detect references lets `ae90000`/`ae98000` return to `suspended` while awake after unplug. |

---

## Verified Measurements

- **30-minute unplugged battery sleep soak (Kernel `#20`, dongle-free, `KB051` keyboard cover attached, all USB wakeups enabled):**
  - Battery energy: `40286 -> 40232 mWh` (`54 mWh` over `1805 s`) = **`0.108 W`** average (~`0.27 %/h`, ~15 days standby; caveat: started at 99% SoC).
  - Residencies: `aosd` `1194.78 s` (`66.2%`, `+23` entries, final stretch `295 s` uninterrupted), `ddr` `1794.93 s` (`99.4%`), `adsp` `1798.30 s` (`99.6%`).
- **Cleaned release build (Kernel `#22`, with USB-C RTL8153 dongle + `KB051`, all 8 `hlos1_vote_*_mmu_tbu*_gdsc` domains `off-0` with zero SMMU errors):**
  - 60 s `rtcwake -m freeze -s 60` right after boot (`K22rel-1`): `aosd` `0 -> 1` for **`60.73 s` continuous** (`1,165,981,696` ticks), `ddr` `0 -> 1` (`60.73 s`), `adsp` `+66.11 s`, woken by `pm8xxx_rtc_alarm` (IRQ 245) with zero `ss_phy_*`/`dp_hs_phy_*`/`dm_hs_phy_*` interrupts.
- **Clean UKI cmdline without `clk_ignore_unused` / `pd_ignore_unused` (`s1-clean` UKI):**
  - Boots cleanly across two consecutive reboots with zero new kernel errors, `ae90000`/`ae98000` DP controllers and `aa00000.video-codec` (`qcom-iris`) autosuspended, and enters continuous `AOSD` on settled 20 s `rtcwake -m freeze -s 20` runs: **`20.38 s`** (`391,328,768` ticks, `ddr` `20.38 s`, `adsp` `22 -> 23`, `cxsd = 0`, zero `ss_phy_*` IRQs) on initial boot, and **`20.49 s`** (`393,439,232` ticks, `ddr` `20.49 s`, `adsp` `29 -> 30`, `cxsd = 0`, zero `ss_phy_*` IRQs) after a clean reboot.
- **`SLPI` (`qcslpi8280.mbn`) note:** Manually starting `remoteproc0` (`SLPI`) without SSC userspace blocks `DDR` low-power and `AOSD` even after stopping `remoteproc0`, until reboot. When configured with `hexagonrpc` + `libssc` + `iio-sensor-proxy` and [sensors/](../sensors/) (verified on `s2d` UKI with `tw220-cdsp.service` and sensors active), a settled cold-boot 20 s `rtcwake -m freeze -s 20` enters continuous `AOSD`: `aosd` `0 -> 2` (**`+20.89 s`**), `ddr` `0 -> 6` (`+20.91 s`), `adsp` `+26.25 s`, `cdsp` `+27.73 s`, `slpi` `+27.73 s`, `cxsd = 0`, `boot_id` unchanged.
- **Cameras (`ov13b10`/`gc5035`/`ov9234` + IR flood LED) note:** After capture ends, `titan_top_gdsc` returns to `off-0`, the PM8350C `ov9234-ir` trigger turns off (`brightness = 0`), and camera regulator enable counts drop to `0`, preserving `AOSD` (`rtcwake -m freeze -s 20` on `s2e` enters `aosd` `0 -> 1` for `+20.5 s`, `ddr` `0 -> 1`, `cxsd = 0`).

---

## Debugging Power / Suspend Regressions

If you need tracing, `pm_test`, or ramoops while debugging another kernel version:
1. Build with `EXTRA_CONFIG=kernel/tw220-debug.config bash kernel/build.sh ./tw220-linux` (enables `FTRACE`, `PM_DEBUG`, `PM_SLEEP_DEBUG`, `PSTORE_RAM`).
2. Add `DEBUG_ARGS="drm.debug=0x1e log_buf_len=16M"` when calling `boot/make-uki.sh` if debugging display/DRM suspend paths.
3. Inspect `/sys/kernel/debug/qcom_stats/{aosd,ddr,adsp}`, `/sys/kernel/debug/pm_genpd/pm_genpd_summary`, and `/sys/devices/platform/soc@0/*/state_synced` after boot and across `sudo rtcwake -m freeze -s 20`.
