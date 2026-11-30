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
        nodejs npm bun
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
USER_CONFIG_DIRS=(hypr waybar wofi environment.d systemd opencode)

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
  Config dipasang : ~/.config/{hypr,waybar,wofi,environment.d,systemd/user}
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
