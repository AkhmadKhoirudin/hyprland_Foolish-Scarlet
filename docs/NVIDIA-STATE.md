# Kondisi driver NVIDIA / GPU

## Status aktual (mesin ini)

- GPU: NVIDIA Corporation GK107GL [Quadro K600] (Kepler, PCI 01:00.0)
- Kernel: Linux 7.3.6-arch1-1 (x86_64)
- Display/WM: Hyprland (Wayland)
- Driver kernel aktif: **nouveau**
- `nvidia-smi`: tidak relevan saat pakai nouveau

## Masalah yang ditemukan

Hyprland login loop/crash pada Quadro K600 saat pakai **nvidia-470xx-dkms 470.256.02**:

- Crash: `Hyprland` SIGSEGV/ABRT saat startup
- Stack: `Render::GL::CHyprOpenGLImpl::initDRMFormats()` -> `CHyprOpenGLImpl()` -> `CCompositor::initManagers()`
- Penyebab: driver 470xx (Kepler legacy) tidak kompatibel dengan jalur GBM/DRM yang dipakai Hyprland/Aquamarine modern.
- Gejala tambahan: `/etc/modprobe.d/hyperland-nvidia.conf` berisi `fbdev=1`, sedangkan 470xx tidak mendukung parameter `fbdev`.

## Solusi yang dipakai

Migrasi ke **nouveau** (lebih cocok untuk Wayland/Hyprland pada Kepler):

```bash
sudo pacman -Rns nvidia-470xx-dkms nvidia-470xx-utils
sudo rm -f /etc/modprobe.d/hyperland-nvidia.conf
sudo pacman -S --needed mesa vulkan-nouveau libva-mesa-driver
sudo mkinitcpio -P
sudo reboot
```

Verifikasi:

```bash
lspci -k -d ::0300
lsmod | grep nouveau
echo $XDG_SESSION_TYPE
```

## Catatan untuk `setup.sh`

- Untuk GPU Kepler/legacy, `setup.sh` sekarang default ke **nouveau/Mesa**, bukan 470xx.
- Untuk memaksa paket NVIDIA tertentu (mis. GPU baru atau uji manual): `NVIDIA_PKGS="nvidia-open nvidia-utils" bash <(curl -s ...)>`.
- Untuk memaksa 470xx pada Kepler (tidak direkomendasikan untuk Hyprland modern): `NVIDIA_PKGS="nvidia-470xx-dkms nvidia-470xx-utils" ...`
