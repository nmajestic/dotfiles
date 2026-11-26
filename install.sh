#!/usr/bin/env bash
# ==============================================================================
# Arch Linux Minimal TTY -> Niri + Dux Shell (DMS) Setup Script
# ==============================================================================
# Takes a fresh minimal Arch Linux install (starting at TTY with internet and
# a sudo-capable user) to a complete Niri + Dux Shell desktop:
#   - Interactive GPU driver selection (AMD, NVIDIA, Intel, or Hybrid laptops)
#   - Auto-detected CPU microcode (amd-ucode / intel-ucode)
#   - Official Arch packages + AUR bootstrap (paru) + Dux Suite
#   - Pixel Material 3 Expressive frosted blur across DMS, Dux apps, & Kitty
#   - Pixel dark-theme Material You circular Dux Icons + Matugen auto-recolor
#   - Conflict-free arrow-only Niri keybinds & focus-follows-mouse
#   - greetd + dms-greeter + PAM gnome-keyring auto-unlock (no autologin)
#   - Dux Files system-wide file picker portal & background user daemons
#   - PipeWire, Bluetooth, NetworkManager, UFW, zram, fstrim, paccache
# ==============================================================================

set -euo pipefail

# ------------------------------------------------------------------------------
# Colors & Logging
# ------------------------------------------------------------------------------
if [[ -t 1 ]]; then
  C_RESET=$'\033[0m'
  C_BOLD=$'\033[1m'
  C_CYAN=$'\033[1;36m'
  C_GREEN=$'\033[1;32m'
  C_YELLOW=$'\033[1;33m'
  C_RED=$'\033[1;31m'
else
  C_RESET='' C_BOLD='' C_CYAN='' C_GREEN='' C_YELLOW='' C_RED=''
fi

step() { printf '\n%s==> %s%s\n' "$C_CYAN" "$*" "$C_RESET"; }
info() { printf '%s[info]%s %s\n' "$C_BOLD" "$C_RESET" "$*"; }
ok()   { printf '%s[ok]%s   %s\n' "$C_GREEN" "$C_RESET" "$*"; }
warn() { printf '%s[warn]%s %s\n' "$C_YELLOW" "$C_RESET" "$*" >&2; }
die()  { printf '%s[err]%s  %s\n' "$C_RED" "$C_RESET" "$*" >&2; exit 1; }

# ------------------------------------------------------------------------------
# CLI Flags (optional overrides for prompts)
# ------------------------------------------------------------------------------
GPU_CHOICE=""
BRIGHTNESS_MODE=""
APPLY_LAPTOP_BACKLIGHT="no"
APPLY_DDC_BRIGHTNESS="no"
INSTALL_PERSONAL_APPS=""
INSTALL_DEV_TOOLS=""
SKIP_CONFIRM=0

usage() {
  cat <<'EOF'
Usage: ./install.sh [options]

Options:
  --gpu <type>        Skip GPU prompt: amd | nvidia | intel | amd-nvidia | intel-nvidia
  --brightness <mode> Skip brightness prompt: none | laptop | ddc | both
                        none   - Standard backlight (no extra workarounds)
                        laptop - Hybrid laptop backlight fix (acpi_backlight=native amdgpu.backlight=0)
                        ddc    - External DisplayPort/HDMI monitors (DDC/CI via i2c-dev + i2c-tools + ddcutil)
                        both   - Both laptop backlight fix and external monitor DDC/CI
  --no-personal-apps  Skip Helium Browser, Antigravity, 1Password, and Steam
  --no-dev-tools      Skip go, bun, npm, pnpm, rustup, and fastfetch
  -y, --yes           Skip final confirmation prompt
  -h, --help          Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --gpu)
      [[ $# -ge 2 ]] || die "--gpu requires an argument"
      GPU_CHOICE="${2,,}"
      shift 2
      ;;
    --brightness)
      [[ $# -ge 2 ]] || die "--brightness requires an argument"
      BRIGHTNESS_MODE="${2,,}"
      shift 2
      ;;
    --backlight-fix)
      BRIGHTNESS_MODE="laptop"
      shift
      ;;
    --no-backlight-fix)
      BRIGHTNESS_MODE="none"
      shift
      ;;
    --no-personal-apps)
      INSTALL_PERSONAL_APPS="no"
      shift
      ;;
    --no-dev-tools)
      INSTALL_DEV_TOOLS="no"
      shift
      ;;
    -y|--yes)
      SKIP_CONFIRM=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      die "Unknown argument: $1 (use --help for usage)"
      ;;
  esac
done

# ------------------------------------------------------------------------------
# Pre-flight Checks
# ------------------------------------------------------------------------------
if [[ "${EUID:-$(id -u)}" -eq 0 ]]; then
  die "Do not run this script as root. Run it as your regular sudo-capable user (needed for AUR builds and user configs)."
fi

if [[ ! -f /etc/arch-release ]]; then
  die "This script is designed for Arch Linux."
fi

command -v sudo >/dev/null 2>&1 || die "'sudo' is required. Install sudo and add your user to the wheel group first."
command -v pacman >/dev/null 2>&1 || die "'pacman' not found."

