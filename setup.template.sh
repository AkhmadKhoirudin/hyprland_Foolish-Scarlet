#!/usr/bin/env bash
# ============================================================================
# setup.sh — installer otomatis dotfiles Hyprland (AkhmadKhoirudin)
# ----------------------------------------------------------------------------
# Pemakaian:
#   bash <(curl -s https://raw.githubusercontent.com/AkhmadKhoirudin/hyprland_Foolish-Scarlet/main/setup.sh)
#
# Opsi:
#   --user-only       hanya pasang dotfiles ( ~/.config ), tanpa /etc & paket
#   --no-packages     lewati instalasi paket pacman/AUR
#   --no-system       lewati konfigurasi /etc (sysctl, earlyoom, sshd, nvidia)
#   --no-ssh          lewati sshd
#   --no-nvidia       lewati driver NVIDIA
#   --apps            ikut pasang firefox, kitty, dolphin
#   --dry-run         hanya cetak rencana, tanpa mengubah sistem
#   -h, --help        bantuan
#
# Environment:
#   NVIDIA_PKGS="nama paket ..."   timpa daftar paket driver NVIDIA
#   REPO_BASE                      (tidak dipakai; payload sudah ditanam)
# ============================================================================

set -Eeuo pipefail
IFS=$'\n\t'

readonly SETUP_VERSION="1.0.0"
STAMP="$(date +%Y%m%d_%H%M%S)"
WORKDIR="$(mktemp -d "${TMPDIR:-/tmp}/hyperland-setup.XXXXXX")"
trap 'rm -rf "$WORKDIR"' EXIT

USER_ONLY=0
NO_PACKAGES=0
NO_SYSTEM=0
NO_SSH=0
NO_NVIDIA=0
NO_DEVTOOLS=0
WITH_APPS=0
DRY_RUN=0

usage() {
    cat <<'USAGE'
setup.sh — installer otomatis dotfiles Hyprland (AkhmadKhoirudin)

Pemakaian:
  bash <(curl -s https://raw.githubusercontent.com/AkhmadKhoirudin/hyprland_Foolish-Scarlet/main/setup.sh)

Opsi:
  --user-only       hanya pasang dotfiles (~/.config), tanpa paket & /etc
  --no-packages     lewati instalasi paket pacman/AUR
  --no-system       lewati konfigurasi /etc (sysctl, earlyoom, sshd, nvidia)
  --no-ssh          lewati sshd
  --no-nvidia       lewati driver NVIDIA
  --no-devtools     lewati node/npm/bun + OpenCode
  --apps            ikut pasang firefox, kitty, dolphin
  --dry-run         hanya cetak rencana, tanpa mengubah sistem
  -h, --help        bantuan

Environment:
  NVIDIA_PKGS="nama paket ..."   timpa daftar paket driver NVIDIA
USAGE
    exit 0
}

while (($#)); do
    case "$1" in
        --user-only)   USER_ONLY=1 ;;
        --no-packages) NO_PACKAGES=1 ;;
        --no-system)   NO_SYSTEM=1 ;;
        --no-ssh)      NO_SSH=1 ;;
        --no-nvidia)   NO_NVIDIA=1 ;;
        --no-devtools) NO_DEVTOOLS=1 ;;
        --apps)        WITH_APPS=1 ;;
        --dry-run)     DRY_RUN=1 ;;
        -h|--help)     usage ;;
        *) printf 'Opsi tidak dikenal: %s\n' "$1" >&2; exit 2 ;;
    esac
    shift
done

((USER_ONLY)) && { NO_PACKAGES=1; NO_SYSTEM=1; }

# ---------------------------------------------------------------------------
# Warna & logging
# ---------------------------------------------------------------------------
if [[ -t 1 ]]; then
    C_R=$'\033[0;31m'; C_G=$'\033[0;32m'; C_Y=$'\033[1;33m'
    C_B=$'\033[0;34m'; C_0=$'\033[0m'
else
    C_R=''; C_G=''; C_Y=''; C_B=''; C_0=''
fi

info() { printf '%s[*]%s %s\n' "$C_B" "$C_0" "$*"; }
ok()   { printf '%s[+]%s %s\n' "$C_G" "$C_0" "$*"; }
warn() { printf '%s[!]%s %s\n' "$C_Y" "$C_0" "$*" >&2; }
fail() { printf '%s[x]%s %s\n' "$C_R" "$C_0" "$*" >&2; }

