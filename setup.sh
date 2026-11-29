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
NNuxBugHubLzptUaAl5g/a8sgZh3WvcBVNT+LUtzBgjWbssSL7Dmxt5Sa8N8qyy/q1/c7G9wF6pU
Wtm8Wr3gt1bPD/ob53fnVwfSzm5Nv5c2tf231Z6y9c4+vCjxp2fy5saF9O6scDW46lglR7i7F642
Tvv1t4uLQa066EXDJt23BL3QVlkhzwXJ6aRHGWfpSI2Fv+XyRSjokdwHoOJQEC+LfYCFvlzkK5P0
UsduIYdYLAyPltxwCvEXLKjRvmawstUpFUd0Ynn6Tpyubujjkemk48vjO164P9zcNd7s9Ta2SxuH
Belq1erL1e0Bt7L1ZlXcqndvzW5Tqq03Ow1+o9pSzOZRsbdcPre2l5a6xVtTMQplbfWgoQ1uK/XW
9dHhbr/cWAp3fKPbg/q+DjqF0s79/U0Sg+xtHQfl6cZ8WQ+JMX1vR8HS1vtwn6KX736wPr4b2cN3
k/ev2eQ7Wn+9uaa0bMkYOG21b6+ZZqPZrV/dnzQrhyvVaul8VRWvlwa33MW2trdtS/vv9PP2WmlL
ubpr7q8d3py8uyosny8b3dXK9ZHSVN+O7N+7H3vvwiyhd4di8tKd61ec1Ld+4qRdK68e1rW16/VN
W9wsVcqctL1zt81LW8dFvr+u3K626zLf3a0MWk3FtNt1c1dS7HeO1iuXCis37d2zc0Nde1Nt95fX
3nBy/Wb/QHtbXO6PE92n71rS8Cfu2ZcX3FDVI3t3ctG9ahwNlPOlo+MzrvVO0pTt9t1puSPuXB+d
rJZ3nIvd8/V1/uKcr2xahzfdjXPueOXm8OR4e6V/LQvXp83Tg35zxxYvOvphrfO2XqyV7q7KY/v3
OYT3yXv4B1DMfsXpvTuFWl6q3h10lo4aTufkdtNavpI2Nu43lrSWfbFu3KwVr3VFMrvWO/FwcFi/
Pl3aPS1e9ZcbfLl1eGG1awe3xru3jQrfXqvulGtCe/VkpaXJ+uhh91nU8hP2LKh3UfghetavOKln
/cRJe/bwaFk7uNkpdhpHnHXbKRmD+kG5Wzs4PzoSLu5l7k1RPNkRtm7rpxuqfr93c3GqaRfbnYOz
jd7ZwbtSufJ2Z612UDq3Nu/E0n1RNGq1kvYDDLik4ZP0bOLMKKkD3cnS1D04XAFOcMgXlsIc3yvq
Df/muCytK1v9w2NtuXL2dvdU3NE07nh16WbTXuHq8lun3j2sSfX7Vq0hnLQ3zN6A59bvVKW/866+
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
fwHsGx/3AOABAA==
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

    local -a nvpkgs
    if [[ -n "${NVIDIA_PKGS:-}" ]]; then
        local IFS=' '
        read -r -a nvpkgs <<< "$NVIDIA_PKGS"
    elif [[ "$gpu_line" =~ GK[0-9]|Kepler|Fermi ]]; then
        nvpkgs=(nvidia-470xx-dkms nvidia-470xx-utils)   # Kepler: cabang legacy
    else
        nvpkgs=(nvidia nvidia-utils)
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

    # NVIDIA: opsi modeset untuk Wayland (hanya jika GPU NVIDIA ada)
    if ((NO_NVIDIA == 0)) && lspci 2>/dev/null | grep -qi nvidia; then
        install_system_file "$WORKDIR/system/modprobe.d/hyperland-nvidia.conf" \
            /etc/modprobe.d/hyperland-nvidia.conf 644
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
  NVIDIA          : $(if ((NO_NVIDIA)); then echo 'dilewati'; else echo 'cek NVIDIA-STATE.md'; fi)
  Dev tools       : $(if ((NO_DEVTOOLS)); then echo 'dilewati'; else echo "nodejs + npm + bun + opencode ${OPENCODE_VERSION:-2.4.2}"; fi)

Langkah berikutnya:
  - Logout/login (atau reboot) agar Waybar, dunst dan sysctl benar-benar aktif.
  - Jangan lupa pasang kunci SSH ke ~/.ssh/authorized_keys bila mau login tanpa sandi.
  - Cek driver dengan: nvidia-smi

EOF
