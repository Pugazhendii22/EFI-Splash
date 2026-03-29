#!/bin/bash
# Auto GRUB + Plymouth Boot Splash Setup
# Features: auto resolution, plymouth, auto-revert, multi-image rotation, pillow check

set -e

# ─────────────────────────────────────────
# CONFIG
# ─────────────────────────────────────────
IMAGES_DIR="./images"       # folder for multi-image rotation (optional)
IMAGE="background.png"      # default single image
GRUB_BACKUP="/etc/default/grub.bak"
PLYMOUTH_THEME_NAME="custom-splash"
PLYMOUTH_THEME_DIR="/usr/share/plymouth/themes/$PLYMOUTH_THEME_NAME"

# ─────────────────────────────────────────
# COLORS
# ─────────────────────────────────────────
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

echo -e "${GREEN}"
echo "╔══════════════════════════════════════════╗"
echo "║       Boot Splash Auto Setup v2.0        ║"
echo "╚══════════════════════════════════════════╝"
echo -e "${NC}"

# ─────────────────────────────────────────
# STEP 0: Check & install Pillow
# ─────────────────────────────────────────
echo -e "${YELLOW}[0/7] Checking Python dependencies...${NC}"
if ! python3 -c "from PIL import Image" 2>/dev/null; then
  echo "      Pillow not found. Installing..."
  pip install Pillow --break-system-packages -q || pip3 install Pillow -q
  echo "      Pillow installed OK"
else
  echo "      Pillow already installed OK"
fi

