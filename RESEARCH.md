# RESEARCH.md — EFI Boot Splash on InsydeH2O Firmware

> A technical investigation into why BGRT patching fails for Linux on InsydeH2O firmware, and how GOP framebuffer rendering solves it.

---

## Background

When I set out to display a custom boot splash on my Ubuntu machine (Acer TravelLite, InsydeH2O firmware), I expected the standard approach — patching the ACPI BGRT table — to work. It didn't. This document records the full investigation.

---

## The UEFI Boot Chain

```
Power on
    ↓
Firmware POST (hardware init)
    ↓
Firmware displays manufacturer logo (reads BGRT table)
    ↓
Firmware selects boot entry from NVRAM (efibootmgr order)
    ↓
Loads and executes EFI application (.efi binary)
    ↓
EFI app chainloads next bootloader (shim → GRUB)
    ↓
GRUB loads kernel
    ↓
Linux boots
```

The BGRT (Boot Graphics Resource Table) is an ACPI table that points to a BMP image in memory. The firmware reads this table during POST and displays the image as the boot logo. The idea behind BGRT patching is: replace the BMP pointer before the firmware renders it, and your custom image shows instead.

---

## ACPI BGRT Table Structure

```c
typedef struct {
    // Standard ACPI SDT header (36 bytes)
    char     signature[4];    // "BGRT"
    uint32_t length;
    uint8_t  revision;
    uint8_t  checksum;
    char     oem_id[6];
    char     oem_table_id[8];
    uint32_t oem_revision;
    uint32_t asl_compiler_id;
    uint32_t asl_compiler_revision;
    // BGRT-specific fields
    uint16_t version;         // must be 1
    uint8_t  status;          // bit 0 = displayed, bits 1-2 = orientation
    uint8_t  image_type;      // 0 = BMP
    uint64_t image_address;   // physical address of BMP in memory
    uint32_t image_offset_x;  // top-left X position
    uint32_t image_offset_y;  // top-left Y position
} ACPI_BGRT;
```

The BGRT is referenced from the **XSDT** (Extended System Description Table), which is pointed to by the **RSDP** (Root System Description Pointer) in firmware memory.

---

## Attempt 1 — Direct Field Patching

**Approach:** Locate the BGRT table via RSDP → XSDT, overwrite `image_address` to point to a new BMP in memory, recompute ACPI checksum.

**Result:** Black screen on Linux. BGRT was patched successfully in memory but firmware never re-rendered it.

**Finding:** The firmware renders the BGRT logo only once during POST, before any EFI application runs. By the time our EFI app executes, the render window is already closed.

---

## Attempt 2 — Memory Type Investigation

**Hypothesis:** Maybe the firmware ignores our patched BMP because it's in the wrong memory type.

Standard heap allocations in EFI use `EfiBootServicesData` — this memory is reclaimed after `ExitBootServices()` and may be ignored by firmware for ACPI purposes.

**Fix:** Allocate the new BGRT struct and BMP buffer in `EfiACPIReclaimMemory` — the memory type the firmware treats as persistent ACPI data.

Additionally, instead of just patching the existing BGRT fields, replace the **XSDT entry pointer** to point to a completely new BGRT struct. This ensures the firmware reads our struct, not a cached version of the original.

**Result:** Still black screen on Linux. BGRT patching was now correct, but firmware still didn't re-render.

---

## Key Discovery — Windows vs Linux Boot Path

**Observation:** The same BGRT patching approach worked when the machine had Windows installed.

**Investigation:** When the chainloaded application is `\EFI\Microsoft\Boot\bootmgfw.efi` (Windows Boot Manager), InsydeH2O re-renders the BGRT after the EFI application runs. When chainloading `\EFI\ubuntu\shimx64.efi`, it does not.

**Conclusion:** InsydeH2O has **Windows-specific BGRT re-render logic**. This is almost certainly tied to OEM firmware agreements with Microsoft — the firmware is designed to show a branded splash during Windows boot but not for other OS loaders.

This is a firmware-level restriction, not a bug. No amount of BGRT patching will make it work for Linux on this firmware.

---

## Solution — GOP Framebuffer Rendering

**GOP (Graphics Output Protocol)** is a UEFI protocol that provides direct access to the linear framebuffer. Any EFI application can call `gop->Blt()` to write pixels directly to the screen — no firmware cooperation needed.

**Approach:**
1. Patch BGRT as before (for completeness / compatibility with other firmware)
2. Call `gop->Blt(EfiBltBufferToVideo)` to render the BMP directly to framebuffer
3. Stall for a configurable duration (default 3 seconds)
4. Chainload shimx64

**Key implementation detail — BMP row order:**  
BMP files store rows bottom-up. The GOP framebuffer expects top-down. Each row must be read in reverse order when converting BMP pixels to `EFI_GRAPHICS_OUTPUT_BLT_PIXEL` format.

```c
// BMP rows are stored bottom-up
for (int y = 0; y < bmp_h; y++) {
    UINT8* src = pixel_data + (bmp_h - 1 - y) * pitch;
    for (int x = 0; x < bmp_w; x++) {
        row[x].Blue     = src[0];
        row[x].Green    = src[1];
        row[x].Red      = src[2];
        row[x].Reserved = 0;
        src += (bpp / 8);
    }
    gop->Blt(gop, row, EfiBltBufferToVideo,
        0, 0, dest_x, dest_y + y, bmp_w, 1, 0);
}
```

**Result:** ✅ Custom splash image displays correctly on InsydeH2O + Linux.

---

## Why the Screen Stays Visible

A valid concern: does the firmware clear the screen after our EFI app exits and before GRUB starts?

On the test machine (Acer TravelLite, InsydeH2O), the answer is **no** — the framebuffer content persists between EFI application exit and GRUB startup. This means the GOP-rendered image remains visible until GRUB overwrites it.

This behavior may vary on other firmware. On machines where the firmware does clear the screen, the Plymouth approach (OS-level) is the reliable fallback.

---

## Summary of Findings

| Finding | Detail |
|---------|--------|
| BGRT render window | Closes before any EFI app runs |
| Memory type | Must use `EfiACPIReclaimMemory` for BGRT struct |
| XSDT replacement | Required — field patching alone is insufficient |
| InsydeH2O behavior | Re-renders BGRT only for Windows boot path |
| GOP rendering | Works regardless of firmware BGRT behavior |
| Framebuffer persistence | Survives EFI app exit on tested hardware |

---

## References

- UEFI Specification 2.x, Section 12 — Protocols: Console Support
- ACPI Specification 6.x, Section 5.2.22 — Boot Graphics Resource Table
- UEFI Forum — EFI_GRAPHICS_OUTPUT_PROTOCOL
- Linux kernel BGRT implementation (`drivers/acpi/bgrt.c`)
- Community research on InsydeH2O firmware behavior
