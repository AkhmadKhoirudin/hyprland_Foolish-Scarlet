# waybar_desain

![Arch Linux](https://img.shields.io/badge/OS-Arch%20Linux-1793D1?logo=archlinux&logoColor=white)
![Hyprland](https://img.shields.io/badge/WM-Hyprland%20Lua-11111b?logo=hyprland&logoColor=white)
![Shell](https://img.shields.io/badge/Installer-Bash-4EAA25?logo=gnubash&logoColor=white)

Konfigurasi desktop Hyprland yang sedang dipakai, lengkap dengan **Waybar**, **Wofi**,
screenshot, manajemen memori, SSH server, driver NVIDIA, serta tool development
(Node.js, npm, Bun, OpenCode). Semua dikemas dalam satu `setup.sh` yang bisa
dijalankan langsung dari GitHub.

---

## ✨ Fitur

| Bagian | Yang didapat |
|---|---|
| **Waybar** | Panel Catppuccin dengan animasi gradient, dynamic pill media player, modul CPU/RAM, jaringan, audio, jam + popup kalender, power menu |
| **Wofi** | Launcher dengan ikon (`allow_images=true`, `image_size=40`), style rounded, menu WiFi |
| **Screenshot** | Tombol `Print` → pilih area dengan `slurp` → `grim` → masuk clipboard (GTK) |
| **Memori** | `vm.swappiness=100`, earlyoom + notifikasi, browser dibatasi `3G/4G`, JVM `-Xms1G -Xmx3G` |
| **SSH** | `sshd` aktif di port **22** dan **2222** |
| **NVIDIA** | Deteksi GPU otomatis; Kepler/Quadro K600 memakai driver legacy `nvidia-470xx-dkms` dari AUR |
| **Dev tools** | `nodejs`, `npm`, `bun`, `@opencode/cli@2.4.2`, plugin OpenCode |

---

## 📸 Tampilan

| Desktop | Wofi |
|---|---|
| ![Tampilan desktop](hasil.png) | ![Wofi launcher](wofi.png) |

| Kalender | Power Menu |
|---|---|
| ![Popup kalender](date.png) | ![Power menu](power.png) |

---

## 🚀 Instalasi cepat

Uji dulu tanpa mengubah apa pun:

```bash
bash <(curl -s https://raw.githubusercontent.com/AkhmadKhoirudin/waybar_desain/main/setup.sh) --dry-run
```

Lalu install penuh:

```bash
bash <(curl -s https://raw.githubusercontent.com/AkhmadKhoirudin/waybar_desain/main/setup.sh)
```

> `setup.sh` **mandiri**: seluruh konfigurasi sudah ditanam di dalam file
> (base64 payload). Tidak perlu `git clone`, tidak bergantung pada file lain.

---

## ⚙️ Opsi

| Opsi | Fungsi |
|---|---|
| `--dry-run` | Cetak rencana, tanpa menulis apa pun |
| `--user-only` | Hanya pasang dotfiles `~/.config`, tanpa sudo/paket |
| `--no-packages` | Lewati instalasi paket pacman/AUR |
| `--no-system` | Lewati konfigurasi `/etc` |
| `--no-ssh` | Jangan aktifkan sshd |
| `--no-nvidia` | Jangan pasang driver NVIDIA |
| `--no-devtools` | Jangan pasang node/npm/bun/OpenCode |
| `--apps` | Ikut pasang `firefox`, `kitty`, `dolphin` |
| `-h`, `--help` | Tampilkan bantuan |

Variabel lingkungan:

```bash
OPENCODE_VERSION=2.4.2                       # ganti versi OpenCode
NVIDIA_PKGS="nvidia-open nvidia-utils"       # paksa paket driver lain
```

---

## 📁 Struktur repository

```
waybar_desain/
├── hypr/                 hyprland.lua + scripts/ (screenshot, power, OOM, dynamic pill)
├── waybar/               config + style.css
├── wofi/                 config + style.css + menu + menu.css
├── environment.d/        jvm-memory.conf
├── systemd/user/         dunst.service.d/override.conf
├── system/               sysctl.d/99-memory.conf, earlyoom.default,
│                         sshd_config.d/99-hyperland.conf,
│                         modprobe.d/hyperland-nvidia.conf
├── local-bin/            java-lowmem
├── npm/                  npmrc (prefix=~/.npm-global)
├── opencode/             opencode.jsonc, package.json, package-lock.json,
│                         service.json.example
├── docs/                 NVIDIA-STATE.md
├── setup.sh              ← installer utama (payload tertanam)
├── setup.template.sh     template sumber setup.sh
└── make-setup.sh         regenerate setup.sh setelah edit folder mana pun
```

Folder-folder di atas sengaja berada di root agar mudah dibaca di GitHub.

---

## 📦 Yang dipasang installer

| Sumber | Tujuan |
|---|---|
| `hypr/`, `waybar/`, `wofi/`, `environment.d/`, `systemd/user/` | `~/.config/...` |
| `opencode/` | `~/.config/opencode/` |
| `npm/npmrc` | aturan prefix npm |
| `local-bin/java-lowmem` | `~/.local/bin/` |
| `system/sysctl.d/` | `/etc/sysctl.d/99-memory.conf` |
| `system/earlyoom.default` | `/etc/default/earlyoom` |
| `system/sshd_config.d/` | `/etc/ssh/sshd_config.d/99-hyperland.conf` |
| `system/modprobe.d/` | `/etc/modprobe.d/hyperland-nvidia.conf` |

Path `/home/neko` dan `/run/user/1000` otomatis diganti mengikuti pengguna & UID
mesin tujuan. File lama dicadangkan ke
`~/.config/hyperland-setup-backup-<waktu>/` sebelum ditimpa.

---

## 🔐 Catatan keamanan

- **SSH**: port `22` dan `2222` akan terbuka. Tambahkan public key ke
  `~/.ssh/authorized_keys` dan sesuaikan firewall. Pakai `--no-ssh` bila perlu.
- **OpenCode**: `service.json` asli berisi password plaintext, **sengaja tidak
  disimpan di repo**. Installer membuat password acak 32 karakter dengan izin
  `600`. `node_modules/` juga tidak ikut; dibangun ulang dari `package-lock.json`.
- **NVIDIA**: saat backup dibuat hanya `linux-firmware-nvidia` yang ada. Driver
  legacy 470xx perlu DKMS + `linux-headers`, jadi butuh sudo dan beberapa menit.

---

## ✅ Verifikasi setelah install

```bash
nvidia-smi
opencode --version
waybar --version
cat /proc/driver/nvidia/version
sysctl vm.swappiness
```

Kalau modul NVIDIA belum termuat setelah reboot:

```bash
sudo mkinitcpio -P
sudo reboot
```

Untuk mengembalikan konfigurasi lama:

```bash
ls ~/.config/hyperland-setup-backup-*/
```

---

## 🛠 Mengubah konfigurasi

Edit file di folder yang bersangkutan, lalu perbarui payload:

```bash
cd /home/neko/hyperland_disain
./make-setup.sh
bash setup.sh --dry-run
git add . && git commit -m "Update konfigurasi" && git push
```

---

## 📄 Lisensi

Konfigurasi dotfiles — bebas dipakai dan dimodifikasi.
