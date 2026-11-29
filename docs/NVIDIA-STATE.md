# Kondisi driver NVIDIA saat backup dibuat

- GPU: NVIDIA Corporation GK107GL [Quadro K600] (Kepler, PCI 01:00.0)
- Kernel: Linux 7.3.6-arch1-1 (x86_64)
- Paket terpasang saat ini: **linux-firmware-nvidia** saja
- `nvidia-smi`: **tidak ada**; modul `nvidia` belum pernah dimuat (`/proc/driver/nvidia/version` tidak ada)
- Driversiplay/manajer: Hyprland (Wayland), mesin Arch Linux

## Catatan penting

Quadro K600 adalah GPU **Kepler** dan tidak lagi didukung cabang driver NVIDIA
terbaru. Di Arch Linux, driver yang benar adalah cabang legacy:

- `nvidia-470xx-dkms`
- `nvidia-470xx-utils`
- `linux-headers` (wajib untuk membangun modul DKMS)

Keduanya ada di AUR, jadi `setup.sh` membutuhkan `yay`/`paru` untuk memasangnya.
Untuk GPU NVIDIA generasi baru (Turing ke atas), installer memakai paket
`nvidia` + `nvidia-utils` dari repo resmi.

Verifikasi setelah instalasi:

```bash
nvidia-smi
lsmod | grep nvidia
cat /proc/driver/nvidia/version
```

Jika gagal setelah kernel berubah, jalankan `sudo mkinitcpio -P` dan reboot.
Untuk memaksa paket lain: `NVIDIA_PKGS="nvidia-open nvidia-utils" bash <(curl -s ...)`.
