#!/bin/bash
# ============================================================
#  SplashBoot Offline Installer
#  Usage:
#    sudo bash install.sh            → use splash.bmp as-is
#    sudo bash install.sh --resize   → resize to screen resolution
# ============================================================

set -e

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

info()    { echo -e "${CYAN}[*]${NC} $1"; }
success() { echo -e "${GREEN}[✓]${NC} $1"; }
warn()    { echo -e "${YELLOW}[!]${NC} $1"; }
error()   { echo -e "${RED}[✗]${NC} $1"; exit 1; }

# ── Root check ────────────────────────────────────────────
if [[ $EUID -ne 0 ]]; then
  error "Run as root: sudo bash install.sh [--resize]"
fi

# ── Parse flags ───────────────────────────────────────────
RESIZE=0
for arg in "$@"; do
  [[ "$arg" == "--resize" ]] && RESIZE=1
done

# ── Script directory (pendrive folder) ───────────────────
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo ""
echo -e "${CYAN}╔══════════════════════════════════════╗${NC}"
echo -e "${CYAN}║     SplashBoot Offline Installer     ║${NC}"
echo -e "${CYAN}╚══════════════════════════════════════╝${NC}"
echo ""

# ── Check bundled files exist ─────────────────────────────
[[ -f "$SCRIPT_DIR/loader.efi" ]] || error "loader.efi not found in script folder"
[[ -f "$SCRIPT_DIR/splash.bmp" ]] || error "splash.bmp not found in script folder"
success "Bundled files found"

# ── Install dependencies ──────────────────────────────────
info "Installing required tools..."
if [[ $RESIZE -eq 1 ]]; then
  apt-get install -y imagemagick efibootmgr > /dev/null 2>&1
else
  apt-get install -y efibootmgr > /dev/null 2>&1
fi
success "Tools ready"

# ── Detect EFI partition ──────────────────────────────────
info "Detecting EFI partition..."
EFI_PART=$(lsblk -o NAME,FSTYPE,MOUNTPOINT | awk '/vfat.*\/boot\/efi/{print $1}' | tr -d '├─└─')
if [[ -z "$EFI_PART" ]]; then
  error "EFI partition not found. Is /boot/efi mounted?"
fi
DISK=$(lsblk -no PKNAME /dev/$EFI_PART)
PART_NUM=$(cat /sys/class/block/$EFI_PART/partition)
EFI_MOUNT="/boot/efi"
success "EFI: /dev/$EFI_PART on /dev/$DISK (partition $PART_NUM)"

# ── Handle splash image ───────────────────────────────────
WORK_DIR=$(mktemp -d)

if [[ $RESIZE -eq 1 ]]; then
  info "Detecting screen resolution..."
  if command -v xrandr &> /dev/null; then
    RESOLUTION=$(xrandr 2>/dev/null | grep '\*' | awk '{print $1}' | head -1)
  fi
  if [[ -z "$RESOLUTION" ]]; then
    RESOLUTION="1920x1080"
    warn "Could not detect resolution, defaulting to $RESOLUTION"
  else
    success "Resolution: $RESOLUTION"
  fi
  WIDTH=$(echo $RESOLUTION | cut -dx -f1)
  HEIGHT=$(echo $RESOLUTION | cut -dx -f2)

  info "Resizing splash image to $RESOLUTION..."
  convert "$SCRIPT_DIR/splash.bmp" \
    -resize "${WIDTH}x${HEIGHT}!" \
    -compress none -type TrueColor \
    BMP3:"$WORK_DIR/splash.bmp"
  success "Image resized"
else
  info "Using splash.bmp as-is..."
  cp "$SCRIPT_DIR/splash.bmp" "$WORK_DIR/splash.bmp"
  success "Image ready"
fi

# ── Install to EFI partition ──────────────────────────────
info "Installing to EFI partition..."
INSTALL_DIR="$EFI_MOUNT/EFI/SplashBoot"
mkdir -p "$INSTALL_DIR"
cp "$SCRIPT_DIR/loader.efi" "$INSTALL_DIR/loader.efi"
cp "$WORK_DIR/splash.bmp"   "$INSTALL_DIR/splash.bmp"
success "Files copied to $INSTALL_DIR"

# ── Write config.txt ──────────────────────────────────────
info "Writing config..."
cat > "$INSTALL_DIR/config.txt" << EOF
boot=\EFI\ubuntu\shimx64.efi
image= x=0 y=0 path=splash.bmp
resolution=0x0
log=0
debug=0
EOF
success "Config written"

# ── Register EFI boot entry ───────────────────────────────
info "Registering boot entry..."
EXISTING=$(efibootmgr | grep "SplashBoot" | grep -oP 'Boot\K[0-9A-Fa-f]+' || true)
if [[ -n "$EXISTING" ]]; then
  warn "Removing old SplashBoot entry..."
  efibootmgr -B -b "$EXISTING" > /dev/null
fi

efibootmgr --create \
  --disk /dev/$DISK \
  --part $PART_NUM \
  --label "SplashBoot" \
  --loader '\EFI\SplashBoot\loader.efi' > /dev/null
success "Boot entry registered"

# ── Show result ───────────────────────────────────────────
info "Boot order:"
efibootmgr | grep -E "BootOrder|SplashBoot|ubuntu"

# ── Cleanup ───────────────────────────────────────────────
rm -rf "$WORK_DIR"

echo ""
echo -e "${GREEN}╔══════════════════════════════════════╗${NC}"
echo -e "${GREEN}║    Done! Reboot to see your splash   ║${NC}"
echo -e "${GREEN}╚══════════════════════════════════════╝${NC}"
echo ""
warn "Splash appears briefly after manufacturer logo."
warn "If nothing shows, firmware may not support BGRT."
echo ""
