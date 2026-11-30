#!/usr/bin/env bash
# ============================================================================
# setup.sh — installer otomatis dotfiles Hyprland (AkhmadKhoirudin)
# ----------------------------------------------------------------------------
# Pemakaian:
#   bash <(curl -s https://raw.githubusercontent.com/AkhmadKhoirudin/waybar_desain/main/setup.sh)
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
  bash <(curl -s https://raw.githubusercontent.com/AkhmadKhoirudin/waybar_desain/main/setup.sh)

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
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
QhGKUIQiFKEIc8L/BzMzD9YAkAEA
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
        hyprland waybar wofi grim slurp playerctl dunst
        gtk3 gtk-layer-shell python-gobject brightnessctl
        noto-fonts noto-fonts-emoji ttf-firacode-nerd
        pipewire wireplumber xdg-desktop-portal-hyprland
        polkit-kde-agent openssh earlyoom util-linux
        nodejs npm bun fastfetch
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
        as_user env HOME="$TARGET_HOME" npm install --prefix "$TARGET_HOME/.config/opencode" >/dev/null 2>&1 \
            || warn "gagal memasang plugin OpenCode"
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

    # Memori: swappiness + earlyoom + notifikasi OOM
    install_system_file "$WORKDIR/system/sysctl.d/99-memory.conf" \
        /etc/sysctl.d/99-memory.conf 644
    install_system_file "$WORKDIR/system/earlyoom.default" \
        /etc/default/earlyoom 644
    install_system_file "$WORKDIR/system/systemd/system/earlyoom.service.d/override.conf" \
        /etc/systemd/system/earlyoom.service.d/override.conf 644
    if ((DRY_RUN)); then
        info "dry-run: sysctl --system; systemctl enable --now earlyoom"
    else
        root sysctl --system >/dev/null 2>&1 || warn "sysctl --system gagal (berlaku setelah reboot)"
        root systemctl daemon-reload >/dev/null 2>&1 || true
        root systemctl enable --now earlyoom.service >/dev/null 2>&1 || warn "earlyoom gagal diaktifkan"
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
        "$TARGET_HOME/.config/waybar_desain/NVIDIA-STATE.md" 644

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
  Memori          : vm.swappiness=100, earlyoom, browser 3G/4G, JVM 1G/3G
  SSH             : port 22 + 2222
  NVIDIA          : $(if ((NO_NVIDIA)); then echo 'dilewati'; else echo 'cek NVIDIA-STATE.md (Kepler default: nouveau)'; fi)
  Dev tools       : $(if ((NO_DEVTOOLS)); then echo 'dilewati'; else echo "nodejs + npm + bun + opencode ${OPENCODE_VERSION:-2.4.2}"; fi)

Langkah berikutnya:
  - Logout/login (atau reboot) agar Waybar, dunst dan sysctl benar-benar aktif.
  - Jangan lupa pasang kunci SSH ke ~/.ssh/authorized_keys bila mau login tanpa sandi.
  - Cek driver: nvidia-smi (NVIDIA proprietary) atau lspci -k -d ::0300 (nouveau)

EOF