# ------------------------------------------------------------------------------
# Hardware Detection Helpers
# ------------------------------------------------------------------------------
detect_gpus() {
  if command -v lspci >/dev/null 2>&1; then
    lspci | grep -iE 'vga|3d|display' || true
  else
    local dev class vendor
    for dev in /sys/bus/pci/devices/*; do
      [[ -r "$dev/class" && -r "$dev/vendor" ]] || continue
      class=$(<"$dev/class")
      if [[ "$class" == 0x03* ]]; then
        vendor=$(<"$dev/vendor")
        case "$vendor" in
          0x1002) echo "  - AMD GPU ($(basename "$dev"))" ;;
          0x10de) echo "  - NVIDIA GPU ($(basename "$dev"))" ;;
          0x8086) echo "  - Intel GPU ($(basename "$dev"))" ;;
          *)      echo "  - GPU vendor $vendor ($(basename "$dev"))" ;;
        esac
      fi
    done
  fi
}

detect_cpu_ucode() {
  if grep -qi 'AuthenticAMD' /proc/cpuinfo; then
    echo "amd-ucode"
  elif grep -qi 'GenuineIntel' /proc/cpuinfo; then
    echo "intel-ucode"
  else
    echo ""
  fi
}

# ------------------------------------------------------------------------------
# Interactive Prompts
# ------------------------------------------------------------------------------
printf '\n%s============================================================%s\n' "$C_CYAN" "$C_RESET"
printf '%s  Arch Linux Minimal -> Niri + Dux Shell (DMS) Installer%s\n' "$C_BOLD" "$C_RESET"
printf '%s============================================================%s\n\n' "$C_CYAN" "$C_RESET"

info "Detected GPU hardware:"
DETECTED_GPUS="$(detect_gpus)"
if [[ -n "$DETECTED_GPUS" ]]; then
  printf '%s\n' "$DETECTED_GPUS"
else
  echo "  (Could not auto-detect GPU from sysfs/lspci)"
fi
echo ""

if [[ -z "$GPU_CHOICE" ]]; then
  echo "Select the GPU configuration for this computer:"
  echo "  1) AMD"
  echo "  2) NVIDIA"
  echo "  3) Intel"
  echo "  4) Hybrid: AMD + NVIDIA (laptop)"
  echo "  5) Hybrid: Intel + NVIDIA (laptop)"
  while true; do
    read -r -p "Enter choice [1-5]: " gpu_input
    case "${gpu_input,,}" in
      1|amd)                     GPU_CHOICE="amd"; break ;;
      2|nvidia)                  GPU_CHOICE="nvidia"; break ;;
      3|intel)                   GPU_CHOICE="intel"; break ;;
      4|amd-nvidia|amd+nvidia)   GPU_CHOICE="amd-nvidia"; break ;;
      5|intel-nvidia|intel+nvidia) GPU_CHOICE="intel-nvidia"; break ;;
      *) warn "Invalid selection. Enter 1 (AMD), 2 (NVIDIA), 3 (Intel), 4 (AMD+NVIDIA), or 5 (Intel+NVIDIA)." ;;
    esac
  done
else
  case "$GPU_CHOICE" in
    amd|nvidia|intel|amd-nvidia|intel-nvidia) ;;
    *) die "Invalid --gpu value '$GPU_CHOICE'. Expected: amd, nvidia, intel, amd-nvidia, or intel-nvidia." ;;
  esac
fi

echo ""
if [[ -z "$BRIGHTNESS_MODE" ]]; then
  echo "Select brightness control setup for this computer:"
  echo "  1) Standard (no extra brightness workarounds)"
  echo "  2) Laptop backlight fix (ASUS TUF A15 / hybrid AMD+NVIDIA: acpi_backlight=native amdgpu.backlight=0)"
  echo "  3) Desktop external monitors over DisplayPort/HDMI (DDC/CI: i2c-tools, ddcutil, i2c-dev, udev & i2c group)"
  echo "  4) Both (Laptop backlight fix + External monitor DDC/CI)"
  while true; do
    read -r -p "Enter choice [1-4] (default 1): " bl_input
    bl_input="${bl_input:-1}"
    case "${bl_input,,}" in
      1|none|standard) BRIGHTNESS_MODE="none"; break ;;
      2|laptop)        BRIGHTNESS_MODE="laptop"; break ;;
      3|ddc|desktop)   BRIGHTNESS_MODE="ddc"; break ;;
      4|both)          BRIGHTNESS_MODE="both"; break ;;
      *) warn "Invalid selection. Enter 1 (Standard), 2 (Laptop fix), 3 (Desktop DDC/CI), or 4 (Both)." ;;
    esac
  done
fi

case "$BRIGHTNESS_MODE" in
  none)
    APPLY_LAPTOP_BACKLIGHT="no"
    APPLY_DDC_BRIGHTNESS="no"
    ;;
  laptop)
    APPLY_LAPTOP_BACKLIGHT="yes"
    APPLY_DDC_BRIGHTNESS="no"
    ;;
  ddc)
    APPLY_LAPTOP_BACKLIGHT="no"
    APPLY_DDC_BRIGHTNESS="yes"
    ;;
  both)
    APPLY_LAPTOP_BACKLIGHT="yes"
    APPLY_DDC_BRIGHTNESS="yes"
    ;;
  *)
    die "Invalid --brightness value '$BRIGHTNESS_MODE'. Expected: none, laptop, ddc, or both."
    ;;
esac

if [[ -z "$INSTALL_PERSONAL_APPS" ]]; then
  echo ""
  read -r -p "Install personal apps (Helium Browser, Antigravity IDE, 1Password, Steam)? [Y/n]: " apps_ans
  if [[ "${apps_ans,,}" == "n" || "${apps_ans,,}" == "no" ]]; then
    INSTALL_PERSONAL_APPS="no"
  else
    INSTALL_PERSONAL_APPS="yes"
  fi
fi

if [[ -z "$INSTALL_DEV_TOOLS" ]]; then
  read -r -p "Install dev tools (go, bun, npm, pnpm, rustup, fastfetch)? [Y/n]: " dev_ans
  if [[ "${dev_ans,,}" == "n" || "${dev_ans,,}" == "no" ]]; then
    INSTALL_DEV_TOOLS="no"
  else
    INSTALL_DEV_TOOLS="yes"
  fi
fi

CPU_UCODE="$(detect_cpu_ucode)"

echo ""
printf '%sSummary of setup:%s\n' "$C_BOLD" "$C_RESET"
echo "  User:                  $USER ($HOME)"
echo "  CPU microcode:         ${CPU_UCODE:-none detected}"
echo "  GPU profile:           $GPU_CHOICE"
echo "  Brightness mode:       $BRIGHTNESS_MODE (laptop fix: $APPLY_LAPTOP_BACKLIGHT, DisplayPort DDC/CI: $APPLY_DDC_BRIGHTNESS)"
echo "  Personal apps:         $INSTALL_PERSONAL_APPS (helium-browser, antigravity, 1password, steam)"
echo "  Dev tools:             $INSTALL_DEV_TOOLS (go, bun, npm, pnpm, rustup, fastfetch)"
echo "  Desktop stack:         Niri + Dux Shell + Dux Suite + Kitty + greetd/dms-greeter"
echo "  Style & icons:         Pixel M3 Expressive blur + Pixel dark Material You Dux Icons"
echo ""

if [[ "$SKIP_CONFIRM" -ne 1 ]]; then
  read -r -p "Proceed with installation? [Y/n]: " confirm_ans
  if [[ "${confirm_ans,,}" == "n" || "${confirm_ans,,}" == "no" ]]; then
    info "Aborted by user."
    exit 0
  fi
fi

# ------------------------------------------------------------------------------
# Sudo Authentication & Keepalive
# ------------------------------------------------------------------------------
step "Authenticating with sudo"
sudo -v

(
  while true; do
    sleep 50
    sudo -n true 2>/dev/null || exit 0
  done
) &
SUDO_KEEPALIVE_PID=$!

TMP_BUILD_DIR=""
cleanup() {
  if [[ -n "${SUDO_KEEPALIVE_PID:-}" ]]; then
    kill "$SUDO_KEEPALIVE_PID" 2>/dev/null || true
  fi
  if [[ -n "${TMP_BUILD_DIR:-}" && -d "$TMP_BUILD_DIR" ]]; then
    rm -rf "$TMP_BUILD_DIR"
  fi
}
trap cleanup EXIT

# Quick network check
step "Checking internet connectivity"
if ! (curl -fsI --max-time 10 https://archlinux.org >/dev/null 2>&1 || ping -c 1 -W 5 archlinux.org >/dev/null 2>&1); then
  die "No internet connection detected. Connect to the network first (e.g. iwctl / nmcli) and re-run."
fi
ok "Internet connection verified."

# ------------------------------------------------------------------------------
# 1. Configure pacman (Color, ParallelDownloads, multilib) & System Update
# ------------------------------------------------------------------------------
step "Configuring pacman (Color, ParallelDownloads, multilib) and updating system"
if [[ ! -f /etc/pacman.conf.bak-dux-setup ]]; then
  sudo cp -a /etc/pacman.conf /etc/pacman.conf.bak-dux-setup
fi

sudo sed -i 's/^#Color$/Color/' /etc/pacman.conf
sudo sed -i 's/^#ParallelDownloads = .*/ParallelDownloads = 5/' /etc/pacman.conf

if ! grep -Eq '^[[:space:]]*\[multilib\]' /etc/pacman.conf; then
  sudo awk '
    /^#\[multilib\]/ {
      print "[multilib]"
      in_ml = 1
      next
    }
    in_ml && /^#Include = \/etc\/pacman\.d\/mirrorlist/ {
      print "Include = /etc/pacman.d/mirrorlist"
      in_ml = 0
      next
    }
    { print }
  ' /etc/pacman.conf | sudo tee /etc/pacman.conf.tmp >/dev/null
  sudo mv /etc/pacman.conf.tmp /etc/pacman.conf
  ok "Enabled [multilib] repository."
