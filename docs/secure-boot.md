# Secure Boot and Internal ESP on the TW220

The Ntmer TW220 firmware (`6.0.230710.BOOT.MXF.1.1.c1-00033-MAKENA-1`) enforces Secure Boot with no firmware option to turn it off, and has three specific UEFI quirks that any Linux distro must work around:

1. **Ships without `Microsoft UEFI CA 2023` in `db`:** Factory `db` usually holds only Windows PCA 2011.
2. **Checks only the first Authenticode signature on an EFI binary:** openSUSE's dual/triple-signed `shim` fails silently unless extra signatures before `Microsoft UEFI CA 2023` are stripped (`boot/shim-keep-signature.py`).
3. **Never boots USB media and ignores `BootNext`:** It only follows `BootOrder` on the internal NVMe EFI System Partition (`ESP`, ~256 MB shared with Windows).

---

## 1. Enroll `Microsoft UEFI CA 2023` in UEFI `db` (Windows, once)

First run [../firmware/collect-tw220-firmware.ps1](../firmware/collect-tw220-firmware.ps1) in an elevated PowerShell on Windows:

```powershell
powershell -ExecutionPolicy Bypass -File .\firmware\collect-tw220-firmware.ps1 -Dest D:\tw220-fw
```

Check the `--- Secure Boot ---` and `--- BitLocker ---` output:
- **Save your BitLocker recovery key** (`aka.ms/myrecoverykey`) if BitLocker is enabled.
- If `db contains 'Microsoft UEFI CA 2023'` is already `True` (or if your chosen shim is signed with `Microsoft Corporation UEFI CA 2011` and that is `True`), skip ahead to section 2.
- If **both** are `False`, note that Windows' built-in Secure Boot update task (`AvailableUpdates = 0x1000`, `TpmTasks.dll`) applies known issue `KI_10` to Snapdragon 8cx platforms and skips the `db` update when `UefiSecAppVersionRT` is missing (logging event `1803`).

What works is applying Microsoft's own KEK-authenticated `DBUpdate3P2023` signed payload directly from an elevated PowerShell after backing up your existing Secure Boot variables and suspending BitLocker:

```powershell
mkdir $HOME\tw220-secureboot-backup -Force
Get-SecureBootUEFI -Name PK  -OutputFilePath $HOME\tw220-secureboot-backup\PK.bin
Get-SecureBootUEFI -Name KEK -OutputFilePath $HOME\tw220-secureboot-backup\KEK.bin
Get-SecureBootUEFI -Name db  -OutputFilePath $HOME\tw220-secureboot-backup\db.bin
Get-SecureBootUEFI -Name dbx -OutputFilePath $HOME\tw220-secureboot-backup\dbx.bin

# Save C:\Windows\System32\SecureBootUpdates\DBUpdate3P2023.{bin,p7} (content + pkcs7) from Windows
Suspend-BitLocker -MountPoint C: -RebootCount 3
Set-SecureBootUEFI -Name db `
  -Time 2010-03-06T19:17:21Z `
  -ContentFilePath <path-to-DBUpdate3P2023.content.bin> `
  -SignedFilePath <path-to-DBUpdate3P2023.signature.p7> `
  -AppendWrite
```

> **Note:** Writing UEFI `db` with `-AppendWrite` persists across reboots and cannot be undone from Windows without a KEK-signed update.

---

## 2. Create your MOK key

Run on your Linux build host (keeps the private key outside the repo and off the ESP):

```bash
bash boot/make-mok.sh
```

Default output directory is `~/.tw220-keys` (or pass a custom path / set `KEYDIR=...`):
- `MOK.key` (mode `600`, private signing key — never copy to the ESP or tablet)
- `MOK.crt` (PEM public cert for `sbsign`)
- `MOK.cer` (DER cert enrolled via MokManager)

---

## 3. Obtain shim + MokManager + `systemd-boot`

You need:
- **`shim-opensuse.efi` + `MokManager.efi`** from openSUSE Tumbleweed's `aarch64` `shim` (`16.1+`) package (signed by both `Microsoft UEFI CA 2023` and SUSE; **do not** use Fedora's shim because its MokManager is not signed by a key your shim trusts).
- **`systemd-bootaa64.efi`** and **`linuxaa64.efi.stub`** from your distro's `systemd-boot` / `systemd` `aarch64` package.

---

## 4. Stage & install the internal ESP (~256 MB budget)

[../boot/make-esp.sh](../boot/make-esp.sh) strips `shim` down to its `Microsoft UEFI CA 2023` signature using [../boot/shim-keep-signature.py](../boot/shim-keep-signature.py), signs `systemd-bootaa64.efi` as `EFI/tw220/grub.efi` (the filename `shim` chains by default), copies `MokManager.efi` + `TW220-MOK.cer`, and places your signed Unified Kernel Image(s) (`UKI`) under `EFI/Linux/`:

```bash
SHIM=/path/to/shim-opensuse.efi \
MM=/path/to/MokManager.efi \
SDBOOT=/path/to/systemd-bootaa64.efi \
bash boot/make-esp.sh ./esp ./tw220.efi
```

Copy `./esp` to Windows on the tablet and run from an elevated PowerShell:

```powershell
powershell -ExecutionPolicy Bypass -File .\boot\install-internal-esp.ps1 -Stage C:\path\to\esp -LinuxFirst
```

This creates a `"TW220 Linux"` UEFI entry pointing to `\EFI\tw220\shimaa64.efi` without modifying `\EFI\Microsoft` or `\EFI\Boot`.

On first boot:
1. `shim` launches `MokManager.efi` automatically (or press a key during the boot delay).
2. Choose **Enroll key from disk**, browse the internal ESP to `EFI\tw220\TW220-MOK.cer`, confirm, and reboot.
3. `systemd-boot` now loads your signed UKI from `EFI\Linux\*.efi` (and keeps Windows Boot Manager in the menu).

Because the internal ESP is ~256 MB shared with Windows, keep each UKI compact (~65–75 MB) using the slim initramfs configs in [../initramfs/](../initramfs/) and leave room for at most one fallback UKI.