# ---------------------------------------------------------------------------
# Hak akses & identitas pengguna target
# ---------------------------------------------------------------------------
CAN_SUDO=0
SUDO=()
if ((EUID == 0)); then
    CAN_SUDO=1
elif command -v sudo >/dev/null 2>&1; then
    if sudo -n true 2>/dev/null || { [[ -t 0 ]] && sudo -v; }; then
        CAN_SUDO=1
        SUDO=(sudo)
    fi
fi

root() {
    if ((CAN_SUDO)); then
        "${SUDO[@]}" "$@"
    else
        warn "sudo tidak tersedia -> dilewati: $*"
        return 0
    fi
}

TARGET_USER="$(id -un)"
TARGET_HOME="${HOME:-/home/$TARGET_USER}"
if ((EUID == 0)) && [[ -n "${SUDO_USER:-}" ]]; then
    TARGET_USER="$SUDO_USER"
    TARGET_HOME="$(getent passwd "$SUDO_USER" 2>/dev/null | cut -d: -f6 || true)"
    [[ -n "$TARGET_HOME" ]] || TARGET_HOME="/home/$TARGET_USER"
fi
TARGET_UID="$(id -u "$TARGET_USER" 2>/dev/null || echo 1000)"
BACKUP_DIR="$TARGET_HOME/.config/hyperland-setup-backup-$STAMP"

as_user() {
    if ((EUID == 0)) && [[ "$TARGET_USER" != "root" ]]; then
        runuser -u "$TARGET_USER" -- "$@"
    else
        "$@"
    fi
}