else
  ok "[multilib] repository already enabled."
fi

sudo pacman -Syu --noconfirm

# ------------------------------------------------------------------------------
# 2. Build Package Lists (GPU, Microcode, Core Desktop, Optional Apps)
# ------------------------------------------------------------------------------
step "Preparing official Arch package list for GPU profile: $GPU_CHOICE"

GPU_PKGS=()
HAS_NVIDIA=0

nvidia_kernel_pkgs() {
  # Use stock nvidia-open if only the standard 'linux' kernel is installed;
  # otherwise use nvidia-open-dkms plus matching headers for custom/LTS/Zen kernels.
  local k_pkgs=()
  local non_stock=0
  for k in linux-lts linux-zen linux-hardened; do
    if pacman -Q "$k" >/dev/null 2>&1; then
      non_stock=1
      k_pkgs+=("${k}-headers")
    fi
  done
  if [[ "$non_stock" -eq 1 ]]; then
    if pacman -Q linux >/dev/null 2>&1; then
      k_pkgs+=("linux-headers")
    fi
    k_pkgs+=("nvidia-open-dkms")
  else
    k_pkgs+=("nvidia-open")
  fi
  printf '%s\n' "${k_pkgs[@]}"
}

case "$GPU_CHOICE" in
  amd)
    GPU_PKGS+=(mesa vulkan-radeon lib32-mesa lib32-vulkan-radeon)
    ;;
  nvidia)
    HAS_NVIDIA=1
    mapfile -t NV_KPKGS < <(nvidia_kernel_pkgs)
    GPU_PKGS+=("${NV_KPKGS[@]}" nvidia-utils lib32-nvidia-utils egl-wayland libva-nvidia-driver)
    ;;
  intel)
    GPU_PKGS+=(mesa vulkan-intel intel-media-driver lib32-mesa lib32-vulkan-intel)
    ;;
  amd-nvidia)
    HAS_NVIDIA=1
    mapfile -t NV_KPKGS < <(nvidia_kernel_pkgs)
    GPU_PKGS+=(mesa vulkan-radeon lib32-mesa lib32-vulkan-radeon)
    GPU_PKGS+=("${NV_KPKGS[@]}" nvidia-utils lib32-nvidia-utils egl-wayland libva-nvidia-driver)
    ;;
  intel-nvidia)
    HAS_NVIDIA=1
    mapfile -t NV_KPKGS < <(nvidia_kernel_pkgs)
    GPU_PKGS+=(mesa vulkan-intel intel-media-driver lib32-mesa lib32-vulkan-intel)
    GPU_PKGS+=("${NV_KPKGS[@]}" nvidia-utils lib32-nvidia-utils egl-wayland libva-nvidia-driver)
    ;;
esac

OFFICIAL_PKGS=(
  # Base tooling & firmware
  base-devel git curl gnupg pciutils linux-firmware
  # Compositor & Dux Shell core
  niri dux-shell dux-gop matugen
  # Wayland plumbing, portals, keyring, greeter
  xwayland-satellite xdg-desktop-portal xdg-desktop-portal-gnome xdg-desktop-portal-gtk
  gnome-keyring libsecret xdg-user-dirs xdg-utils polkit acl accountsservice greetd
  # Terminal, theming, and Dux Shell optional dependencies
  kitty adw-gtk-theme kimageformats qt5-wayland qt6-wayland qt6-multimedia qt6ct
  wtype cliphist cava python-gobject
  # Audio, network, Bluetooth, power
  pipewire pipewire-alsa pipewire-jack pipewire-pulse wireplumber gst-plugin-pipewire libpulse sof-firmware
  networkmanager iwd bluez bluez-utils power-profiles-daemon upower
  # Media codecs, thumbnails, archives, external/network mounts
  gst-plugins-base gst-plugins-good gst-plugins-bad gst-plugins-ugly gst-libav
  ffmpegthumbnailer webp-pixbuf-loader unzip 7zip unrar gvfs gvfs-mtp gvfs-smb udisks2
  # Fonts
  noto-fonts noto-fonts-cjk noto-fonts-emoji ttf-jetbrains-mono-nerd
  # Housekeeping, firewall, zram
  pacman-contrib ufw zram-generator
)

if [[ -n "$CPU_UCODE" ]]; then
  OFFICIAL_PKGS+=("$CPU_UCODE")
fi

if [[ "$APPLY_DDC_BRIGHTNESS" == "yes" ]]; then
  OFFICIAL_PKGS+=(i2c-tools ddcutil)
fi

if [[ "$INSTALL_PERSONAL_APPS" == "yes" ]]; then
  OFFICIAL_PKGS+=(steam)
fi

if [[ "$INSTALL_DEV_TOOLS" == "yes" ]]; then
  OFFICIAL_PKGS+=(go bun npm pnpm rustup fastfetch)
fi

step "Installing official Arch packages"
sudo pacman -S --needed --noconfirm "${GPU_PKGS[@]}" "${OFFICIAL_PKGS[@]}"
ok "Official Arch packages installed."

# ------------------------------------------------------------------------------
# 3. Bootstrap AUR Helper (paru) & Install AUR Packages
# ------------------------------------------------------------------------------
step "Ensuring AUR helper (paru) is installed"
if ! command -v paru >/dev/null 2>&1; then
  TMP_BUILD_DIR="$(mktemp -d)"
  info "Bootstrapping paru-bin from AUR..."
  if git clone https://aur.archlinux.org/paru-bin.git "$TMP_BUILD_DIR/paru-bin"; then
    (cd "$TMP_BUILD_DIR/paru-bin" && makepkg -si --noconfirm)
  else
    warn "paru-bin clone failed, falling back to building paru from source..."
    git clone https://aur.archlinux.org/paru.git "$TMP_BUILD_DIR/paru"
    (cd "$TMP_BUILD_DIR/paru" && makepkg -si --noconfirm)
  fi
  ok "paru installed."
else
  ok "paru already installed."
fi

AUR_PKGS=(
  dux-greeter-bin
  dux-files-bin
  dux-edit-bin
  dux-calendar-bin
  dux-search-bin
  dux-icons
)

