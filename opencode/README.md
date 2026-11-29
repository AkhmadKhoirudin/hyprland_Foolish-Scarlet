# Konfigurasi OpenCode

File yang disalin dari mesin sumber:

- `opencode.jsonc` — schema config OpenCode
- `package.json` + `package-lock.json` — plugin `@opencode-ai/plugin@1.19.6`
- `.gitignore` — abaikan `node_modules`, dll.
- `service.json.example` — **contoh saja**

## Keamanan

`service.json` asli berisi password plaintext dan **sengaja tidak disimpan di repo**
(karena repo ini publik). `setup.sh` akan membuat `service.json` baru dengan
password acak 32 karakter dan izin `600` bila file itu belum ada.

Kalau Anda ingin memakai password sendiri:

```bash
printf '{"password":"password-anda"}\n' > ~/.config/opencode/service.json
chmod 600 ~/.config/opencode/service.json
```

`node_modules/` juga tidak disimpan (64 MB). `setup.sh` menjalankan
`npm install --prefix ~/.config/opencode` untuk membangunnya kembali dari
`package.json` + `package-lock.json`.
