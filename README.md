## Autoscript Premium by NaviVpn

### Supported OS (x86_64)
- Debian 10 (Buster), 11 (Bullseye), 12 (Bookworm), 13 (Trixie)
- Ubuntu 20.04, 22.04, 24.04, 26.04 LTS

VPS baru (fresh install), akses root, dan sebuah domain/subdomain yang A record-nya
sudah mengarah ke IP VPS (proxy Cloudflare dimatikan / awan abu-abu).

### INSTALL SCRIPT
Login sebagai root, lalu jalankan:
```
apt update -y && apt install -y curl ca-certificates
curl -fsSL -o ubu20-deb10-stable.sh https://raw.githubusercontent.com/hayanart/NaviVpn/main/ubu20-deb10-stable.sh
chmod +x ubu20-deb10-stable.sh
./ubu20-deb10-stable.sh
```

Pilihan domain saat install:
1. **Domain sendiri** – masukkan subdomain yang sudah diarahkan ke IP VPS.
2. **Subdomain otomatis** – butuh domain di Cloudflare dan *API Token* dengan izin
   `Zone > DNS > Edit` (dash.cloudflare.com → My Profile → API Tokens → "Edit zone DNS").
   Token disimpan di `/etc/xray/.cloudflare` (hanya root) dan dipakai juga untuk NS record SlowDNS.

### NS SlowDNS
Dengan **domain sendiri**, setelah mengisi domain installer langsung meminta **NS Domain SlowDNS**.
Buat dulu record ini di DNS domain kamu (contoh domain `vpn.domainmu.com`):

| Type | Name | Content |
|---|---|---|
| A | `vpn.domainmu.com` | IP VPS (proxy mati / awan abu-abu) |
| NS | `dns.vpn.domainmu.com` | `vpn.domainmu.com` |

Lalu isi `dns.vpn.domainmu.com`. Dikosongkan = SlowDNS dilewati.
Dengan **subdomain otomatis Cloudflare**, NS `dns.<subdomain>` dibuat otomatis.

Membuat / mengganti NS setelah install: `menu` → **24. NS SLOWDNS (BUAT / GANTI)** (atau ketik `slowdns-ns`).
PubKey tidak berubah saat NS diganti.

Server SlowDNS memakai server ePro Dev Team (wajib untuk HTTP Custom 8.x), dijalankan terkunci
(user sementara, tidak bisa membaca file panel). Satu NS melayani SSH, VMess, VLESS, Trojan (WS/gRPC/TLS)
dan REALITY. Untuk dnstt biasa: `NAVI_SLOWDNS=dnstt ./ubu20-deb10-stable.sh`.

Setelah selesai ketik `menu`. Log install ada di `/root/install-navivpn.log`.

Notifikasi install ke bot Telegram (opsional, token tidak disimpan di repo):
```
NAVI_NOTIF_KEY=<token bot> NAVI_NOTIF_CHATID=<chat id> ./ubu20-deb10-stable.sh
```

### UPDATE MENU
```
menu  ->  Update Script
```

### Port
| Layanan | Port |
|---|---|
| SSH WS / SSL, Xray WS & gRPC, OpenVPN SSL | 443, 222-1000, 2053, 2083, 2087, 2096 (TLS) |
| SSH WS / Xray WS (non-TLS) | 80, 55, 8880, 2052, 2082, 2086, 2092, 2095, 2097, 2098, 2022 |
| OpenSSH | 22, 2222 |
| Dropbear | 109, 143 |
| OpenVPN | TCP 1194, UDP 2200 |
| SlowDNS (SSH + VMess/VLESS/Trojan WS) | UDP 53 / 5300 |
| VLESS REALITY (XTLS Vision) | 443 (dipilah dari SNI, pakai IP VPS) |
| NoobzVPN | 8080 (HTTP), 8443 (TLS) |
| UDP Mini (udpgw) | 7100-7300 (lokal) |

### VLESS REALITY
Setiap akun VLESS otomatis juga bisa dipakai lewat REALITY (link `-reality` muncul saat akun dibuat).
REALITY tidak bisa lewat CDN Cloudflare, jadi linknya memakai IP VPS.

```
reality-setup show                 # PublicKey, ShortId, SNI
reality-setup sni www.apple.com    # ganti SNI (situs harus TLS 1.3 + h2)
```
Atau lewat `menu` -> Vless -> 6.