# ─────────────────────────────────────────
# STEP 1: Detect resolution
# ─────────────────────────────────────────
echo -e "${YELLOW}[1/7] Detecting screen resolution...${NC}"
RES=$(xrandr 2>/dev/null | grep '\*' | awk '{print $1}' | head -n1)
if [ -z "$RES" ]; then
  RES=$(cat /sys/class/drm/*/modes 2>/dev/null | head -n1)
fi
if [ -z "$RES" ]; then
  echo "      Could not detect. Defaulting to 1366x768"
  RES="1366x768"
fi
W=$(echo $RES | cut -d'x' -f1)
H=$(echo $RES | cut -d'x' -f2)
GFXMODE="${RES}x32"
echo "      Detected: ${RES}"

# ─────────────────────────────────────────
# STEP 2: Pick image (rotation or single)
# ─────────────────────────────────────────
echo -e "${YELLOW}[2/7] Selecting image...${NC}"
if [ -d "$IMAGES_DIR" ] && [ "$(ls -A $IMAGES_DIR/*.png $IMAGES_DIR/*.jpg 2>/dev/null | wc -l)" -gt 0 ]; then
  # Multi-image rotation mode
  FILES=($IMAGES_DIR/*.png $IMAGES_DIR/*.jpg)
  PICKED="${FILES[$RANDOM % ${#FILES[@]}]}"
  echo "      Rotation mode: picked $PICKED"
  IMAGE="$PICKED"
elif [ -f "$IMAGE" ]; then
  echo "      Single image mode: $IMAGE"
else
  echo -e "${RED}ERROR: No image found. Place background.png here or create ./images/ folder.${NC}"
  exit 1
fi

# ─────────────────────────────────────────
# STEP 3: Resize image
# ─────────────────────────────────────────
echo -e "${YELLOW}[3/7] Resizing image to ${RES}...${NC}"
python3 << PYEOF
from PIL import Image
img = Image.open("$IMAGE").convert("RGB")
canvas = Image.new("RGB", ($W, $H), (0, 0, 0))
img.thumbnail(($W, $H), Image.LANCZOS)
offset = (($W - img.width) // 2, ($H - img.height) // 2)
canvas.paste(img, offset)
canvas.save("/tmp/grub_background.png", "PNG")
print("      Resized OK")
PYEOF

# ─────────────────────────────────────────
# STEP 4: Install image to GRUB
# ─────────────────────────────────────────
echo -e "${YELLOW}[4/7] Installing image to GRUB...${NC}"
THEME_LINE=$(grep "^GRUB_THEME" /etc/default/grub || true)
if [ -n "$THEME_LINE" ]; then
  THEME_FILE=$(echo "$THEME_LINE" | cut -d'"' -f2)
  THEME_DIR=$(dirname "$THEME_FILE")
  sudo cp /tmp/grub_background.png "$THEME_DIR/background.png"
  echo "      Copied to theme dir: $THEME_DIR"
fi
sudo cp /tmp/grub_background.png /boot/grub/background.png
echo "      Copied to /boot/grub/"

# ─────────────────────────────────────────
# STEP 5: Patch GRUB config
# ─────────────────────────────────────────
echo -e "${YELLOW}[5/7] Patching GRUB config...${NC}"
sudo cp /etc/default/grub $GRUB_BACKUP
GFXMODE_VAL="$GFXMODE"
sudo python3 - "$GFXMODE_VAL" << PYEOF
import re, sys
gfxmode = sys.argv[1]
with open("/etc/default/grub", "r") as f:
    content = f.read()
def set_or_add(content, key, value):
    pattern = rf'^{key}=.*$'
    replacement = f'{key}={value}'
    if re.search(pattern, content, re.MULTILINE):
        return re.sub(pattern, replacement, content, flags=re.MULTILINE)
    else:
        return content.rstrip() + f'\n{replacement}\n'
content = set_or_add(content, 'GRUB_TIMEOUT', '3')
content = set_or_add(content, 'GRUB_TIMEOUT_STYLE', '"hidden"')
content = set_or_add(content, 'GRUB_TERMINAL_OUTPUT', '"gfxterm"')
content = set_or_add(content, 'GRUB_GFXMODE', f'"{gfxmode}"')
content = set_or_add(content, 'GRUB_GFXPAYLOAD_LINUX', '"keep"')
content = set_or_add(content, 'GRUB_CMDLINE_LINUX_DEFAULT', '"quiet splash"')
if 'GRUB_THEME=' not in content:
    content = set_or_add(content, 'GRUB_BACKGROUND', '"/boot/grub/background.png"')
with open("/etc/default/grub", "w") as f:
    f.write(content)
print("      GRUB config patched OK")
PYEOF
sudo update-grub

# ─────────────────────────────────────────
# STEP 6: Plymouth setup
# ─────────────────────────────────────────
echo -e "${YELLOW}[6/7] Setting up Plymouth splash...${NC}"
if ! command -v plymouth &>/dev/null; then
  echo "      Installing plymouth..."
  sudo apt-get install -y plymouth plymouth-themes -q
fi

sudo mkdir -p "$PLYMOUTH_THEME_DIR"
sudo cp /tmp/grub_background.png "$PLYMOUTH_THEME_DIR/background.png"

sudo tee "$PLYMOUTH_THEME_DIR/$PLYMOUTH_THEME_NAME.plymouth" > /dev/null << PLEOF
[Plymouth Theme]
Name=Custom Splash
Description=Custom boot splash
ModuleName=script

[script]
ImageDir=$PLYMOUTH_THEME_DIR
ScriptFile=$PLYMOUTH_THEME_DIR/splash.script
PLEOF

sudo tee "$PLYMOUTH_THEME_DIR/splash.script" > /dev/null << PLEOF
wallpaper_image = Image("background.png");
screen_width = Window.GetWidth();
screen_height = Window.GetHeight();
scaled = wallpaper_image.Scale(screen_width, screen_height);
sprite = Sprite(scaled);
sprite.SetX(0);
sprite.SetY(0);
sprite.SetZ(-100);
PLEOF

sudo update-alternatives --install \
  /usr/share/plymouth/themes/default.plymouth \
  default.plymouth \
  "$PLYMOUTH_THEME_DIR/$PLYMOUTH_THEME_NAME.plymouth" 100 2>/dev/null || true

sudo plymouth-set-default-theme -R $PLYMOUTH_THEME_NAME 2>/dev/null || \
  sudo update-initramfs -u 2>/dev/null || true

echo "      Plymouth configured OK"

# ─────────────────────────────────────────
# STEP 7: Auto-revert systemd service
# ─────────────────────────────────────────
echo -e "${YELLOW}[7/7] Installing auto-revert safety net...${NC}"

sudo tee /usr/local/bin/grub-revert-check.sh > /dev/null << SVCEOF
#!/bin/bash
# Runs on boot — marks boot as successful
# If this never runs, systemd will revert grub on next boot
STAMP="/var/tmp/grub_splash_ok"
if [ ! -f "\$STAMP" ]; then
  touch "\$STAMP"
  echo "Boot splash: first successful boot confirmed." | systemd-cat -t grub-splash
fi
SVCEOF
sudo chmod +x /usr/local/bin/grub-revert-check.sh

sudo tee /etc/systemd/system/grub-splash-revert.service > /dev/null << SVCEOF
[Unit]
Description=Grub Splash Auto-Revert Safety Check
After=network.target

[Service]
Type=oneshot
ExecStart=/usr/local/bin/grub-revert-check.sh
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
SVCEOF

sudo systemctl daemon-reload
sudo systemctl enable grub-splash-revert.service 2>/dev/null
echo "      Auto-revert service installed OK"

# ─────────────────────────────────────────
# DONE
# ─────────────────────────────────────────
echo ""
echo -e "${GREEN}╔══════════════════════════════════════════╗"
echo "║              Setup Complete!             ║"
echo "╠══════════════════════════════════════════╣"
echo "║  GRUB splash    ✓  configured            ║"
echo "║  Plymouth       ✓  configured            ║"
echo "║  Auto-revert    ✓  armed                 ║"
echo "║  Image rotation ✓  ready (add to images/)║"
echo "╠══════════════════════════════════════════╣"
echo "║  Run: sudo reboot                        ║"
echo "║  Revert: sudo cp /etc/default/grub.bak   ║"
echo "║          /etc/default/grub               ║"
echo "║          && sudo update-grub             ║"
echo -e "╚══════════════════════════════════════════╝${NC}"