backup_path() {
    local src="$1" dest="$BACKUP_DIR/${1#/}"
    [[ -e "$src" ]] || return 0
    if ((DRY_RUN)); then return 0; fi
    mkdir -p "$(dirname "$dest")" 2>/dev/null || true
    case "$src" in
        /etc/*|/usr/*) root cp -a -- "$src" "$dest" 2>/dev/null || warn "gagal backup $src" ;;
        *)             cp -a -- "$src" "$dest" 2>/dev/null || warn "gagal backup $src" ;;
    esac
}

render() {
    # path di backup masih memakai /home/neko & uid 1000 seperti di mesin sumber
    sed -e "s|/home/neko|${TARGET_HOME}|g" \
        -e "s|/run/user/1000|/run/user/${TARGET_UID}|g" \
        -e "s|^User=neko$|User=${TARGET_USER}|g" \
        "$1" > "$2"
}

install_user_file() {
    local src="$1" dst="$2" mode="${3:-644}"
    info "pasang $dst"
    ((DRY_RUN)) && return 0
    backup_path "$dst"
    if ((EUID == 0)) && [[ "$TARGET_USER" != "root" ]]; then
        runuser -u "$TARGET_USER" -- env HOME="$TARGET_HOME" bash -c '
            src=$1; dst=$2; mode=$3; home=$4; uid=$5; name=$6
            mkdir -p "$(dirname "$dst")"
            sed -e "s|/home/neko|$home|g" \
                -e "s|/run/user/1000|/run/user/$uid|g" \
                -e "s|^User=neko$|User=$name|g" "$src" > "$dst"
            chmod "$mode" "$dst"
        ' _ "$src" "$dst" "$mode" "$TARGET_HOME" "$TARGET_UID" "$TARGET_USER"
    else
        mkdir -p "$(dirname "$dst")"
        render "$src" "$dst"
        chmod "$mode" "$dst"
    fi
}

install_system_file() {
    local src="$1" dst="$2" mode="${3:-644}" tmp="$WORKDIR/render-${RANDOM}.tmp"
    info "pasang $dst"
    ((DRY_RUN)) && return 0
    render "$src" "$tmp"
    backup_path "$dst"
    root install -D -m "$mode" "$tmp" "$dst"
}

# ---------------------------------------------------------------------------
# Payload (tertanam di dalam script ini, tidak perlu git clone)
# ---------------------------------------------------------------------------
info "Mengekstrak konfigurasi bawaan..."
PAYLOAD_B64="$(cat <<'EOP'
@@PAYLOAD@@
EOP
)"
printf '%s\n' "$PAYLOAD_B64" | base64 -d | tar -xzf - -C "$WORKDIR"
[[ -d "$WORKDIR/hypr" && -d "$WORKDIR/system" ]] || { fail "payload rusak"; exit 1; }
ok "payload siap ($(du -sh "$WORKDIR" | cut -f1))"

# ---------------------------------------------------------------------------
# Paket
# ---------------------------------------------------------------------------
join_list() {
    local IFS=' '
    printf '%s' "$*"
}

install_official() {
    local -a missing=()
    local p
    for p in "$@"; do
        pacman -Q "$p" >/dev/null 2>&1 || missing+=("$p")
    done
    ((${#missing[@]})) || { ok "paket sudah terpasang: $(join_list "$@")"; return 0; }
    info "pasang paket: $(join_list "${missing[@]}")"
    ((DRY_RUN)) && return 0
    root pacman -S --needed --noconfirm "${missing[@]}" \
        || warn "sebagian paket gagal dipasang: $(join_list "${missing[@]}")"
}

AUR_HELPER=""
for helper in yay paru; do
    if command -v "$helper" >/dev/null 2>&1; then AUR_HELPER="$helper"; break; fi
done

ensure_aur_helper() {
    [[ -n "$AUR_HELPER" ]] && return 0
    info "AUR helper belum ada -> memasang yay-bin"
    ((DRY_RUN)) && { AUR_HELPER="yay(dry-run)"; return 0; }
    install_official git base-devel
    local build="$WORKDIR/yay-bin"
    if as_user git clone --depth 1 https://aur.archlinux.org/yay-bin.git "$build" >/dev/null 2>&1; then
        if as_user bash -c 'cd "$1" && makepkg -si --noconfirm' _ "$build" >/dev/null 2>&1; then
            AUR_HELPER="yay"
        else
            warn "gagal membangun yay-bin"
            return 1
        fi
    else
        warn "gagal mengunduh yay-bin"
        return 1
    fi
}

install_packages() {
    ((NO_PACKAGES)) && { info "lewati paket (--no-packages)"; return 0; }
    [[ -r /etc/arch-release ]] || warn "bukan Arch Linux: pacman mungkin tidak tersedia"
    command -v pacman >/dev/null 2>&1 || { warn "pacman tidak ditemukan -> lewati paket"; return 0; }

    local -a core=(
        hyprland waybar wofi awww grim slurp playerctl dunst
        gtk3 gtk-layer-shell python-gobject brightnessctl
        noto-fonts noto-fonts-emoji ttf-firacode-nerd
        pipewire wireplumber xdg-desktop-portal-hyprland
        polkit-kde-agent openssh earlyoom util-linux zram-generator
        nodejs npm bun fastfetch code
    )
    ((WITH_APPS)) && core+=(firefox kitty dolphin)
    install_official "${core[@]}"

    ((NO_NVIDIA)) && return 0
    local gpu_line
    gpu_line="$(lspci 2>/dev/null | grep -i 'vga\|3d controller' | grep -i nvidia | head -n1 || true)"
    [[ -n "$gpu_line" ]] || { info "GPU NVIDIA tidak terdeteksi -> driver dilewati"; return 0; }
    info "GPU terdeteksi: ${gpu_line#*: }"

    local -a nvpkgs=()
    local use_nouveau=0
    if [[ -n "${NVIDIA_PKGS:-}" ]]; then
        local IFS=' '
        read -r -a nvpkgs <<< "$NVIDIA_PKGS"
    elif [[ "$gpu_line" =~ GK[0-9]|Kepler|Fermi|GT\ ?6[0-9]0|GTX\ ?6[0-9]0|Quadro\ ?K ]]; then
        # Kepler/legacy: NVIDIA 470xx proprietary tidak kompatibel dengan GBM/DRM
        # Hyprland modern (Aquamarine) -> crash initDRMFormats. Default: nouveau.
        use_nouveau=1
        warn "GPU Kepler/legacy terdeteksi. Driver NVIDIA 470xx sering crash di Hyprland modern."
        warn "Default: pakai nouveau (Wayland/GBM kompatibel). Untuk paksa 470xx: NVIDIA_PKGS='nvidia-470xx-dkms nvidia-470xx-utils'"
    else
        nvpkgs=(nvidia nvidia-utils)
    fi

    if ((use_nouveau)); then
        info "pasang stack nouveau/Mesa untuk Hyprland"
        install_official mesa vulkan-nouveau libva-mesa-driver
        # pastikan config modprobe NVIDIA proprietary tidak tertinggal
        if [[ -f /etc/modprobe.d/hyperland-nvidia.conf ]] && ((!DRY_RUN)); then
            backup_path /etc/modprobe.d/hyperland-nvidia.conf
            root rm -f /etc/modprobe.d/hyperland-nvidia.conf
            info "menghapus /etc/modprobe.d/hyperland-nvidia.conf (tidak cocok untuk nouveau)"
        fi
        ok "stack nouveau siap (setelah reboot pastikan driver kernel: nouveau)"
        return 0
    fi

    install_official linux-headers
    if ensure_aur_helper; then
        info "pasang driver NVIDIA: $(join_list "${nvpkgs[@]}")"
        if ((DRY_RUN)); then
            ok "dry-run: ${AUR_HELPER} -S --needed --noconfirm $(join_list "${nvpkgs[@]}")"
        else
            "${AUR_HELPER}" -S --needed --noconfirm "${nvpkgs[@]}" \
                || warn "instalasi driver NVIDIA gagal (cek log AUR helper)"
        fi
    else
        warn "AUR helper tidak tersedia -> driver NVIDIA dilewati"
    fi
}

# ---------------------------------------------------------------------------
# Dotfiles ~/.config
# ---------------------------------------------------------------------------
USER_CONFIG_DIRS=(hypr waybar wofi kitty environment.d systemd opencode)

install_dotfiles() {
    info "Memasang dotfiles ke $TARGET_HOME/.config"
    local dir src rel dst mode
    for dir in "${USER_CONFIG_DIRS[@]}"; do
        ((DRY_RUN)) && { find "$WORKDIR/$dir" -type f | sed "s|$WORKDIR|$TARGET_HOME/.config|"; continue; }
        while IFS= read -r -d '' src; do
            rel="${src#"$WORKDIR/"}"
            dst="$TARGET_HOME/.config/$rel"
            mode="$(stat -c '%a' "$src")"
            install_user_file "$src" "$dst" "$mode"
        done < <(find "$WORKDIR/$dir" -type f -print0)
    done

    # shellcheck disable=SC2086
    as_user mkdir -p "$TARGET_HOME/.config/hypr/wallpapers" "$TARGET_HOME/.local/bin"
    local bin
    for bin in "$WORKDIR"/local-bin/*; do
        [[ -f "$bin" ]] || continue
        install_user_file "$bin" "$TARGET_HOME/.local/bin/${bin##*/}" "$(stat -c '%a' "$bin")"
    done

    # Fastfetch saat membuka kitty (idempotent)
    local ff_hook='if [[ $- == *i* && -n "${KITTY_WINDOW_ID:-}" ]] && command -v fastfetch >/dev/null 2>&1; then fastfetch; fi'
    append_line_once "$TARGET_HOME/.bashrc" "$ff_hook"
    ok "dotfiles terpasang"
}

