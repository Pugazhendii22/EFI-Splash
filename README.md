# EFI-Splash

> Custom boot splash for Ubuntu — from EFI to Plymouth, fully working on InsydeH2O firmware.

---

## What is this?

EFI-Splash is a custom boot splash system I built for Ubuntu after discovering that standard approaches (direct BGRT patching, firmware logo replacement) don't work on InsydeH2O-based laptops for Linux.

Through deep investigation of the UEFI boot chain, ACPI BGRT tables, GOP framebuffer rendering, and firmware behavior differences between Windows and Linux boot paths — I developed a working solution that displays a custom image at boot on machines where firmware-level BGRT rendering is restricted.

This repo documents all three approaches I built and tested, from EFI-level to OS-level.

---

## The Problem

Most laptops with InsydeH2O firmware (common in Acer, HP, Lenovo) will:

- Display the manufacturer logo using the **ACPI BGRT table** during early boot
- Re-render the BGRT image only when loading the **Windows bootloader**
- **Ignore BGRT re-rendering entirely for Linux boot paths**

This means standard BGRT-patching EFI applications that work on Windows simply show a black screen on Linux — the BGRT is patched in memory but the firmware never re-renders it.

---

## How I Solved It

After investigating the UEFI boot chain, I identified three layers where a custom splash can be injected:

| Layer | Method | Works on InsydeH2O + Linux |
|-------|--------|---------------------------|
| EFI (pre-OS) | BGRT patching only | ❌ Black screen |
| EFI (pre-OS) | BGRT patch + GOP framebuffer render | ✅ Works |
| OS-level | GRUB background + Plymouth | ✅ Works |

The key insight: **GOP (Graphics Output Protocol) framebuffer rendering** works regardless of firmware behavior — the EFI app draws directly to the screen before chainloading the OS bootloader.

---

## Approaches

### Approach 1 — EFI Splash (GOP Framebuffer)

A custom EFI application written in C that:

1. Locates and patches the **ACPI BGRT table** with a custom BMP
2. Directly renders the BMP to the **GOP framebuffer** (bypasses firmware BGRT re-render restriction)
3. Holds the image for a configurable duration
4. **Chainloads** `shimx64.efi` → GRUB → Ubuntu

**Key technical details:**
- BGRT struct allocated in `EfiACPIReclaimMemory` (firmware-persistent memory)
- XSDT entry pointer replaced, not just field patching
- GOP `Blt()` used for direct pixel rendering (bottom-up BMP row conversion)
- BMP loaded from same directory as EFI binary

**Boot chain:**
```
Firmware → Manufacturer logo
    ↓
SplashBoot/loader.efi (EFI-Splash)
    ↓
BGRT patched + image drawn to GOP framebuffer
    ↓
\EFI\ubuntu\shimx64.efi → GRUB → Ubuntu
```

**Files:**
- `SplashBoot-Install/loader.efi` — prebuilt EFI binary
- `SplashBoot-Install/install.sh` — offline installer for any Ubuntu machine

---

### Approach 2 — GRUB + Plymouth

An OS-level splash that activates after the firmware hands off display control:

- **GRUB background** — image shown during GRUB timeout
- **Plymouth theme** — fullscreen image shown during kernel boot
- Auto-detects screen resolution via `xrandr`
- Supports multi-image rotation (random pick from `images/` folder)
- Includes a **systemd safety revert service** in case of boot issues

**Files:**
- `setup_grub_splash.sh` — full automated setup
- `revert_grub_splash.sh` — full automated revert

---

### Approach 3 — Research & Investigation

A documented investigation of why BGRT patching fails on InsydeH2O for Linux, including:

- UEFI boot chain analysis
- ACPI BGRT table structure
- Firmware display stack locking behavior
- Windows vs Linux boot path differences
- Memory type requirements (`EfiACPIReclaimMemory` vs `EfiBootServicesData`)
- XSDT pointer replacement vs field patching

See [`RESEARCH.md`](RESEARCH.md) for the full write-up.

---

## Quick Start

### EFI Splash (Recommended)

**Requirements:**
- Ubuntu (or any Linux with GRUB + shim)
- Secure Boot **disabled**
- x86_64 machine

**Install from pendrive (offline):**

```bash
# Copy SplashBoot-Install/ folder to target machine
sudo bash install.sh           # use splash.bmp as-is
sudo bash install.sh --resize  # auto-resize to screen resolution
sudo reboot
```

**config.txt options:**

```ini
boot=\EFI\ubuntu\shimx64.efi   # chainload target
image= x=0 y=0 path=splash.bmp # splash image and position
resolution=0x0                  # 0x0 = max available
log=0                           # 1 to enable logging
debug=0                         # 1 to pause before boot
```

---

### GRUB + Plymouth

```bash
# Place your image as background.png in the same folder
sudo bash setup_grub_splash.sh

# To revert
sudo bash revert_grub_splash.sh
```

---

## Prepare Your Splash Image

Convert any PNG to the correct BMP format:

```bash
# Detect your resolution
xrandr | grep '*'

# Convert and resize
convert your-image.png \
  -resize 1366x768! \
  -compress none \
  -type TrueColor \
  BMP3:splash.bmp
```

---

## Tested On

| Machine | Firmware | Result |
|---------|----------|--------|
| Acer TravelLite (AMD Ryzen 5 7430U) | InsydeH2O | ✅ Working |

> If you test on other machines, open an issue or PR with your results.

---

## How It Works — Technical Summary

### Why BGRT alone fails on Linux

InsydeH2O firmware re-renders the BGRT splash image only when the chainloaded application is the Windows Boot Manager. For Linux (shimx64.efi), it skips this re-render entirely. This is likely an OEM firmware behavior tied to Microsoft branding agreements.

### Why GOP rendering works

The EFI application calls `gop->Blt()` to write pixels directly to the linear framebuffer before chainloading. Since the firmware does not clear the screen between EFI app exit and GRUB startup on most machines, the image remains visible.

### Memory type matters

BGRT structs must be allocated in `EfiACPIReclaimMemory` — firmware treats this as persistent ACPI data. Allocating in `EfiBootServicesData` causes the firmware to ignore the patched table.

---

## References

- UEFI Specification 2.x — ACPI BGRT table structure
- ACPI Specification — XSDT, RSDP, SDT header formats
- GNU EFI library — EFI protocol headers
- Open source EFI projects and community research on BGRT behavior

---

## License

MIT License. See [LICENSE](LICENSE) for details.

---

## Author

**Pugazhendi** — BCA Student, Christ Arts and Science College, Puducherry  
Cybersecurity enthusiast | SOC Analyst in training | UEFI/EFI systems explorer
