# dotfiles

Bootstrap script and configuration for taking a fresh **minimal Arch Linux** install (starting from a raw TTY) to a complete **Niri + Dux Shell (DMS)** Wayland desktop across AMD, NVIDIA, Intel, and hybrid GPU machines.

## Quick Start (from a Minimal Arch TTY)

Log in as your regular `sudo`-capable user (not `root`), connect to the internet (`iwctl` or `nmcli`), and run:

### Option A — One-liner with `curl` (no `git` required yet)

```bash
curl -fsSLO https://raw.githubusercontent.com/nmajestic/dotfiles/main/install.sh
chmod +x install.sh
./install.sh
```

### Option B — Clone with `git`

```bash
git clone https://github.com/nmajestic/dotfiles.git ~/Projects/dotfiles
cd ~/Projects/dotfiles
./install.sh
```

## Interactive Prompts

All prompts happen up front before downloads begin, so the rest of the install runs unattended:

1. **GPU Profile** *(auto-detected GPUs are displayed above the prompt)*:
   - `1) AMD` — `mesa`, `vulkan-radeon`, `lib32-mesa`, `lib32-vulkan-radeon`
   - `2) NVIDIA` — `nvidia-open` (or `nvidia-open-dkms` + headers for non-stock kernels), `nvidia-utils`, `lib32-nvidia-utils`, `egl-wayland`, `libva-nvidia-driver` + `nvidia-suspend/hibernate/resume/powerd` services
   - `3) Intel` — `mesa`, `vulkan-intel`, `intel-media-driver`, `lib32-mesa`, `lib32-vulkan-intel`
   - `4) Hybrid: AMD + NVIDIA` *(laptop)*
   - `5) Hybrid: Intel + NVIDIA` *(laptop)*
2. **Brightness Control**:
   - `1) Standard` — no extra brightness workarounds.
   - `2) Laptop backlight fix` — adds `acpi_backlight=native amdgpu.backlight=0` to UKI (`/etc/kernel/cmdline` + `mkinitcpio -P`), `systemd-boot`, or `GRUB` (fixes hybrid AMD+NVIDIA laptops like the ASUS TUF A15 where `nvidia_wmi_ec_backlight` hijacks brightness).
   - `3) Desktop external monitors over DisplayPort/HDMI (DDC/CI)` — installs `i2c-tools` + `ddcutil`, loads `i2c-dev` at boot (`/etc/modules-load.d/i2c-dev.conf`), adds your user to the `i2c` group, and configures `/etc/udev/rules.d/45-i2c-permissions.rules` for native Dux Shell DDC/CI brightness control. *(Make sure DDC/CI is enabled in your monitor's OSD.)*
   - `4) Both` — applies both laptop backlight fix and external monitor DDC/CI.
3. **Personal Apps** *(default: Yes)* — `helium-browser-bin`, `antigravity`, `1password` (auto-imports PGP key), `steam`.
4. **Dev Tools** *(default: Yes)* — `go`, `bun`, `npm`, `pnpm`, `rustup`, `fastfetch`.

### Non-Interactive / CLI Flags

```bash
./install.sh --gpu amd --brightness ddc --yes
./install.sh --gpu amd-nvidia --brightness laptop --yes
./install.sh --gpu nvidia --brightness none --no-dev-tools --yes
./install.sh --gpu intel --brightness ddc --no-personal-apps --yes
```

Run `./install.sh --help` for all options.

## What Gets Installed & Configured

- **System Foundation:** Enables `Color`, `ParallelDownloads = 5`, and `[multilib]` in `/etc/pacman.conf`; auto-detects CPU microcode (`amd-ucode` / `intel-ucode`); configures `zram-generator` (`zstd`), `ufw`, `NetworkManager`, `bluetooth`, `power-profiles-daemon`, `systemd-timesyncd`, `fstrim.timer`, and `paccache.timer`.
- **Wayland Stack & Media:** `niri`, `dux-shell`, `dux-gop`, `matugen`, `xwayland-satellite`, `xdg-desktop-portal-gnome`/`-gtk`, `gnome-keyring`, `libsecret`, `pipewire` + `wireplumber`, GStreamer codecs, `ffmpegthumbnailer`, `gvfs-mtp`/`-smb`, archive utilities, and Noto + JetBrains Mono Nerd fonts.
- **AUR (`paru-bin`) & Dux Suite:** `dux-greeter-bin`, `dux-files-bin`, `dux-edit-bin`, `dux-calendar-bin`, `dux-search-bin`, `dux-icons` (plus optional personal apps).
- **Pixel Material 3 Expressive Style:** Frosted Gaussian blur (`passes 3`, `offset 4`, `blurStrength 56`, `0.76` surface opacity) and hidden window titlebars (`floatingWindowTitleBars: false` / `windowTitleBars: false`) across Dux Shell, Dux Files, Dux Edit, Dux Calendar, and Kitty.
- **Pixel Dark Material You Icons:** Generates circular themed `dux-icons` and wires `~/.config/matugen/config.toml` so icons automatically recolor on wallpaper/theme changes.
- **Niri & Keybinds:** `focus-follows-mouse max-scroll-amount="0%"`, `ELECTRON_OZONE_PLATFORM_HINT=auto` (for both Niri and `systemd --user`), Dux Files as the system file-picker portal, and a conflict-free arrow-only mnemonic keymap (press `Mod+K` anytime for the cheatsheet).
- **Login & Keyring:** Configures `greetd` + `dms-greeter` with `greeterAutoLogin: false` and `pam_gnome_keyring.so` in `/etc/pam.d/greetd` so your `login` keyring unlocks automatically on password login.

## Keybind Highlights

| Key | Action |
|---|---|
| `Mod+Space` | App Launcher (DMS Spotlight) |
| `Mod+T` / `Mod+F` / `Mod+B` | Terminal (`kitty`) / Files (`dfiles`) / Browser (`helium-browser`) |
| `Mod+E` / `Mod+A` / `Mod+C` | Editor (`dux-edit`) / Antigravity IDE / Calendar (`dcal`) |
| `Mod+Q` / `Mod+M` / `Mod+Shift+M` | Close / Maximize column / Fullscreen |
| `Mod+Arrows` / `Mod+Shift+Arrows` | Focus / Move windows & columns |
| `Mod+1`–`9` / `Mod+Shift+1`–`9` | Switch / Move to workspace 1–9 |
| `Mod+Tab` / `Alt+Tab` | Overview / Recent windows |
| `Mod+W` / `Mod+Shift+N` / `Mod+Shift+C` | Wallpapers / Notepad / Color Picker |
| `Mod+K` / `Mod+Shift+L` / `Mod+Escape` | Keybind Cheatsheet / Lock Screen / Power Menu |
| `Mod+Shift+S` / `Print` | Screenshot (Region; `Ctrl+Print` Full, `Alt+Print` Window) |