# ---------------------------------------------------------------------------
# Node.js / npm / Bun / OpenCode
# ---------------------------------------------------------------------------
append_line_once() {
    local file="$1" line="$2"
    [[ -e "$file" ]] || as_user touch "$file"
    if grep -Fqx -- "$line" "$file" 2>/dev/null; then return 0; fi
    info "tambah baris ke $file"
    ((DRY_RUN)) && return 0
    backup_path "$file"
    if ((EUID == 0)) && [[ "$TARGET_USER" != "root" ]]; then
        runuser -u "$TARGET_USER" -- bash -c 'printf "\n%s\n" "$1" >> "$2"' _ "$line" "$file"
    else
        printf '\n%s\n' "$line" >> "$file"
    fi
}

install_devtools() {
    ((NO_DEVTOOLS)) && { info "lewati devtools (--no-devtools)"; return 0; }
    local version="${OPENCODE_VERSION:-2.4.2}"

    # Sama seperti mesin sumber: npm prefix & PATH global
    append_line_once "$TARGET_HOME/.npmrc" 'prefix=~/.npm-global'
    append_line_once "$TARGET_HOME/.bashrc" 'export PATH="$HOME/.npm-global/bin:$PATH"'
    export PATH="$TARGET_HOME/.npm-global/bin:$PATH"

    if ! command -v npm >/dev/null 2>&1; then
        warn "npm tidak ditemukan -> lewati instalasi OpenCode/plugin npm"
        return 0
    fi

    info "pasang @opencode/cli@${version} ke ~/.npm-global"
    ((DRY_RUN)) && { ok "dry-run: npm install -g @opencode/cli@${version}"; return 0; }
    if as_user env HOME="$TARGET_HOME" NPM_CONFIG_PREFIX="$TARGET_HOME/.npm-global" \
        npm install -g "@opencode/cli@${version}" >/dev/null 2>&1; then
        ok "OpenCode ${version} terpasang"
    else
        warn "gagal memasang @opencode/cli@${version} (cek koneksi npm)"
    fi

    # alias opencode2 yang ada di mesin sumber
    if [[ -x "$TARGET_HOME/.npm-global/bin/opencode" && ! -e "$TARGET_HOME/.npm-global/bin/opencode2" ]]; then
        as_user ln -s opencode "$TARGET_HOME/.npm-global/bin/opencode2" 2>/dev/null || true
    fi

    # Bangun ulang plugin dari package.json (node_modules tidak disimpan di repo)
    if [[ -f "$TARGET_HOME/.config/opencode/package.json" ]]; then
        info "pasang plugin OpenCode dari package.json"
        if as_user env HOME="$TARGET_HOME" PATH="$TARGET_HOME/.npm-global/bin:$PATH" \
            npm install --prefix "$TARGET_HOME/.config/opencode" >/dev/null 2>&1; then
            ok "plugin OpenCode terpasang"
        else
            warn "gagal memasang plugin OpenCode"
        fi
    fi

    # service.json asli mengandung password -> jangan disimpan di repo publik
    local svc="$TARGET_HOME/.config/opencode/service.json"
    if [[ -e "$svc" ]]; then
        info "service.json sudah ada, tidak diubah"
        return 0
    fi
    local pass
    pass="$(head -c 32 /dev/urandom | base64 | tr -dc 'A-Za-z0-9_-' | head -c 32)"
    as_user bash -c 'umask 077; printf "{\n  \"password\": \"%s\"\n}\n" "$1" > "$2"' _ "$pass" "$svc"
    ok "service.json dibuat dengan password acak (chmod 600)"
}