if [[ "$INSTALL_PERSONAL_APPS" == "yes" ]]; then
  step "Importing 1Password PGP signing key"
  curl -fsSL https://downloads.1password.com/linux/keys/1password.asc | gpg --import || \
    warn "Could not import 1Password GPG key automatically; paru may prompt."
  AUR_PKGS+=(helium-browser-bin antigravity 1password)
fi

step "Installing AUR packages (${AUR_PKGS[*]})"
paru -S --needed --noconfirm --skipreview "${AUR_PKGS[@]}"
ok "AUR packages installed."

# ------------------------------------------------------------------------------
# 4. System Services, Zram, UFW, NVIDIA Sleep/Power, Optional Backlight Fix
# ------------------------------------------------------------------------------
step "Configuring zram, firewall (UFW), and core system services"

if [[ ! -f /etc/systemd/zram-generator.conf ]]; then
  sudo tee /etc/systemd/zram-generator.conf >/dev/null <<'EOF'
[zram0]
compression-algorithm = zstd
EOF
  ok "Configured /etc/systemd/zram-generator.conf (zstd)."
fi

sudo systemctl enable --now NetworkManager.service
sudo systemctl enable --now bluetooth.service || sudo systemctl enable bluetooth.service
sudo systemctl enable --now power-profiles-daemon.service || sudo systemctl enable power-profiles-daemon.service
sudo systemctl enable --now systemd-timesyncd.service || sudo systemctl enable systemd-timesyncd.service
sudo timedatectl set-ntp true || true
sudo systemctl enable --now fstrim.timer
sudo systemctl enable --now paccache.timer

sudo ufw default deny incoming
sudo ufw default allow outgoing
sudo ufw --force enable
sudo systemctl enable --now ufw.service
ok "Core system services and UFW enabled."

if [[ "$HAS_NVIDIA" -eq 1 ]]; then
  step "Enabling NVIDIA suspend/hibernate/resume and powerd services"
  sudo systemctl enable nvidia-suspend.service nvidia-hibernate.service nvidia-resume.service
  sudo systemctl enable nvidia-powerd.service || true
  sudo systemctl start nvidia-powerd.service 2>/dev/null || true
  ok "NVIDIA power & sleep/wake services configured."
fi

