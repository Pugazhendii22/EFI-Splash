#!/bin/bash
# Full Revert — Remove everything installed by setup_grub_splash.sh

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

echo -e "${RED}"
echo "╔══════════════════════════════════════════╗"
echo "║         Boot Splash Full Revert          ║"
echo "╚══════════════════════════════════════════╝"
echo -e "${NC}"

# ─────────────────────────────────────────
# STEP 1: Revert GRUB config
# ─────────────────────────────────────────
echo -e "${YELLOW}[1/5] Reverting GRUB config...${NC}"
if [ -f /etc/default/grub.bak ]; then
  sudo cp /etc/default/grub.bak /etc/default/grub
  echo "      Restored from backup OK"
else
  echo -e "${RED}      No backup found at /etc/default/grub.bak${NC}"
  echo "      Manually remove these lines from /etc/default/grub if present:"
  echo "        GRUB_TERMINAL_OUTPUT, GRUB_GFXMODE, GRUB_GFXPAYLOAD_LINUX, GRUB_BACKGROUND"
fi
sudo update-grub

# ─────────────────────────────────────────
# STEP 2: Remove background images
# ─────────────────────────────────────────
echo -e "${YELLOW}[2/5] Removing background images...${NC}"
sudo rm -f /boot/grub/background.png
# Remove from theme dir if exists
THEME_LINE=$(grep "^GRUB_THEME" /etc/default/grub 2>/dev/null || true)
if [ -n "$THEME_LINE" ]; then
  THEME_FILE=$(echo "$THEME_LINE" | cut -d'"' -f2)
  THEME_DIR=$(dirname "$THEME_FILE")
  sudo rm -f "$THEME_DIR/background.png"
  echo "      Removed from theme dir: $THEME_DIR"
fi
echo "      Removed from /boot/grub/"

# ─────────────────────────────────────────
# STEP 3: Remove Plymouth theme
# ─────────────────────────────────────────
echo -e "${YELLOW}[3/5] Removing Plymouth theme...${NC}"
PLYMOUTH_THEME_NAME="custom-splash"
PLYMOUTH_THEME_DIR="/usr/share/plymouth/themes/$PLYMOUTH_THEME_NAME"

if [ -d "$PLYMOUTH_THEME_DIR" ]; then
  # Reset plymouth to default theme first
  sudo plymouth-set-default-theme -R ubuntu-text 2>/dev/null || \
  sudo plymouth-set-default-theme -R bgrt 2>/dev/null || \
  sudo update-initramfs -u 2>/dev/null || true

  sudo update-alternatives --remove default.plymouth \
    "$PLYMOUTH_THEME_DIR/$PLYMOUTH_THEME_NAME.plymouth" 2>/dev/null || true

  sudo rm -rf "$PLYMOUTH_THEME_DIR"
  echo "      Plymouth theme removed OK"
else
  echo "      Plymouth theme not found, skipping"
fi

# ─────────────────────────────────────────
# STEP 4: Remove systemd auto-revert service
# ─────────────────────────────────────────
echo -e "${YELLOW}[4/5] Removing auto-revert systemd service...${NC}"
sudo systemctl stop grub-splash-revert.service 2>/dev/null || true
sudo systemctl disable grub-splash-revert.service 2>/dev/null || true
sudo rm -f /etc/systemd/system/grub-splash-revert.service
sudo rm -f /usr/local/bin/grub-revert-check.sh
sudo rm -f /var/tmp/grub_splash_ok
sudo systemctl daemon-reload
echo "      Systemd service removed OK"

# ─────────────────────────────────────────
# STEP 5: Clean up temp files
# ─────────────────────────────────────────
echo -e "${YELLOW}[5/5] Cleaning up temp files...${NC}"
rm -f /tmp/grub_background.png
echo "      Done"

echo ""
echo -e "${GREEN}╔══════════════════════════════════════════╗"
echo "║           Revert Complete!               ║"
echo "║                                          ║"
echo "║  GRUB config    ✓  restored              ║"
echo "║  Images         ✓  removed               ║"
echo "║  Plymouth       ✓  removed               ║"
echo "║  Systemd svc    ✓  removed               ║"
echo "║                                          ║"
echo "║  Run: sudo reboot                        ║"
echo -e "╚══════════════════════════════════════════╝${NC}"
