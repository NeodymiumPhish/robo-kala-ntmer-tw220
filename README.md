# Robo & Kala (Ntmer TW220), a 8cx Gen 3 Tablet

This repo contains the efforts in supporting Linux on the Robo & Kala.

## Feature Support
| Feature             | Status                                                       |
|---------------------|----------------------------------------------------------------|
| Audio               | works, No speaker protection                                 |
| - Mic               | works                                                        |
| - Speakers          | works                                                        |
| Backlight           | works [display](#display)                                    |
| Bluetooth           | works                                                        |
| Camera              | in progress, see [camera](#Camera)                           |
| Charge              | works                                                        |
| Display             | works                                                        |
| GPU                 | works                                                        |
| Keyboard & Touchpad | connected over usb                                           |
| Lid                 | works                                                        |
| Pcie NVMe           | works                                                        |
| Power & Volume keys | works                                                        |
| Sensors             | works                                                        |
| Suspend             | works, ~1% per 90 minutes, AOSD 20 minutes                   |
| Touchscreen         | works                                                        |
| USB                 | works                                                        |
| - DP Alt Mode       | works							     |
| Video Acceleration  | Iris (upstream status is in progress, same status as on x13s |
| Wi-Fi               | works                                                        |
| EL2                 | in progress                                                  |

## Secure boot
Unfortunately the Robo & Kala is locked in secure boot. I haven't found a way to disable this.
Fortunately the Robo & Kala can be booted in secure boot mode. This has become possible recently:
1. Microsoft has released a signed dbupdate containing the third-party 2023 key.
2. Vendors (Red Hat, Opensuse, etc.) have released updated versions of their shim (16.1) signed by the third-party 2023 key.

To boot linux on the Robo & Kala two steps must be taken:
1. Apply the dbupdate
2. Download shim from a vendor of choice. (Fedora shim is not usable, since the mokmanager is wrongly signed)
3. Generate a MOK key/crt
4. Generate a UKI containing the linux kernel, devicetree, and optionally an initrd. Sign this UKI
5. Install systemd-boot, sign systemd-boot, and copy to EFI partition.
6. copy the shim, the public key, and the UKI to the EFI partition
7. reboot, enroll the MOK key.
8. reboot, boot systemd-boot/linux.

## Display
See 'panel-sharp-n1-rm69380.c' for the panel driver. Driver needs cleaning.
DSI configuration + init sequence has been substracted from panel.xml.

## Altmode
Works. Usb mux requires a control pin driven high with bias-pull-up:
```
control-pins {
	pins = "gpio167/50";
	function = "gpio";
	bias-pull-up;
	drive-strength = <2>;
	output-high;
};
```

## Camera

### Front
The front camera uses a gc5035 sensor. Two drivers exist:
 - https://lore.kernel.org/all/20200902224813.14283-4-tfiga@chromium.org/
 - https://lore.kernel.org/all/20261009072733.39877-1-nicfio@gmail.com/

Specifications:
 - l3q: 1.8v -> iovdd
 - l2q: 1.2v -> dvdd
 - l5q: 2.8v -> avdd
 - tlmm: reset => 15, pwdn => 67
 - clk: mclk3, 24000000
 - link-frequency: 438000000

### IR
The IR camera uses a ov9234 sensor. This is the black/white version of ov9734.
The ov9734 is upstream but misses the following:
 - OF support
 - Missing mode for black/white
 - Missing regulator/clk setup
 - Assumes clk of 192000000
Correct register/mode setup: https://github.com/carboniste-it/ipu6-ir-face/blob/main/dkms/ov9234.c

Specifications
 - l3q: 1.8v -> dovdd
 - l6q: 2.8v -> avdd
 - l2q: 1.2v -> dvdd
 - tlmm: reset => 7
 - clk: mclk4, 24000000
 - link-frequency: 180000000

### Back
The back camera uses a ov13b10 sensor. Driver is upstream but misses the following:
 - OF support
 - Assumes clk of 192000000

Specifications
 - l1q: 1.2v -> dvdd
 - l7q: 2.8v -> avdd
 - l3q: 1.8v -> dovdd
 - tlmm: reset => 59, pwdn => 42
 - mclk2: 24,000,000
 - link-frequency: 560000000

## Wifi & Bluetooth
Support is upstream in linux-firmware. Needed binaries:
- ath11k/WCN6855/hw2.1/board-2.bin
- ath11k/WCN6855/hw2.1/amss.bin
- ath11k/WCN6855/hw2.1/m3.bin
- qca/wcnhpbtfw21.tlv
- qca/wcnhpnv21g.bin
- qca/hpnv21g.bin
- qcom/a660_gmu.bin
- qcom/a660_sqe.fw

mac-addresses for wifi & bluetooth need to be extracted from windows. Can be set in devicetree.


## Secure Boot && EL2
Loading drivers under secure boot is not possible. sltest.efi/slbounce.efi can't be loaded. A patched systemd is needed which contains slbounce.
For loading adsp/cdsp/slpi from el2 there is qebspil. Qebspil has to be integrated into systemd to work.
For mac-adresses there is dtbloader. This also needs to be integrated into systemd to work.