install_system_settings() {
    ((NO_SYSTEM)) && { info "lewati pengaturan sistem (--no-system)"; return 0; }
    command -v systemctl >/dev/null 2>&1 || { warn "systemctl tidak ada"; return 0; }

    # Memori: swappiness + earlyoom + notifikasi OOM + zram
    install_system_file "$WORKDIR/system/sysctl.d/99-memory.conf" \
        /etc/sysctl.d/99-memory.conf 644
    install_system_file "$WORKDIR/system/earlyoom.default" \
        /etc/default/earlyoom 644
    install_system_file "$WORKDIR/system/systemd/system/earlyoom.service.d/override.conf" \
        /etc/systemd/system/earlyoom.service.d/override.conf 644
    install_system_file "$WORKDIR/system/systemd/zram-generator.conf" \
        /etc/systemd/zram-generator.conf 644
    if ((DRY_RUN)); then
        info "dry-run: sysctl --system; systemctl enable --now earlyoom"
    else
        root sysctl --system >/dev/null 2>&1 || warn "sysctl --system gagal (berlaku setelah reboot)"
        root systemctl daemon-reload >/dev/null 2>&1 || true
        root systemctl enable --now earlyoom.service >/dev/null 2>&1 || warn "earlyoom gagal diaktifkan"
        root systemctl start systemd-zram-setup@zram0.service >/dev/null 2>&1 || true
    fi

    # SSH server (port 22 + 2222)
    if ((NO_SSH)); then
        info "lewati sshd (--no-ssh)"
    else
        install_system_file "$WORKDIR/system/sshd_config.d/99-hyperland.conf" \
            /etc/ssh/sshd_config.d/99-hyperland.conf 644
        if ((DRY_RUN)); then
            info "dry-run: sshd -t && systemctl enable --now sshd"
        elif command -v sshd >/dev/null 2>&1; then
            if root sshd -t >/dev/null 2>&1; then
                root systemctl enable --now sshd.service >/dev/null 2>&1 || warn "sshd gagal diaktifkan"
                ok "sshd aktif di port 22 dan 2222"
            else
                warn "konfigurasi sshd invalid -> periksa /etc/ssh/sshd_config.d/99-hyperland.conf"
            fi
        else
            warn "sshd tidak ditemukan"
        fi
    fi

    # NVIDIA proprietary: opsi modeset untuk Wayland.
    # Jangan pasang untuk Kepler/legacy (default nouveau untuk Hyprland modern).
    if ((NO_NVIDIA == 0)) && lspci 2>/dev/null | grep -qi nvidia; then
        local gpu_line_sys
        gpu_line_sys="$(lspci 2>/dev/null | grep -i 'vga\|3d controller' | grep -i nvidia | head -n1 || true)"
        if [[ -n "${NVIDIA_PKGS:-}" ]] || [[ ! "$gpu_line_sys" =~ GK[0-9]|Kepler|Fermi|GT\ ?6[0-9]0|GTX\ ?6[0-9]0|Quadro\ ?K ]]; then
            install_system_file "$WORKDIR/system/modprobe.d/hyperland-nvidia.conf" \
                /etc/modprobe.d/hyperland-nvidia.conf 644
        else
            info "Lewati modprobe nvidia_drm untuk GPU Kepler/legacy (menggunakan nouveau)"
        fi
    fi

    # Wrapper Firefox penghemat memori (jangan menimpa yang sudah ada)
    if ((DRY_RUN)); then
        info "dry-run: symlink /usr/local/bin/firefox -> run_browser_limited.sh"
    elif [[ ! -e /usr/local/bin/firefox ]]; then
        root ln -s "$TARGET_HOME/.config/hypr/scripts/run_browser_limited.sh" /usr/local/bin/firefox \
            || warn "gagal membuat wrapper firefox"
    else
        info "wrapper firefox sudah ada, tidak diubah"
    fi

    # Dokumen kondisi driver saat backup
    install_user_file "$WORKDIR/docs/NVIDIA-STATE.md" \
        "$TARGET_HOME/.config/hyprland_Foolish-Scarlet/NVIDIA-STATE.md" 644

    # Aktifkan user service yang dipakai (abaikan bila belum ada sesi grafis)
    local unit
    for unit in waybar.service pipewire.socket pipewire-pulse.socket wireplumber.service dunst.service; do
        ((DRY_RUN)) && { info "dry-run: systemctl --user enable $unit"; continue; }
        if ((EUID == 0)) && [[ "$TARGET_USER" != "root" ]]; then
            runuser -u "$TARGET_USER" -- env \
                XDG_RUNTIME_DIR="/run/user/$TARGET_UID" \
                DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$TARGET_UID/bus" \
                systemctl --user enable "$unit" >/dev/null 2>&1 || true
        else
            systemctl --user enable "$unit" >/dev/null 2>&1 || true
        fi
    done
    ok "pengaturan sistem selesai"
}