if [[ "$APPLY_LAPTOP_BACKLIGHT" == "yes" ]]; then
  step "Applying hybrid laptop backlight kernel parameters (acpi_backlight=native amdgpu.backlight=0)"
  if [[ -f /etc/kernel/cmdline ]]; then
    sudo cp -a /etc/kernel/cmdline "/etc/kernel/cmdline.bak-$(date +%Y%m%d-%H%M%S)"
    cmdline="$(tr -d '\n' < /etc/kernel/cmdline)"
    [[ "$cmdline" == *"acpi_backlight="* ]] || cmdline="$cmdline acpi_backlight=native"
    [[ "$cmdline" == *"amdgpu.backlight="* ]] || cmdline="$cmdline amdgpu.backlight=0"
    printf '%s\n' "$cmdline" | sudo tee /etc/kernel/cmdline >/dev/null
    sudo mkinitcpio -P
    ok "Updated /etc/kernel/cmdline and rebuilt UKI."
  elif compgen -G "/boot/loader/entries/*.conf" >/dev/null; then
    for entry in /boot/loader/entries/*.conf; do
      if grep -q '^options ' "$entry"; then
        sudo cp -a "$entry" "${entry}.bak-$(date +%Y%m%d-%H%M%S)"
        grep -q 'acpi_backlight=' "$entry" || sudo sed -i '/^options / s/$/ acpi_backlight=native/' "$entry"
        grep -q 'amdgpu\.backlight=' "$entry" || sudo sed -i '/^options / s/$/ amdgpu.backlight=0/' "$entry"
      fi
    done
    ok "Updated systemd-boot entries."
  elif [[ -f /etc/default/grub ]]; then
    sudo cp -a /etc/default/grub "/etc/default/grub.bak-$(date +%Y%m%d-%H%M%S)"
    if ! grep -q 'acpi_backlight=' /etc/default/grub; then
      sudo sed -i 's/^GRUB_CMDLINE_LINUX_DEFAULT="\([^"]*\)"/GRUB_CMDLINE_LINUX_DEFAULT="\1 acpi_backlight=native amdgpu.backlight=0"/' /etc/default/grub
      sudo grub-mkconfig -o /boot/grub/grub.cfg
    fi
    ok "Updated GRUB configuration."
  else
    warn "Could not detect UKI, systemd-boot, or GRUB config. Add 'acpi_backlight=native amdgpu.backlight=0' to your bootloader manually."
  fi
fi

if [[ "$APPLY_DDC_BRIGHTNESS" == "yes" ]]; then
  step "Configuring external monitor DDC/CI brightness over DisplayPort/HDMI (i2c-dev + udev + i2c group)"
  printf 'i2c-dev\n' | sudo tee /etc/modules-load.d/i2c-dev.conf >/dev/null
  sudo modprobe i2c-dev || warn "Could not modprobe i2c-dev now; it will load on reboot."

  getent group i2c >/dev/null || sudo groupadd --system i2c
  sudo usermod -aG i2c "$USER"

  sudo tee /etc/udev/rules.d/45-i2c-permissions.rules >/dev/null <<'EOF'
SUBSYSTEM=="i2c-dev", KERNEL=="i2c-[0-9]*", GROUP="i2c", MODE="0660"
EOF
  sudo udevadm control --reload-rules || true
  sudo udevadm trigger --subsystem-match=i2c-dev || true
  ok "DDC/CI I2C brightness configured (ensure DDC/CI is enabled in your monitor OSD; verify with 'dms brightness list' or 'ddcutil detect' after reboot)."
fi

# ------------------------------------------------------------------------------
# 5. User Directories & DMS Headless Bootstrap
# ------------------------------------------------------------------------------
step "Creating XDG user directories and running initial DMS headless setup"
xdg-user-dirs-update || true
mkdir -p \
  "$HOME/Pictures/Screenshots" \
  "$HOME/.config/niri/dms" \
  "$HOME/.config/dms" \
  "$HOME/.config/dfiles" \
  "$HOME/.config/dux/edit" \
  "$HOME/.config/dankcal" \
  "$HOME/.config/kitty" \
  "$HOME/.config/matugen/templates" \
  "$HOME/.config/environment.d" \
  "$HOME/.config/xdg-desktop-portal" \
  "$HOME/.config/gtk-3.0" \
  "$HOME/.config/gtk-4.0" \
  "$HOME/.config/qt5ct" \
  "$HOME/.config/qt6ct" \
  "$HOME/.cache/dms"

# Deploy DMS baseline Niri & Kitty integration files (dank-theme.conf, dms/*.kdl, systemd wants)
dms setup headless --compositor niri --terminal kitty --force || \
  warn "dms setup headless returned non-zero; continuing with explicit config files."

# Ensure DMS include files exist so niri validate never fails before first GUI boot
touch \
  "$HOME/.config/niri/dms/colors.kdl" \
  "$HOME/.config/niri/dms/alttab.kdl" \
  "$HOME/.config/niri/dms/outputs.kdl" \
  "$HOME/.config/niri/dms/cursor.kdl" \
  "$HOME/.config/niri/dms/input.kdl" \
  "$HOME/.config/niri/dms/windowrules.kdl" \
  "$HOME/.config/kitty/dank-tabs.conf" \
  "$HOME/.config/kitty/dank-theme.conf"

# ------------------------------------------------------------------------------
# 6. Write Custom Niri Config, Keybinds, DMS Settings, Dux Apps, Kitty, Icons
# ------------------------------------------------------------------------------
step "Writing Niri configuration (~/.config/niri/config.kdl)"
cat <<'EOF' > "$HOME/.config/niri/config.kdl"
// This config is in the KDL format: https://kdl.dev
// "/-" comments out the following node.
// Check the wiki for a full description of the configuration:
// https://github.com/YaLTeR/niri/wiki/Configuration:-Introduction
config-notification {
    disable-failed
}

gestures {
    hot-corners {
        off
    }
}

input {
    keyboard {
        xkb {
        }
        numlock
    }

    trackpoint {
    }

    // Focus windows and outputs automatically when moving the mouse into them.
    // Setting max-scroll-amount="0%" makes it work only on windows already fully on screen.
    focus-follows-mouse max-scroll-amount="0%"
}

layout {
    background-color "transparent"
    center-focused-column "never"
    preset-column-widths {
        proportion 0.33333
        proportion 0.5
        proportion 0.66667
    }
    default-column-width { proportion 0.5; }
    border {
        off
        width 4
        active-color   "#707070"
        inactive-color "#d0d0d0"
        urgent-color   "#cc4444"
    }
    shadow {
        softness 30
        spread 5
        offset x=0 y=5
        color "#0007"
    }
    struts {
    }
}

layer-rule {
    match namespace="^quickshell$"
    place-within-backdrop true
}

overview {
    workspace-shadow {
        off
    }
}

environment {
    XDG_CURRENT_DESKTOP "niri"
    ELECTRON_OZONE_PLATFORM_HINT "auto"
}

hotkey-overlay {
    skip-at-startup
}

prefer-no-csd
screenshot-path "~/Pictures/Screenshots/Screenshot from %Y-%m-%d %H-%M-%S.png"

animations {
    workspace-switch {
        spring damping-ratio=0.80 stiffness=523 epsilon=0.0001
    }
    window-open {
        duration-ms 150
        curve "ease-out-expo"
    }
    window-close {
        duration-ms 150
        curve "ease-out-quad"
    }
    horizontal-view-movement {
        spring damping-ratio=0.85 stiffness=423 epsilon=0.0001
    }
    window-movement {
        spring damping-ratio=0.75 stiffness=323 epsilon=0.0001
    }
    window-resize {
        spring damping-ratio=0.85 stiffness=423 epsilon=0.0001
    }
    config-notification-open-close {
        spring damping-ratio=0.65 stiffness=923 epsilon=0.001
    }
    screenshot-ui-open {
        duration-ms 200
        curve "ease-out-quad"
    }
    overview-open-close {
        spring damping-ratio=0.85 stiffness=800 epsilon=0.0001
    }
}

window-rule {
    match app-id=r#"^org\.wezfurlong\.wezterm$"#
    default-column-width {}
}
window-rule {
    match app-id=r#"^org\.gnome\."#
    draw-border-with-background false
    geometry-corner-radius 12
    clip-to-geometry true
}
window-rule {
    match app-id=r#"^gnome-control-center$"#
    match app-id=r#"^pavucontrol$"#
    match app-id=r#"^nm-connection-editor$"#
    default-column-width { proportion 0.5; }
    open-floating false
}
window-rule {
    match app-id=r#"^org\.gnome\.Calculator$"#
    match app-id=r#"^gnome-calculator$"#
    match app-id=r#"^galculator$"#
    match app-id=r#"^blueman-manager$"#
    match app-id=r#"^xdg-desktop-portal$"#
    open-floating true
}
window-rule {
    match app-id=r#"^steam$"# title=r#"^notificationtoasts_\d+_desktop$"#
    default-floating-position x=10 y=10 relative-to="bottom-right"
    open-focused false
}
window-rule {
    match app-id=r#"^org\.wezfurlong\.wezterm$"#
    match app-id="Alacritty"
    match app-id="zen"
    match app-id="com.mitchellh.ghostty"
    match app-id="kitty"
    draw-border-with-background false
}
window-rule {
    match app-id="kitty"
    background-effect {
        blur true
    }
}
window-rule {
    match app-id=r#"firefox$"# title="^Picture-in-Picture$"
    match app-id="zoom"
    open-floating true
}

debug {
    honor-xdg-activation-with-invalid-serial
}

// Override to disable super+tab (Mod+Tab is Overview)
recent-windows {
    binds {
        Alt+Tab         { next-window scope="output"; }
        Alt+Shift+Tab   { previous-window scope="output"; }
        Alt+grave       { next-window filter="app-id"; }
        Alt+Shift+grave { previous-window filter="app-id"; }
    }
}

// Include dms files
include optional=true "dms/colors.kdl"
include optional=true "dms/layout.kdl"
include optional=true "dms/alttab.kdl"
include optional=true "dms/binds.kdl"
include optional=true "dms/outputs.kdl"
include optional=true "dms/cursor.kdl"
include optional=true "dms/input.kdl"
include "dms/windowrules.kdl"
EOF

step "Writing custom Niri keybinds (~/.config/niri/dms/binds.kdl) & layout blur"
cat <<'EOF' > "$HOME/.config/niri/dms/binds.kdl"
binds {
    // === Apps & Launchers ===
    Mod+Space hotkey-overlay-title="Application Launcher" {
        spawn "dms" "ipc" "call" "spotlight" "toggle";
    }
    Mod+T hotkey-overlay-title="Terminal" { spawn "kitty"; }
    Mod+F hotkey-overlay-title="Files" { spawn "dfiles" "open"; }
    Mod+B hotkey-overlay-title="Browser" { spawn "helium-browser"; }
    Mod+E hotkey-overlay-title="Text Editor" { spawn "dux-edit"; }
    Mod+A hotkey-overlay-title="Antigravity IDE" { spawn "antigravity"; }
    Mod+C hotkey-overlay-title="Calendar" { spawn "dcal" "open"; }

    // === Window Management ===
    Mod+Q repeat=false { close-window; }
    Mod+M { maximize-column; }
    Mod+Shift+M { fullscreen-window; }
    Mod+Ctrl+M { expand-column-to-available-width; }
    Mod+Shift+Space { toggle-window-floating; }
    Mod+Alt+Space { switch-focus-between-floating-and-tiling; }
    Mod+R { switch-preset-column-width; }
    Mod+Shift+R { switch-preset-window-height; }

    // === Focus Navigation ===
    Mod+Tab repeat=false { toggle-overview; }
    Mod+Left  { focus-column-left; }
    Mod+Right { focus-column-right; }
    Mod+Down  { focus-window-or-workspace-down; }
    Mod+Up    { focus-window-or-workspace-up; }

    // === Window Movement ===
    Mod+Shift+Left  { move-column-left; }
    Mod+Shift+Right { move-column-right; }
    Mod+Shift+Down  { move-window-down-or-to-workspace-down; }
    Mod+Shift+Up    { move-window-up-or-to-workspace-up; }

    // === Monitor Navigation ===
    Mod+Ctrl+Left  { focus-monitor-left; }
    Mod+Ctrl+Right { focus-monitor-right; }
    Mod+Shift+Ctrl+Left  { move-column-to-monitor-left; }
    Mod+Shift+Ctrl+Right { move-column-to-monitor-right; }

    // === Numbered Workspaces ===
    Mod+1 { focus-workspace 1; }
    Mod+2 { focus-workspace 2; }
    Mod+3 { focus-workspace 3; }
    Mod+4 { focus-workspace 4; }
    Mod+5 { focus-workspace 5; }
    Mod+6 { focus-workspace 6; }
    Mod+7 { focus-workspace 7; }
    Mod+8 { focus-workspace 8; }
    Mod+9 { focus-workspace 9; }

    // === Move to Numbered Workspaces ===
    Mod+Shift+1 { move-column-to-workspace 1; }
    Mod+Shift+2 { move-column-to-workspace 2; }
    Mod+Shift+3 { move-column-to-workspace 3; }
    Mod+Shift+4 { move-column-to-workspace 4; }
    Mod+Shift+5 { move-column-to-workspace 5; }
    Mod+Shift+6 { move-column-to-workspace 6; }
    Mod+Shift+7 { move-column-to-workspace 7; }
    Mod+Shift+8 { move-column-to-workspace 8; }
    Mod+Shift+9 { move-column-to-workspace 9; }

    // === DMS Utilities ===
    Mod+W hotkey-overlay-title="Browse Wallpapers" {
        spawn "dms" "ipc" "call" "dash" "toggle" "wallpaper";
    }
    Mod+Shift+N hotkey-overlay-title="Notepad" {
        spawn "dms" "ipc" "call" "notepad" "toggle";
    }
    Mod+Shift+C hotkey-overlay-title="Color Picker" {
        spawn "dms" "ipc" "call" "color-picker" "toggle";
    }
    Mod+K hotkey-overlay-title="Keyboard Shortcuts" {
        spawn "dms" "ipc" "call" "keybinds" "toggle" "niri";
    }

    // === System & Security ===
    Mod+Shift+L hotkey-overlay-title="Lock Screen" {
        spawn "dms" "ipc" "call" "lock" "lock";
    }
    Mod+Escape hotkey-overlay-title="Power Menu" {
        spawn "dms" "ipc" "call" "powermenu" "toggle";
    }
    Ctrl+Alt+Delete hotkey-overlay-title="Task Manager" {
        spawn "dms" "ipc" "call" "processlist" "focusOrToggle";
    }

    // === Screenshots ===
    Mod+Shift+S hotkey-overlay-title="Screenshot: Region" { spawn "dms" "screenshot"; }
    Print hotkey-overlay-title="Screenshot: Region" { spawn "dms" "screenshot"; }
    Ctrl+Print hotkey-overlay-title="Screenshot: Full Screen" { spawn "dms" "screenshot" "full"; }
    Alt+Print hotkey-overlay-title="Screenshot: Window" { spawn "dms" "screenshot" "window"; }

    // === Audio Controls ===
    XF86AudioRaiseVolume allow-when-locked=true {
        spawn "dms" "ipc" "call" "audio" "increment" "3";
    }
    XF86AudioLowerVolume allow-when-locked=true {
        spawn "dms" "ipc" "call" "audio" "decrement" "3";
    }
    XF86AudioMute allow-when-locked=true {
        spawn "dms" "ipc" "call" "audio" "mute";
    }
    XF86AudioMicMute allow-when-locked=true {
        spawn "dms" "ipc" "call" "audio" "micmute";
    }
    XF86AudioPause allow-when-locked=true {
        spawn "dms" "ipc" "call" "mpris" "playPause";
    }
    XF86AudioPlay allow-when-locked=true {
        spawn "dms" "ipc" "call" "mpris" "playPause";
    }
    XF86AudioPrev allow-when-locked=true {
        spawn "dms" "ipc" "call" "mpris" "previous";
    }
    XF86AudioNext allow-when-locked=true {
        spawn "dms" "ipc" "call" "mpris" "next";
    }
    Ctrl+XF86AudioRaiseVolume allow-when-locked=true {
        spawn "dms" "ipc" "call" "mpris" "increment" "3";
    }
    Ctrl+XF86AudioLowerVolume allow-when-locked=true {
        spawn "dms" "ipc" "call" "mpris" "decrement" "3";
    }

    // === Brightness Controls ===
    XF86MonBrightnessUp allow-when-locked=true {
        spawn "dms" "ipc" "call" "brightness" "increment" "5" "";
    }
    XF86MonBrightnessDown allow-when-locked=true {
        spawn "dms" "ipc" "call" "brightness" "decrement" "5" "";
    }

    // === Input ===
    XF86TouchpadToggle allow-when-locked=true repeat=false {
        spawn "niri" "msg" "action" "toggle-touchpad";
    }
    XF86TouchpadOn allow-when-locked=true repeat=false {
        spawn "dms" "ipc" "call" "niri" "showTouchpadOsd" "true";
    }
    XF86TouchpadOff allow-when-locked=true repeat=false {
        spawn "dms" "ipc" "call" "niri" "showTouchpadOsd" "false";
    }
}
EOF

cat <<'EOF' > "$HOME/.config/niri/dms/layout.kdl"
// ! DO NOT EDIT !
// ! AUTO-GENERATED BY DMS !
// ! CHANGES WILL BE OVERWRITTEN !
// ! PLACE YOUR CUSTOM CONFIGURATION ELSEWHERE !

layout {
    gaps 4

    border {
        width 2
    }

    focus-ring {
        width 2
    }
}

window-rule {
    geometry-corner-radius 16
    clip-to-geometry true
    tiled-state true
    draw-border-with-background false
}

blur {
    passes 3
    offset 4
}
EOF

step "Writing Dux Shell settings (Pixel Material 3 Expressive blur, icons, greeter)"
cat <<'EOF' > "$HOME/.config/dms/settings.json"
{
  "dmsWindowsFloatingSeeded": [
    "niri"
  ],
  "configVersion": 42,
  "connectedFrameBarStyleBackups": {},
  "frameEnabled": false,
  "barConfigs": [
    {
      "id": "default",
      "name": "Main Bar",
      "enabled": true,
      "position": 0,
      "screenPreferences": [
        "all"
      ],
      "showOnLastDisplay": true,
      "leftWidgets": [
        "launcherButton",
        "workspaceSwitcher",
        "focusedWindow"
      ],
      "centerWidgets": [
        "music",
        "clock",
        "weather"
      ],
      "rightWidgets": [
        "systemTray",
        "clipboard",
        "cpuUsage",
        "memUsage",
        "notificationButton",
        "battery",
        "controlCenterButton"
      ],
      "spacing": 4,
      "innerPadding": 2,
      "barInsetPadding": -1,
      "barLengthPadding": 0,
      "barLengthMode": "full",
      "barLengthPercent": 80,
      "bottomGap": 0,
      "attachToScreenEdge": false,
      "followInterfaceStyle": true,
      "transparency": 0.76,
      "surfaceColor": "default",
      "surfaceCustomColor": "#6750A4",
      "widgetFollowInterfaceStyle": true,
      "widgetTransparency": 0.82,
      "squareCorners": false,
      "noBackground": false,
      "widgetStyle": "pills",
      "maximizeWidgetIcons": false,
      "maximizeWidgetText": false,
      "widgetPadding": 8,
      "batteryColorMode": "theme",
      "gothCornersEnabled": false,
      "gothCornerRadiusOverride": false,
      "gothCornerRadiusValue": 12,
      "borderEnabled": false,
      "borderColor": "surfaceText",
      "borderOpacity": 1,
      "borderThickness": 1,
      "widgetOutlineEnabled": false,
      "widgetOutlineColor": "primary",
      "widgetOutlineOpacity": 1,
      "widgetOutlineThickness": 1,
      "fontScale": 1,
      "iconScale": 1,
      "autoHide": false,
      "autoHideStrict": false,
      "autoHideDelay": 250,
      "showOnWindowsOpen": false,
      "openOnOverview": false,
      "visible": true,
      "popupGapsAuto": true,
      "popupGapsManual": 4,
      "maximizeDetection": true,
      "useOverlayLayer": false,
      "hideOnFullscreen": false,
      "scrollEnabled": true,
      "scrollXBehavior": "focusWindow",
      "scrollYBehavior": "workspace",
      "middleClickAction": "none",
      "rightClickAction": "none",
      "clickActionFollowMouse": false,
      "shadowIntensity": 0,
      "shadowOpacity": 60,
      "shadowColorMode": "default",
      "shadowCustomColor": "#000000",
      "shadowDirectionMode": "inherit",
      "shadowDirection": "top",
      "clickThrough": false,
      "hoverPopouts": false,
      "hoverPopoutDelay": 150,
      "island": true,
      "dot": false,
      "islandCompactThickness": 38,
      "islandSatelliteGap": 12
    }
  ],
  "density": "comfortable",
  "interfaceStyle": "expressive",
  "builtInPluginSettings": {
    "dms_qr_generator": {
      "trigger": "qrg"
    },
    "dms_power": {
      "trigger": "pw"
    },
    "dms_clipboard_search": {
      "trigger": "cb"
    },
    "dms_settings_search": {
      "trigger": "?"
    }
  },
  "launcherStyle": "spotlight",
  "currentThemeName": "blue",
  "currentThemeCategory": "generic",
  "matugenSpec": "dms",
  "matugenScheme": "scheme-tonal-spot",
  "blurWallpaperOnOverview": true,
  "terminalPalette": "default",
  "greeterAutoLogin": false,
  "blurredWallpaperLayer": false,
  "iconThemeDark": "dux-icons",
  "iconThemeLight": "dux-icons",
  "blurBorderEnabled": true,
  "blurBorderOpacity": 0.18,
  "popupTransparency": 0.76,
  "blurEnabled": true,
  "blurStrength": 56,
  "foregroundLayerTransparency": 0.78,
  "blurLayerOutlineOpacity": 0.1,
  "floatingWindowTitleBars": false,
  "matugenSeedColor": ""
}
EOF

step "Writing frosted blur & hidden titlebar settings for Dux Files, Dux Edit, Dux Calendar, and Kitty"
for app_cfg in \
  "$HOME/.config/dfiles/ui-settings.json" \
  "$HOME/.config/dux/edit/settings.json" \
  "$HOME/.config/dankcal/ui-settings.json"; do
  cat <<'EOF' > "$app_cfg"
{
  "blurEnabled": true,
  "floatingWindowTransparency": 0.76,
  "floatingWindowForegroundLayers": true,
  "floatingWindowForegroundTransparency": 0.78,
  "windowTitleBars": false
}
EOF
done

cat <<'EOF' > "$HOME/.config/kitty/kitty.conf"
# Font Configuration
font_size 12.0

# Window Configuration
window_padding_width 12
background_opacity 0.76
background_blur 56
hide_window_decorations yes
remember_window_size no

# Cursor Configuration
cursor_shape block
cursor_blink_interval 1

# Scrollback
scrollback_lines 3000

# Terminal features
copy_on_select yes
strip_trailing_spaces smart

# Key bindings for common actions
map ctrl+shift+n new_window
map ctrl+t new_tab
map ctrl+plus change_font_size all +1.0
map ctrl+minus change_font_size all -1.0
map ctrl+0 change_font_size all 0

# Tab configuration
tab_bar_style powerline
tab_bar_align left

# Shell integration
shell_integration enabled

# Dank color generation
include dank-tabs.conf
include dank-theme.conf
EOF

step "Wiring Pixel Material You Dux Icons + Matugen auto-recolor hook"
cat <<'EOF' > "$HOME/.config/matugen/templates/dux-icons-palette.json"
{
  "tile": "{{colors.surface_container_highest.default.hex}}",
  "glyph": "{{colors.primary.default.hex}}"
}
EOF

cat <<EOF > "$HOME/.config/matugen/config.toml"
[config]

[templates.dux_icons]
input_path = '$HOME/.config/matugen/templates/dux-icons-palette.json'
output_path = '$HOME/.cache/dms/dux-icons-palette.json'
post_hook = 'dux-icons --app-style themed --shape circle --palette $HOME/.cache/dms/dux-icons-palette.json'
EOF

# Seed initial dark-theme palette (matches DMS 'blue' theme) and build icons now
cat <<'EOF' > "$HOME/.cache/dms/dux-icons-palette.json"
{
  "tile": "#32353a",
  "glyph": "#42a5f5"
}
EOF

dux-icons --app-style themed --shape circle --palette "$HOME/.cache/dms/dux-icons-palette.json"
ok "Generated Pixel dark-theme circular Dux Icons in ~/.local/share/icons/dux-icons."

step "Writing GTK/Qt icon theme, Electron Wayland env, XDG portals, and defaults"
cat <<'EOF' > "$HOME/.config/gtk-3.0/settings.ini"
[Settings]
gtk-icon-theme-name=dux-icons
EOF

cat <<'EOF' > "$HOME/.config/gtk-4.0/settings.ini"
[Settings]
gtk-icon-theme-name=dux-icons
EOF

cat <<'EOF' > "$HOME/.config/qt5ct/qt5ct.conf"
[Appearance]
icon_theme=dux-icons
EOF

cat <<EOF > "$HOME/.config/qt6ct/qt6ct.conf"
[Appearance]
icon_theme=dux-icons
custom_palette=true
color_scheme_path=$HOME/.local/share/color-schemes/DankMatugen.colors
EOF

cat <<'EOF' > "$HOME/.config/environment.d/10-wayland.conf"
ELECTRON_OZONE_PLATFORM_HINT=auto
EOF

cat <<'EOF' > "$HOME/.config/xdg-desktop-portal/niri-portals.conf"
[preferred]
default=gnome;gtk;
org.freedesktop.impl.portal.Access=gtk;
org.freedesktop.impl.portal.Notification=gtk;
org.freedesktop.impl.portal.Secret=gnome-keyring;
org.freedesktop.impl.portal.FileChooser=dfiles;
EOF

printf 'kitty.desktop\n' > "$HOME/.config/xdg-terminals.list"

if [[ "$INSTALL_PERSONAL_APPS" == "yes" ]]; then
  cat <<'EOF' > "$HOME/.config/mimeapps.list"
[Default Applications]
x-scheme-handler/antigravity=antigravity.desktop
text/html=helium.desktop
x-scheme-handler/http=helium.desktop
x-scheme-handler/https=helium.desktop
x-scheme-handler/about=helium.desktop
x-scheme-handler/unknown=helium.desktop

[Added Associations]
x-scheme-handler/antigravity=antigravity.desktop;
EOF
fi

# ------------------------------------------------------------------------------
# 7. Configure greetd + dms-greeter + PAM gnome-keyring Auto-Unlock
# ------------------------------------------------------------------------------
step "Configuring PAM gnome-keyring auto-unlock in /etc/pam.d/greetd"
if [[ -f /etc/pam.d/greetd ]]; then
  if ! grep -q "pam_gnome_keyring.so" /etc/pam.d/greetd; then
    sudo cp -a /etc/pam.d/greetd /etc/pam.d/greetd.bak
    sudo awk '
      /^auth[[:space:]]+include[[:space:]]+system-local-login/ {
        print
        print "auth       optional     pam_gnome_keyring.so"
        next
      }
      /^session[[:space:]]+include[[:space:]]+system-local-login/ {
        print
        print "session    optional     pam_gnome_keyring.so auto_start"
        next
      }
      { print }
    ' /etc/pam.d/greetd.bak | sudo tee /etc/pam.d/greetd >/dev/null
    ok "Added pam_gnome_keyring.so to /etc/pam.d/greetd (backup at /etc/pam.d/greetd.bak)."
  else
    ok "/etc/pam.d/greetd already includes pam_gnome_keyring.so."
  fi
else
  warn "/etc/pam.d/greetd not found; creating standard greetd PAM file with gnome-keyring."
  sudo tee /etc/pam.d/greetd >/dev/null <<'EOF'
#%PAM-1.0

auth       required     pam_securetty.so
auth       requisite    pam_nologin.so
auth       include      system-local-login
auth       optional     pam_gnome_keyring.so
account    include      system-local-login
session    include      system-local-login
session    optional     pam_gnome_keyring.so auto_start
EOF
fi

step "Enabling greetd + dms-greeter and syncing user theme/settings"
# Disable any other display manager that might conflict with greetd
for dm in gdm.service sddm.service lightdm.service ly.service; do
  if systemctl is-enabled "$dm" >/dev/null 2>&1; then
    sudo systemctl disable "$dm" || true
  fi
done

sudo usermod -aG greeter,input "$USER"
sudo mkdir -p /var/cache/dms-greeter
sudo chown -R greeter:greeter /var/cache/dms-greeter
sudo chmod 2770 /var/cache/dms-greeter

sudo dms-greeter enable -y || true

if [[ ! -f /etc/greetd/config.toml ]] || ! grep -q "dms-greeter" /etc/greetd/config.toml; then
  [[ -f /etc/greetd/config.toml ]] && sudo cp -a /etc/greetd/config.toml /etc/greetd/config.toml.bak
  sudo mkdir -p /etc/greetd
  sudo tee /etc/greetd/config.toml >/dev/null <<'EOF'
[terminal]
vt = 1

[default_session]
user = "greeter"
command = "/usr/bin/dms-greeter --command niri --cache-dir /var/cache/dms-greeter"
EOF
fi

DMS_PRIVESC=sudo dms-greeter sync -y || warn "dms-greeter sync reported a warning; you can re-run 'dms-greeter sync' after rebooting."
sudo systemctl enable greetd.service
ok "greetd and dms-greeter enabled (password login unlocks gnome-keyring automatically)."

# ------------------------------------------------------------------------------
# 8. Enable User Systemd Services & Validate Config
# ------------------------------------------------------------------------------
step "Enabling user systemd services"
systemctl --user add-wants niri.service dms.service || {
  mkdir -p "$HOME/.config/systemd/user/niri.service.wants"
  ln -sf /usr/lib/systemd/user/dms.service "$HOME/.config/systemd/user/niri.service.wants/dms.service"
}

systemctl --user enable \
  dsearch.service \
  dfiles.service \
  dcal.service \
  pipewire.socket \
  pipewire-pulse.socket \
  wireplumber.service \
  gnome-keyring-daemon.socket \
  xdg-user-dirs.service || warn "Some user units could not be enabled from this shell; they will activate on graphical login."
ok "User systemd services enabled."

step "Validating Niri configuration"
niri validate
if [[ -f /etc/greetd/niri/config.kdl ]]; then
  niri validate -c /etc/greetd/niri/config.kdl || warn "Greeter niri config validation warning (will regenerate on next dms-greeter sync)."
fi
ok "Niri configuration passed validation!"

# ------------------------------------------------------------------------------
# Final Summary
# ------------------------------------------------------------------------------
printf '\n%s============================================================%s\n' "$C_GREEN" "$C_RESET"
printf '%s  Setup Complete!%s\n' "$C_GREEN" "$C_RESET"
printf '%s============================================================%s\n' "$C_GREEN" "$C_RESET"
echo "  GPU profile installed: $GPU_CHOICE"
echo "  Brightness setup:      $BRIGHTNESS_MODE"
echo "  Display manager:       greetd + dms-greeter (Niri + Dux Shell)"
echo "  Keyring:               PAM auto-unlock on login (autologin disabled)"
echo "  Style:                 Pixel M3 Expressive blur + circular dark Dux Icons"
echo "  Keybinds cheatsheet:   Press Mod+K once logged in"
if [[ "$APPLY_DDC_BRIGHTNESS" == "yes" ]]; then
  echo "  External monitors:     DDC/CI enabled (verify after reboot with 'dms brightness list' / 'ddcutil detect')"
fi
if [[ "$INSTALL_PERSONAL_APPS" == "no" ]]; then
  echo "  Note:                  Mod+B (helium-browser) and Mod+A (antigravity) were kept"
  echo "                         in ~/.config/niri/dms/binds.kdl — edit if you prefer other apps."
fi
echo ""

read -r -p "Reboot now to launch into Dux Greeter + Niri? [y/N]: " reboot_ans
if [[ "${reboot_ans,,}" == "y" || "${reboot_ans,,}" == "yes" ]]; then
  sudo reboot
else
  info "Run 'sudo reboot' whenever you're ready."
fi
