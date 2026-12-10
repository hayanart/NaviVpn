#!/bin/bash
# Create <name>.<your-domain> on Cloudflare pointing to this VPS.
# Needs a Cloudflare API Token with permission Zone > DNS > Edit for that domain
# (dash.cloudflare.com > My Profile > API Tokens > Create Token > "Edit zone DNS").
command -v jq >/dev/null 2>&1 || apt-get install -y jq >/dev/null 2>&1
CF_FILE=/etc/xray/.cloudflare
mkdir -p /etc/xray /var/lib/kyt /etc/v2ray
[[ -f $CF_FILE ]] && . "$CF_FILE"

echo ""
if [[ -n "$CF_ZONE" && -n "$CF_TOKEN" ]]; then
    read -rp "Pakai akun Cloudflare tersimpan untuk ${CF_ZONE}? [Y/n]: " use
    [[ "$use" =~ ^[Nn] ]] && { CF_ZONE=""; CF_TOKEN=""; }
fi
if [[ -z "$CF_ZONE" || -z "$CF_TOKEN" ]]; then
    read -rp "Domain induk di Cloudflare (contoh: contoh.web.id): " CF_ZONE
    read -rsp "Cloudflare API Token (Zone DNS Edit): " CF_TOKEN; echo ""
fi
CF_ZONE=$(echo "$CF_ZONE" | tr -d '[:space:]' | tr 'A-Z' 'a-z')
CF_TOKEN=$(echo "$CF_TOKEN" | tr -d '[:space:]')
[[ -n "$CF_ZONE" && -n "$CF_TOKEN" ]] || { echo "Domain induk dan token wajib diisi."; exit 1; }

read -rp "Nama subdomain (kosong = acak), contoh navi : " sub
sub=$(echo "$sub" | tr -d '[:space:]' | tr 'A-Z' 'a-z')
[[ -z "$sub" ]] && sub=$(tr </dev/urandom -dc a-z0-9 | head -c6)
[[ "$sub" =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?$ ]] || { echo "Nama subdomain tidak valid."; exit 1; }
SUB_DOMAIN="${sub}.${CF_ZONE}"

IP=$(curl -4 -fsS --max-time 10 https://ipv4.icanhazip.com 2>/dev/null || curl -4 -fsS --max-time 10 https://ifconfig.me/ip)
[[ -n "$IP" ]] || { echo "IP VPS tidak terdeteksi."; exit 1; }

API=https://api.cloudflare.com/client/v4
cf() { curl -fsS --max-time 30 -H "Authorization: Bearer ${CF_TOKEN}" -H "Content-Type: application/json" "$@"; }

echo "Updating DNS for ${SUB_DOMAIN}..."
ZONE=$(cf "${API}/zones?name=${CF_ZONE}&status=active" | jq -r '.result[0].id // empty')
[[ -n "$ZONE" ]] || { echo "Zone ${CF_ZONE} tidak ditemukan / token salah."; exit 1; }
RECORD=$(cf "${API}/zones/${ZONE}/dns_records?type=A&name=${SUB_DOMAIN}" | jq -r '.result[0].id // empty')
DATA='{"type":"A","name":"'"${SUB_DOMAIN}"'","content":"'"${IP}"'","ttl":120,"proxied":false}'
if [[ -n "$RECORD" ]]; then
    OK=$(cf -X PUT "${API}/zones/${ZONE}/dns_records/${RECORD}" --data "$DATA" | jq -r '.success')
else
    OK=$(cf -X POST "${API}/zones/${ZONE}/dns_records" --data "$DATA" | jq -r '.success')
fi
[[ "$OK" == "true" ]] || { echo "Gagal membuat A record ${SUB_DOMAIN}."; exit 1; }

# saved for SlowDNS (NS record) and later use; readable by root only
umask 077
printf 'CF_ZONE=%q\nCF_TOKEN=%q\n' "$CF_ZONE" "$CF_TOKEN" >"$CF_FILE"
chmod 600 "$CF_FILE"   # an existing file keeps its old mode otherwise
umask 022

echo "$SUB_DOMAIN" >/root/domain
echo "$SUB_DOMAIN" >/root/scdomain
echo "$SUB_DOMAIN" >/etc/xray/domain
echo "$SUB_DOMAIN" >/etc/v2ray/domain
echo "$SUB_DOMAIN" >/etc/xray/scdomain
echo "IP=$SUB_DOMAIN" >/var/lib/kyt/ipvps.conf
echo "Domain ${SUB_DOMAIN} -> ${IP} OK"
sleep 1