# ---------------------------------------------------------------------------
# Eksekusi
# ---------------------------------------------------------------------------
printf '\n'
if ((DRY_RUN)); then warn "MODE DRY-RUN: tidak ada perubahan yang ditulis"; fi
install_packages
install_dotfiles
install_devtools
install_system_settings

if ((!DRY_RUN && CAN_SUDO)) && [[ -d "$BACKUP_DIR" ]]; then
    root chown -R "${TARGET_USER}:$(id -gn "$TARGET_USER")" "$BACKUP_DIR" 2>/dev/null || true
fi

# ---------------------------------------------------------------------------
# Ringkasan
# ---------------------------------------------------------------------------
printf '\n'
ok "SELESAI — setup.sh v${SETUP_VERSION}"
cat <<EOF

  Target pengguna : ${TARGET_USER} (${TARGET_HOME})
  Backup lama     : ${BACKUP_DIR}
  Config dipasang : ~/.config/{hypr,waybar,wofi,kitty,environment.d,systemd/user}
  Screenshot      : tombol Print -> grim + slurp -> clipboard
  Memori          : vm.swappiness=100, earlyoom, zram (zstd), browser 3G/4G, JVM 1G/3G
  SSH             : port 22 + 2222
  NVIDIA          : $(if ((NO_NVIDIA)); then echo 'dilewati'; else echo 'cek NVIDIA-STATE.md (Kepler default: nouveau)'; fi)
  Dev tools       : $(if ((NO_DEVTOOLS)); then echo 'dilewati'; else echo "nodejs + npm + bun + code + opencode ${OPENCODE_VERSION:-2.4.2}"; fi)

Langkah berikutnya:
  - Logout/login (atau reboot) agar Waybar, dunst dan sysctl benar-benar aktif.
  - Jangan lupa pasang kunci SSH ke ~/.ssh/authorized_keys bila mau login tanpa sandi.
  - Cek driver: nvidia-smi (NVIDIA proprietary) atau lspci -k -d ::0300 (nouveau)

EOF
