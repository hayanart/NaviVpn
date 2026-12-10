#!/bin/bash
# =====================================================================
#  Autoscript Premium by NaviVpn - installer
#  Supported: Debian 10, 11, 12, 13 / Ubuntu 20.04, 22.04, 24.04, 26.04
#  Architecture: x86_64 (amd64)
# =====================================================================
Green="\e[92;1m"
RED="\033[31m"
YELLOW="\033[33m"
BLUE="\033[36m"
FONT="\033[0m"
REDBG="\033[41;37m"
OK="${Green}--->${FONT}"
ERROR="${RED}[ERROR]${FONT}"
GRAY="\e[1;30m"
NC='\e[0m'
red='\e[1;31m'
green='\e[0;32m'

REPO="${NAVI_REPO:-https://raw.githubusercontent.com/hayanart/NaviVpn/main/}"
export NAVI_REPO="$REPO"
LOG="/root/install-navivpn.log"
WORKDIR="/root/.premium-install"
FAILED_STEPS=()

export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_MODE=a
export NEEDRESTART_SUSPEND=1
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

# Install notification (optional, off by default). The token must never be in this public file:
#   NAVI_NOTIF_KEY=<bot token> NAVI_NOTIF_CHATID=<chat id> bash ubu20-deb10-stable.sh
NOTIF_CHATID="${NAVI_NOTIF_CHATID:-}"
NOTIF_KEY="${NAVI_NOTIF_KEY:-}"

# ---------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------
print_ok() { echo -e "${OK} ${BLUE} $1 ${FONT}"; }
print_warn() { echo -e "${YELLOW}[WARN]${FONT} $1"; }
print_error() { echo -e "${ERROR} ${REDBG} $1 ${FONT}"; }
print_install() {
    echo -e "${green} =============================== ${FONT}"
    echo -e "${YELLOW} # $1 ${FONT}"
    echo -e "${green} =============================== ${FONT}"
    sleep 1
}
print_success() {
    echo -e "${green} =============================== ${FONT}"
    echo -e "${Green} # $1 berhasil dipasang"
    echo -e "${green} =============================== ${FONT}"
    sleep 1
}
secs_to_human() {
    echo "Installation time : $((${1} / 3600)) hours $(((${1} / 60) % 60)) minute's $((${1} % 60)) seconds"
}
# Run one install step; a failing step is reported at the end instead of
# silently breaking the rest of the install.
step() {
    local name="$1"; shift
    if ! "$@"; then
        FAILED_STEPS+=("$name")
        print_error "$name gagal (lihat $LOG)"
    fi
    cd /root || true
}
# Download URL to FILE; never leaves an empty/partial file behind.
fetch() {
    local url="$1" out="$2" tmp
    tmp="$(mktemp)"
    if curl -fsSL --retry 3 --connect-timeout 15 --max-time 300 "$url" -o "$tmp" && [[ -s "$tmp" ]]; then
        mkdir -p "$(dirname "$out")"
        cat "$tmp" >"$out"
        rm -f "$tmp"
        return 0
    fi
    rm -f "$tmp"
    print_error "Download gagal: $url"
    return 1
}
svc() { systemctl "$@" >/dev/null 2>&1; }

# ---------------------------------------------------------------------
# OS detection
# ---------------------------------------------------------------------
OS_ID="$(. /etc/os-release && echo "${ID}")"
OS_VER="$(. /etc/os-release && echo "${VERSION_ID}")"
OS_NAME="$(. /etc/os-release && echo "${PRETTY_NAME}")"

os_supported() {
    case "${OS_ID}:${OS_VER}" in
        debian:10|debian:11|debian:12|debian:13) return 0 ;;
        ubuntu:20.04|ubuntu:22.04|ubuntu:24.04|ubuntu:26.04) return 0 ;;
    esac
    return 1
}

apt_busy() { pgrep -x 'apt|apt-get|dpkg' >/dev/null 2>&1 || pgrep -f '/usr/bin/unattended-upgrade( |$)' >/dev/null 2>&1; }
apt_wait() {
    local n=0
    while apt_busy && ((n < 120)); do
        ((n == 0)) && echo "Menunggu proses apt lain selesai..."
        sleep 5; n=$((n + 1))
    done
}
APT_OPTS=(-y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold)
apt_update() { apt_wait; apt-get update -y; }
pkg_available() {
    local cand
    cand="$(apt-cache policy "$1" 2>/dev/null | awk '/Candidate:/ {print $2; exit}')"
    [[ -n "$cand" && "$cand" != "(none)" ]]
}
# Install the packages that exist on this release; missing ones are skipped
# (package names differ between Debian 10 and Ubuntu 26.04).
apt_install() {
    local p ok=()
    for p in "$@"; do
        if pkg_available "$p"; then ok+=("$p"); else print_warn "Paket $p tidak tersedia di ${OS_NAME}, dilewati"; fi
    done
    ((${#ok[@]})) || return 0
    apt_wait
    if ! apt-get install "${APT_OPTS[@]}" "${ok[@]}"; then
        local rc=0
        for p in "${ok[@]}"; do
            apt_wait
            apt-get install "${APT_OPTS[@]}" "$p" || { print_warn "Gagal memasang $p"; rc=1; }
        done
        return $rc
    fi
}

get_public_ip() {
    local ip u
    for u in https://ipv4.icanhazip.com https://api.ipify.org https://ifconfig.me/ip https://ipinfo.io/ip; do
        ip="$(curl -4 -fsS --max-time 10 "$u" 2>/dev/null | tr -d '[:space:]')"
        [[ "$ip" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] && { echo "$ip"; return 0; }
    done
    return 1
}
default_iface() { ip -4 route show default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1); exit}}'; }

# ---------------------------------------------------------------------
# Pre-checks
# ---------------------------------------------------------------------
clear
if [ "${EUID}" -ne 0 ]; then
    echo "You need to run this script as root"
    exit 1
fi
if [ "$(systemd-detect-virt 2>/dev/null)" == "openvz" ]; then
    echo "OpenVZ is not supported"
    exit 1
fi
command -v curl >/dev/null 2>&1 || { apt-get update -y >/dev/null 2>&1; apt-get install -y curl ca-certificates >/dev/null 2>&1; }

export IP="$(get_public_ip)"

echo -e "${YELLOW}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo -e "  Developer » NaviVpn${YELLOW}(${NC}${green} Stable Edition ${NC}${YELLOW})${NC}"
echo -e "  » This Will Quick Setup VPN Server On Your Server"
echo -e "  Pembuat : ${green}NaviVpn ${NC}"
echo -e "  Creat NaviVpn${YELLOW}(${NC} 2026 ${YELLOW})${NC}"
echo -e "${YELLOW}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""

if [[ "$(uname -m)" == "x86_64" ]]; then
    echo -e "${OK} Your Architecture Is Supported ( ${green}$(uname -m)${NC} )"
else
    echo -e "${ERROR} Your Architecture Is Not Supported ( ${YELLOW}$(uname -m)${NC} )"
    exit 1
fi

if os_supported; then
    echo -e "${OK} Your OS Is Supported ( ${green}${OS_NAME}${NC} )"
else
    echo -e "${ERROR} Your OS Is Not Supported ( ${YELLOW}${OS_NAME}${NC} )"
    echo -e "  Didukung: Debian 10/11/12/13, Ubuntu 20.04/22.04/24.04/26.04"
    if [[ "${FORCE_OS:-0}" != "1" ]]; then
        echo -e "  (Paksa install dengan: FORCE_OS=1 ./ubu20-deb10-stable.sh)"
        exit 1
    fi
fi

if [[ -z "$IP" ]]; then
    echo -e "${ERROR} IP Address ( ${YELLOW}Not Detected${NC} )"
else
    echo -e "${OK} IP Address ( ${green}$IP${NC} )"
fi
echo ""
read -r -p "$(echo -e "Press ${GRAY}[ ${NC}${green}Enter${NC} ${GRAY}]${NC} For Starting Installation") "
echo ""

# From here on everything is also written to the log file.
exec > >(tee -a "$LOG") 2>&1
start=$(date +%s)
mkdir -p "$WORKDIR"
cd /root || exit 1

# ---------------------------------------------------------------------
# Steps
# ---------------------------------------------------------------------

# Debian 10 moved to archive.debian.org: the default mirrors return 404.
fix_apt_sources() {
    if [[ "$OS_ID" == "debian" && "$OS_VER" == "10" ]]; then
        print_install "Memperbaiki repository Debian 10 (archive.debian.org)"
        [[ -f /etc/apt/sources.list.premium-bak ]] || cp -a /etc/apt/sources.list /etc/apt/sources.list.premium-bak 2>/dev/null
        cat >/etc/apt/sources.list <<'EOF'
deb http://archive.debian.org/debian buster main contrib non-free
deb http://archive.debian.org/debian buster-updates main contrib non-free
deb http://archive.debian.org/debian-security buster/updates main contrib non-free
EOF
        for f in /etc/apt/sources.list.d/*.list; do
            [[ -f "$f" ]] && grep -q 'buster' "$f" && mv "$f" "$f.disabled"
        done
        echo 'Acquire::Check-Valid-Until "false";' >/etc/apt/apt.conf.d/99premium-archive
    fi
    # Old installs of this script added a HAProxy 1.8 repository that no longer works.
    rm -f /etc/apt/sources.list.d/haproxy.list
    if [[ "$OS_ID" == "ubuntu" ]]; then
        apt_wait
        apt-get install "${APT_OPTS[@]}" software-properties-common >/dev/null 2>&1 || true
        add-apt-repository -y universe >/dev/null 2>&1 || true
    fi
    apt_update
}

make_folder_xray() {
    print_install "Membuat direktori xray"
    mkdir -p /etc/xray /etc/bot /etc/vmess /etc/vless /etc/trojan /etc/shadowsocks /etc/ssh \
        /var/log/xray /var/www/html /var/lib/kyt /etc/user-create /etc/funny \
        /etc/kyt/limit/vmess/ip /etc/kyt/limit/vless/ip /etc/kyt/limit/trojan/ip /etc/kyt/limit/ssh/ip \
        /etc/limit/vmess /etc/limit/vless /etc/limit/trojan /etc/limit/ssh
    echo "$IP" >/etc/xray/ipvps
    touch /etc/xray/domain /var/log/xray/access.log /var/log/xray/error.log
    chown -R www-data:www-data /var/log/xray 2>/dev/null || true
    # a re-run of the installer must not wipe existing customer accounts / bot settings
    for db in /etc/vmess/.vmess.db /etc/vless/.vless.db /etc/trojan/.trojan.db /etc/shadowsocks/.shadowsocks.db /etc/ssh/.ssh.db; do
        [[ -s "$db" ]] || echo "& plughin Account" >"$db"
    done
    touch /etc/bot/.bot.db
    chmod 600 /etc/bot/.bot.db   # holds the owner's bot token
    [[ -s /etc/user-create/user.log ]] || echo "echo -e 'Vps Config User Account'" >/etc/user-create/user.log
    chmod 700 /etc/user-create; chmod 600 /etc/user-create/user.log  # holds passwords/UUIDs
}

first_setup() {
    print_install "Setup sistem"
    timedatectl set-timezone Asia/Jakarta 2>/dev/null || ln -fs /usr/share/zoneinfo/Asia/Jakarta /etc/localtime
    echo iptables-persistent iptables-persistent/autosave_v4 boolean true | debconf-set-selections
    echo iptables-persistent iptables-persistent/autosave_v6 boolean true | debconf-set-selections
    print_success "Setup sistem"
}

base_package() {
    print_install "Menginstall Packet Yang Dibutuhkan"
    apt_wait
    apt-get remove --purge -y exim4 ufw firewalld apache2 >/dev/null 2>&1 || true
    apt_wait
    apt-get upgrade "${APT_OPTS[@]}" || print_warn "apt upgrade tidak selesai, lanjut"
    apt_install \
        curl wget ca-certificates gnupg lsb-release apt-transport-https debconf-utils \
        zip unzip p7zip-full 7zip tar xz-utils bzip2 jq bc pwgen openssl socat netcat-openbsd \
        cron bash-completion sudo lsof psmisc net-tools dnsutils bind9-dnsutils iproute2 uuid-runtime \
        iptables iptables-persistent netfilter-persistent \
        screen git make build-essential zlib1g-dev htop vnstat chrony rsyslog dos2unix at bsdextrautils bsdmainutils \
        python3 python3-pip speedtest-cli ruby lolcat figlet \
        msmtp-mta bsd-mailx rclone libsqlite3-dev
    command -v lolcat >/dev/null 2>&1 || gem install lolcat >/dev/null 2>&1 || true
    svc enable --now chrony || svc enable --now chronyd || true
    svc enable --now rsyslog || true
    svc enable --now cron || true
    svc enable --now atd || true
    print_success "Packet Yang Dibutuhkan"
}

haproxy_version() { haproxy -v 2>/dev/null | head -1 | grep -oE '[0-9]+\.[0-9]+' | head -1; }
version_lt() { [[ "$1" != "$2" && "$(printf '%s\n%s\n' "$1" "$2" | sort -V | head -1)" == "$1" ]]; }

nginx_haproxy_install() {
    print_install "Setup nginx & haproxy untuk ${OS_NAME}"
    # Packages must not start their default configs here: nginx's default site
    # listens on [::]:80 and fails on VPSes without IPv6, which leaves dpkg broken.
    local prc=/usr/sbin/policy-rc.d rc=0
    [[ -e $prc ]] && mv -f "$prc" "$prc.premium-bak"
    printf '#!/bin/sh\nexit 101\n' >"$prc"
    chmod 755 "$prc"
    rm -f /etc/nginx/sites-enabled/default
    apt_install nginx haproxy || rc=1
    rm -f /etc/nginx/sites-enabled/default
    apt_wait
    dpkg --configure -a || rc=1
    rm -f "$prc"
    [[ -e $prc.premium-bak ]] && mv -f "$prc.premium-bak" "$prc"
    command -v nginx >/dev/null 2>&1 && command -v haproxy >/dev/null 2>&1 || return 1
    svc stop nginx; svc stop haproxy
    print_ok "HAProxy $(haproxy_version), $(nginx -v 2>&1 | cut -d/ -f2)"
    print_success "nginx & haproxy"
}

# ---------------------------------------------------------------------
# Domain
# ---------------------------------------------------------------------
save_domain() {
    local d="$1"
    echo "$d" >/etc/xray/domain
    echo "$d" >/root/domain
    echo "$d" >/etc/xray/scdomain
    mkdir -p /etc/v2ray /var/lib/kyt
    echo "$d" >/etc/v2ray/domain
    echo "IP=$d" >/var/lib/kyt/ipvps.conf
}
check_domain_ip() {
    local d="$1" res
    res="$(getent ahostsv4 "$d" 2>/dev/null | awk '{print $1; exit}')"
    if [[ -z "$res" ]]; then
        print_warn "Domain $d belum bisa di-resolve. SSL akan gagal kalau A record belum mengarah ke $IP."
    elif [[ "$res" != "$IP" ]]; then
        print_warn "Domain $d mengarah ke $res, bukan ke IP VPS ini ($IP). Matikan proxy Cloudflare (awan oranye) dan cek A record."
    else
        print_ok "Domain $d sudah mengarah ke $IP"
    fi
}
# SlowDNS NS domain: asked right after the domain (own domain only; with the Cloudflare
# option the record dns.<domain> is created automatically). Used later by ssh_slow.
NS_ASKED=0
NS_INPUT=""
ask_ns() {
    local d="$1" ns
    while true; do
        echo ""
        echo -e "   \e[1;32mNS Domain SlowDNS\e[0m"
        echo -e "   Buat dulu record NS di DNS domain kamu, contoh:"
        echo -e "      \e[1;33mdns.${d}\e[0m   NS   \e[1;33m${d}\e[0m"
        echo -e "   (A record ${d} harus mengarah ke IP VPS ini, proxy Cloudflare mati)"
        echo -e "\033[1;96m___________________________________________\033[0m"
        read -r -p "   Masukan NS Domain (kosong = lewati SlowDNS): " ns
        ns="$(echo "$ns" | tr -d '[:space:]' | tr 'A-Z' 'a-z')"
        if [[ -z "$ns" || "$ns" =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$ ]]; then
            NS_ASKED=1
            NS_INPUT="$ns"
            [[ -n "$ns" ]] && print_ok "NS SlowDNS: $ns" || print_warn "SlowDNS dilewati (bisa dibuat nanti: menu -> 24 NS SlowDNS)"
            return 0
        fi
        print_error "NS domain tidak valid: '$ns'"
        sleep 1
    done
}
pasang_domain() {
    local host host1
    while true; do
        clear
        echo -e "   .----------------------------------."
        echo -e "   |\e[1;32mPlease Select a Domain Type Below \e[0m|"
        echo -e "   '----------------------------------'"
        echo -e "     \e[1;32m1)\e[0m Menggunakan Domain Sendiri"
        echo -e "     \e[1;32m2)\e[0m Buat Subdomain Otomatis (Cloudflare API Token)"
        echo -e "   ------------------------------------"
        read -r -p "   Please select numbers 1-2 : " host
        echo ""
        if [[ "$host" == "2" ]]; then
            if fetch "${REPO}files/cf.sh" "$WORKDIR/cf.sh" && bash "$WORKDIR/cf.sh"; then
                host1="$(cat /etc/xray/domain 2>/dev/null)"
                [[ -n "$host1" ]] && break
            fi
            print_error "Subdomain otomatis gagal, silakan pilih lagi."
            sleep 2
            continue
        fi
        echo -e "   \e[1;32mPlease Enter Your Subdomain $NC"
        echo -e "\033[1;96m___________________________________________\033[0m"
        read -r -p "   Masukan Domain: " host1
        host1="$(echo "$host1" | tr -d '[:space:]' | tr 'A-Z' 'a-z')"
        if [[ "$host1" =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$ ]]; then
            save_domain "$host1"
            break
        fi
        print_error "Domain tidak valid: '$host1'"
        sleep 2
    done
    domain="$(cat /etc/xray/domain)"
    check_domain_ip "$domain"
    [[ "$host" == "2" ]] || ask_ns "$domain"
    sleep 2
}

# ---------------------------------------------------------------------
# SSL (acme.sh, renews itself through the cron job acme.sh installs)
# ---------------------------------------------------------------------
write_cert_reload() {
    cat >/usr/local/sbin/navivpn-cert-reload <<'EOF'
#!/bin/bash
# Rebuild the HAProxy certificate bundle and reload the services using it.
cat /etc/xray/xray.crt /etc/xray/xray.key >/etc/haproxy/hap.pem
chmod 600 /etc/haproxy/hap.pem
chgrp www-data /etc/xray/xray.key 2>/dev/null && chmod 640 /etc/xray/xray.key
for s in haproxy nginx noobzvpns; do
    systemctl is-enabled --quiet "$s" 2>/dev/null && systemctl restart "$s"
done
exit 0
EOF
    chmod 755 /usr/local/sbin/navivpn-cert-reload
}
self_signed_cert() {
    print_warn "Memakai sertifikat self-signed sementara. Setelah domain benar, jalankan menu 'fixcert'."
    openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -subj "/CN=${domain}" \
        -keyout /etc/xray/xray.key -out /etc/xray/xray.crt >/dev/null 2>&1
}
pasang_ssl() {
    print_install "Memasang SSL Pada Domain"
    domain="$(cat /etc/xray/domain)"
    mkdir -p /etc/haproxy
    write_cert_reload
    svc stop nginx; svc stop haproxy; svc stop apache2
    local acme=/root/.acme.sh/acme.sh ok=0
    if [[ ! -x "$acme" ]]; then
        fetch https://raw.githubusercontent.com/acmesh-official/acme.sh/master/acme.sh "$WORKDIR/acme.sh" &&
            (cd "$WORKDIR" && bash acme.sh --install --home /root/.acme.sh --no-profile >/dev/null 2>&1)
    fi
    if [[ -x "$acme" ]]; then
        "$acme" --set-default-ca --server letsencrypt >/dev/null 2>&1
        "$acme" --upgrade --auto-upgrade >/dev/null 2>&1
        if "$acme" --issue -d "$domain" --standalone -k ec-384 --server letsencrypt \
                --pre-hook "systemctl stop haproxy nginx" \
                --post-hook "systemctl start nginx haproxy"; then
            ok=1
        elif [[ -s "/root/.acme.sh/${domain}_ecc/fullchain.cer" ]]; then
            ok=1   # already issued earlier and still valid
        fi
        if ((ok)); then
            "$acme" --installcert -d "$domain" --ecc \
                --fullchain-file /etc/xray/xray.crt --key-file /etc/xray/xray.key \
                --reloadcmd "/usr/local/sbin/navivpn-cert-reload" || ok=0
        fi
    fi
    if ((ok == 0)) || [[ ! -s /etc/xray/xray.crt ]]; then
        print_error "Let's Encrypt gagal untuk $domain (cek A record dan port 80)."
        self_signed_cert
        FAILED_STEPS+=("SSL Let's Encrypt (sementara self-signed)")
    fi
    chgrp www-data /etc/xray/xray.key 2>/dev/null; chmod 640 /etc/xray/xray.key
    cat /etc/xray/xray.crt /etc/xray/xray.key >/etc/haproxy/hap.pem
    chmod 600 /etc/haproxy/hap.pem
    print_success "SSL Certificate"
}

# ---------------------------------------------------------------------
# Xray + nginx + haproxy configuration
# ---------------------------------------------------------------------
install_xray() {
    print_install "Core Xray Latest Version"
    local inst="$WORKDIR/xray-install.sh"
    fetch https://github.com/XTLS/Xray-install/raw/main/install-release.sh "$inst" || return 1
    bash "$inst" install || return 1
    chown -R www-data:www-data /var/log/xray 2>/dev/null
    [[ -x /usr/local/bin/xray ]] || return 1

    # re-run on an installed VPS: keep the existing config (customer accounts) when it is valid
    local cfg=/etc/xray/config.json
    if [[ -s $cfg ]] && grep -qE '^(###|#&|#!|#!#) ' "$cfg"; then
        cp -a "$cfg" "$cfg.premium-bak-$(date +%Y%m%d%H%M%S)"
        if /usr/local/bin/xray run -test -config "$cfg" >/dev/null 2>&1; then
            print_ok "Config Xray lama (berisi akun) dipertahankan"
        else
            print_warn "Config Xray lama tidak valid, diganti baru (salinan: $cfg.premium-bak-*)"
            rm -f "$cfg"
        fi
    else
        rm -f "$cfg"
    fi
    if [[ ! -s $cfg ]]; then
        fetch "${REPO}config/config.json" "$cfg" || return 1
        # every VPS gets its own default client id
        sed -i "s/XRAY_DEFAULT_UUID/$(cat /proc/sys/kernel/random/uuid)/g" "$cfg"
    fi
    fetch "${REPO}files/runn.service" /etc/systemd/system/runn.service
    chmod 644 /etc/systemd/system/runn.service

    curl -fsS --max-time 10 ipinfo.io/city >/etc/xray/city 2>/dev/null
    curl -fsS --max-time 10 ipinfo.io/org 2>/dev/null | cut -d " " -f 2-10 >/etc/xray/isp

    rm -rf /etc/systemd/system/xray.service.d /etc/systemd/system/xray@.service.d
    cat >/etc/systemd/system/xray.service <<'EOF'
[Unit]
Description=Xray Service
Documentation=https://github.com/XTLS/Xray-core
After=network.target nss-lookup.target

[Service]
User=www-data
CapabilityBoundingSet=CAP_NET_ADMIN CAP_NET_BIND_SERVICE
AmbientCapabilities=CAP_NET_ADMIN CAP_NET_BIND_SERVICE
NoNewPrivileges=true
RuntimeDirectory=xray
RuntimeDirectoryPreserve=yes
ExecStart=/usr/local/bin/xray run -config /etc/xray/config.json
Restart=on-failure
RestartPreventExitStatus=23
LimitNPROC=10000
LimitNOFILE=1000000

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
    if ! /usr/local/bin/xray run -test -config /etc/xray/config.json >/dev/null 2>&1; then
        print_error "Config Xray tidak valid"
        return 1
    fi
    print_success "Core Xray $(/usr/local/bin/xray version 2>/dev/null | awk 'NR==1{print $2}')"
}

configure_web() {
    print_install "Memasang Konfigurasi Packet"
    domain="$(cat /etc/xray/domain)"
    fetch "${REPO}config/haproxy.cfg" /etc/haproxy/haproxy.cfg || return 1
    fetch "${REPO}config/xray.conf" /etc/nginx/conf.d/xray.conf || return 1
    fetch "${REPO}config/nginx.conf" /etc/nginx/nginx.conf || return 1
    fetch "${REPO}config/ws_proxy.conf" /etc/nginx/snippets/ws_proxy.conf || return 1
    sed -i "s/xxx/${domain}/g" /etc/haproxy/haproxy.cfg /etc/nginx/conf.d/xray.conf
    # HAProxy 1.8 (Debian 10) does not know TLS 1.3 ciphersuites
    local hv; hv="$(haproxy_version)"
    if [[ -n "$hv" ]] && version_lt "$hv" "1.9"; then
        sed -i '/ssl-default-bind-ciphersuites/d' /etc/haproxy/haproxy.cfg
    fi
    # SNI list for Xray REALITY routing (reality-setup keeps it up to date)
    [[ -s /etc/haproxy/reality.sni ]] || echo "www.microsoft.com" >/etc/haproxy/reality.sni
    local rc=0
    nginx -t || { print_error "Config nginx tidak valid"; rc=1; }
    haproxy -c -f /etc/haproxy/haproxy.cfg || { print_error "Config haproxy tidak valid"; rc=1; }
    print_success "Konfigurasi Packet"
    return $rc
}

# ---------------------------------------------------------------------
# SSH / Dropbear
# ---------------------------------------------------------------------
ssh_setup() {
    print_install "Memasang Password SSH"
    fetch "${REPO}files/password" /etc/pam.d/common-password && chmod 644 /etc/pam.d/common-password

    cat >/etc/systemd/system/rc-local.service <<'EOF'
[Unit]
Description=/etc/rc.local
ConditionPathExists=/etc/rc.local
After=network-online.target netfilter-persistent.service

[Service]
Type=forking
ExecStart=/etc/rc.local start
TimeoutSec=0
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF
    grep -qx '/bin/false' /etc/shells || echo "/bin/false" >>/etc/shells
    grep -qx '/usr/sbin/nologin' /etc/shells || echo "/usr/sbin/nologin" >>/etc/shells
    ln -fs /usr/share/zoneinfo/Asia/Jakarta /etc/localtime
    print_success "Password SSH"
}

ins_SSHD() {
    print_install "Memasang SSHD"
    [[ -f /etc/ssh/sshd_config.premium-bak ]] || cp -a /etc/ssh/sshd_config /etc/ssh/sshd_config.premium-bak
    fetch "${REPO}files/sshd" "$WORKDIR/sshd_config" || return 1
    mkdir -p /run/sshd   # "sshd -t" fails without the privilege separation dir
    if sshd -t -f "$WORKDIR/sshd_config" 2>/dev/null || /usr/sbin/sshd -t -f "$WORKDIR/sshd_config"; then
        install -m 644 "$WORKDIR/sshd_config" /etc/ssh/sshd_config
    else
        print_error "sshd_config baru ditolak sshd, config lama dipertahankan"
        return 1
    fi
    # Ubuntu 22.10+ starts sshd from ssh.socket, which only listens on port 22
    if systemctl is-enabled --quiet ssh.socket 2>/dev/null || systemctl is-active --quiet ssh.socket 2>/dev/null; then
        svc disable --now ssh.socket
        svc enable ssh.service
    fi
    systemctl restart ssh 2>/dev/null || systemctl restart sshd
    print_success "SSHD"
}

# 2026.95: Terrapin/CVE fixes; sha256 of the tarball whose GPG signature (Matt Johnston) was verified
DROPBEAR_VERSION="2026.95"
DROPBEAR_SHA256="931b8ed5e8f5493951af656bf0e52164e7cc49a073f8942fabb580472680ad36"
build_dropbear() {
    local src="/usr/local/src"
    mkdir -p "$src" && cd "$src" || return 1
    rm -rf "dropbear-${DROPBEAR_VERSION}"
    fetch "https://matt.ucc.asn.au/dropbear/releases/dropbear-${DROPBEAR_VERSION}.tar.bz2" "dropbear-${DROPBEAR_VERSION}.tar.bz2" ||
        fetch "https://dropbear.nl/mirror/releases/dropbear-${DROPBEAR_VERSION}.tar.bz2" "dropbear-${DROPBEAR_VERSION}.tar.bz2" || return 1
    echo "${DROPBEAR_SHA256}  dropbear-${DROPBEAR_VERSION}.tar.bz2" | sha256sum -c --quiet || return 1
    tar xjf "dropbear-${DROPBEAR_VERSION}.tar.bz2" && cd "dropbear-${DROPBEAR_VERSION}" || return 1
    # every customer behind HAProxy/ePro/SlowDNS comes from 127.0.0.1
    # legacy algorithms stay on for old injector apps (ssh-rsa, dh-group14-sha1, CBC, hmac-sha1)
    printf '%s\n' '#define MAX_UNAUTH_PER_IP 64' '#define MAX_UNAUTH_CLIENTS 128' \
        '#define DROPBEAR_RSA_SHA1 1' '#define DROPBEAR_DH_GROUP14_SHA1 1' '#define DROPBEAR_SHA1_HMAC 1' \
        '#define DROPBEAR_SHA1_96_HMAC 1' '#define DROPBEAR_ENABLE_CBC_MODE 1' >localoptions.h
    CFLAGS="-O2 -std=gnu11" ./configure --prefix=/usr --sysconfdir=/etc/dropbear >/dev/null 2>&1 &&
        make -j"$(nproc)" >/dev/null 2>&1 || return 1
    svc stop dropbear
    dpkg-query -W -f='${Status}' dropbear-bin 2>/dev/null | grep -q 'ok installed' && dpkg -r --force-depends dropbear dropbear-bin >/dev/null 2>&1
    make install >/dev/null 2>&1 || return 1
    cd /root && rm -rf "$src/dropbear-${DROPBEAR_VERSION}" "$src/dropbear-${DROPBEAR_VERSION}.tar.bz2"
}
ins_dropbear() {
    print_install "Menginstall Dropbear"
    fetch "${REPO}files/issue.net" /etc/kyt.txt
    if ! build_dropbear; then
        print_warn "Build Dropbear ${DROPBEAR_VERSION} gagal, memakai Dropbear dari repository OS"
        apt_install dropbear-bin || apt_install dropbear || return 1
    fi
    svc disable --now dropbear.socket
    mkdir -p /etc/dropbear
    [[ -f /etc/dropbear/dropbear_rsa_host_key ]] || dropbearkey -t rsa -f /etc/dropbear/dropbear_rsa_host_key >/dev/null 2>&1
    cat >/etc/systemd/system/dropbear.service <<'EOF'
[Unit]
Description=Dropbear SSH Server (ports 109, 143)
After=network.target

[Service]
Type=simple
ExecStart=/usr/sbin/dropbear -F -R -p 109 -p 143 -b /etc/kyt.txt -W 65536
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
    svc enable dropbear
    systemctl restart dropbear
    print_success "Dropbear $(/usr/sbin/dropbear -V 2>&1 | grep -oE '[0-9]{4}\.[0-9]+' | head -1)"
}

ins_vnstat() {
    print_install "Menginstall Vnstat"
    apt_install vnstat || return 1
    local NET; NET="$(default_iface)"
    if [[ -n "$NET" ]]; then
        sed -i "s/^Interface .*/Interface \"$NET\"/" /etc/vnstat.conf 2>/dev/null
        vnstat --add -i "$NET" >/dev/null 2>&1 || vnstat -u -i "$NET" >/dev/null 2>&1 || true
    fi
    chown -R vnstat:vnstat /var/lib/vnstat 2>/dev/null
    svc enable vnstat
    systemctl restart vnstat
    print_success "Vnstat"
}

# ---------------------------------------------------------------------
# Other services
# ---------------------------------------------------------------------
udp_mini() {
    print_install "Memasang Service Limit IP & Quota"
    fetch "${REPO}config/fv-tunnel" "$WORKDIR/fv-tunnel" && bash "$WORKDIR/fv-tunnel"
    mkdir -p /usr/local/kyt/
    fetch "${REPO}files/udp-mini" /usr/local/kyt/udp-mini && chmod +x /usr/local/kyt/udp-mini
    local i
    for i in 1 2 3; do
        fetch "${REPO}files/udp-mini-${i}.service" "/etc/systemd/system/udp-mini-${i}.service"
    done
    systemctl daemon-reload
    for i in 1 2 3; do
        svc enable "udp-mini-${i}"
        systemctl restart "udp-mini-${i}"
    done
    print_success "Limit IP Service"
}

ssh_slow() {
    print_install "Memasang modul SlowDNS Server"
    fetch "${REPO}files/nameserver" "$WORKDIR/nameserver" || return 1
    if [[ "$NS_ASKED" == "1" ]]; then
        NS_PRESET="$NS_INPUT" bash "$WORKDIR/nameserver"
    else
        bash "$WORKDIR/nameserver"
    fi
    print_success "SlowDNS"
}

ins_openvpn() {
    print_install "Menginstall OpenVPN"
    fetch "${REPO}files/openvpn" "$WORKDIR/openvpn" || return 1
    bash "$WORKDIR/openvpn" || return 1
    print_success "OpenVPN"
}

ins_backup() {
    print_install "Memasang Backup Server"
    apt_install rclone
    mkdir -p /root/.config/rclone
    # Each VPS owner connects their own Google Drive: rclone config reconnect dr:
    if [[ ! -s /root/.config/rclone/rclone.conf ]]; then
        fetch "${REPO}config/rclone.conf" /root/.config/rclone/rclone.conf
    fi
    chmod 600 /root/.config/rclone/rclone.conf 2>/dev/null
    if ! command -v wondershaper >/dev/null 2>&1; then
        rm -rf "$WORKDIR/wondershaper"
        git clone -q --depth 1 https://github.com/magnific0/wondershaper.git "$WORKDIR/wondershaper" &&
            (cd "$WORKDIR/wondershaper" && make install >/dev/null 2>&1)
        rm -rf "$WORKDIR/wondershaper"
    fi
    echo >/home/limit
    fetch "${REPO}files/ipserver" /etc/ipserver && bash /etc/ipserver
    print_success "Backup Server"
}

ins_swab() {
    print_install "Memasang Swap 1 G"
    if ! swapon --show 2>/dev/null | grep -q . && [[ ! -f /swapfile ]]; then
        fallocate -l 1G /swapfile 2>/dev/null || dd if=/dev/zero of=/swapfile bs=1M count=1024 status=none
        chmod 600 /swapfile
        mkswap /swapfile >/dev/null 2>&1 && swapon /swapfile
    fi
    [[ -f /swapfile ]] && ! grep -q '^/swapfile' /etc/fstab && echo '/swapfile      swap swap   defaults    0 0' >>/etc/fstab

    local gv
    gv="$(curl -fsS --max-time 15 https://api.github.com/repos/xxxserxxx/gotop/releases/latest 2>/dev/null | grep -oE '"tag_name": *"v[^"]+' | grep -oE '[0-9][^"]*')"
    if [[ -n "$gv" ]] && fetch "https://github.com/xxxserxxx/gotop/releases/download/v${gv}/gotop_v${gv}_linux_amd64.deb" "$WORKDIR/gotop.deb"; then
        dpkg -i "$WORKDIR/gotop.deb" >/dev/null 2>&1 || true
    fi
    fetch "${REPO}files/bbr.sh" "$WORKDIR/bbr.sh" && bash "$WORKDIR/bbr.sh"
    print_success "Swap 1 G"
}

ins_banner() {
    print_install "Memasang Banner"
    fetch "${REPO}files/issue.net" /etc/kyt.txt
    print_success "Banner"
}

ins_epro() {
    print_install "Menginstall ePro WebSocket Proxy"
    fetch "${REPO}files/ws" /usr/bin/ws && chmod +x /usr/bin/ws
    fetch "${REPO}config/tun.conf" /usr/bin/tun.conf && chmod 644 /usr/bin/tun.conf
    fetch "${REPO}files/ws.service" /etc/systemd/system/ws.service && chmod 644 /etc/systemd/system/ws.service
    systemctl daemon-reload
    svc enable ws
    systemctl restart ws

    # newer geo data for Xray routing; kept only when both downloads work
    if fetch https://github.com/Loyalsoldier/v2ray-rules-dat/releases/latest/download/geosite.dat "$WORKDIR/geosite.dat" &&
       fetch https://github.com/Loyalsoldier/v2ray-rules-dat/releases/latest/download/geoip.dat "$WORKDIR/geoip.dat"; then
        install -m 644 "$WORKDIR/geosite.dat" /usr/local/share/xray/geosite.dat
        install -m 644 "$WORKDIR/geoip.dat" /usr/local/share/xray/geoip.dat
    fi

    local s
    for s in "get_peers" "announce_peer" "find_node" "BitTorrent" "BitTorrent protocol" "peer_id=" ".torrent" "announce.php?passkey=" "torrent" "announce" "info_hash"; do
        iptables -C FORWARD -m string --string "$s" --algo bm -j DROP 2>/dev/null ||
            iptables -A FORWARD -m string --string "$s" --algo bm -j DROP
    done
    iptables-save >/etc/iptables.up.rules
    netfilter-persistent save >/dev/null 2>&1
    print_success "ePro WebSocket Proxy"
}

noobzvpn() {
    print_install "Menginstall NoobzVPN"
    local d="$WORKDIR/noobzvpns"
    rm -rf "$d"
    git clone -q --depth 1 https://github.com/noobz-id/noobzvpns.git "$d" || return 1
    (cd "$d" && sh ./install.sh) || return 1
    # ports 80/443 belong to HAProxy: NoobzVPN uses 8080 (plain) and 8443 (TLS)
    sed -i '/^\[tcp_plain\]/,/^\[/ s/^local_host = .*/local_host = ["0.0.0.0:8080"]/' /etc/noobzvpns/config.toml
    sed -i '/^\[tcp_ssl\]/,/^\[/ s/^local_host = .*/local_host = ["0.0.0.0:8443"]/' /etc/noobzvpns/config.toml
    svc enable noobzvpns
    systemctl restart noobzvpns
    rm -rf "$d"
    print_success "NoobzVPN"
}

# ---------------------------------------------------------------------
# Menu, cron, finish
# ---------------------------------------------------------------------
menu() {
    print_install "Memasang Menu Packet"
    fetch "${REPO}menu/menu.zip" "$WORKDIR/menu.zip" || return 1
    rm -rf "$WORKDIR/menu"
    unzip -o -q "$WORKDIR/menu.zip" -d "$WORKDIR" || return 1
    chmod +x "$WORKDIR"/menu/*
    mv -f "$WORKDIR"/menu/* /usr/local/sbin/
    rm -rf "$WORKDIR/menu" "$WORKDIR/menu.zip"
    fetch "${REPO}backupx" /usr/local/sbin/backupx && chmod +x /usr/local/sbin/backupx
    sed -i '/root backupx$/d; /root xp-nob$/d' /etc/crontab
    echo "0 0,6,12,18 * * * root backupx" >>/etc/crontab
    print_success "Menu Packet"
}

profile() {
    print_install "Memasang Cron & Profile"
    cat >/etc/cron.d/xp_all <<-END
		SHELL=/bin/sh
		PATH=/usr/local/sbin:/usr/local/bin:/sbin:/bin:/usr/sbin:/usr/bin
		2 0 * * * root /usr/local/sbin/xp
	END
    cat >/etc/cron.d/logclean <<-END
		SHELL=/bin/sh
		PATH=/usr/local/sbin:/usr/local/bin:/sbin:/bin:/usr/sbin:/usr/bin
		*/20 * * * * root /usr/local/sbin/clearlog
	END
    cat >/etc/cron.d/daily_reboot <<-END
		SHELL=/bin/sh
		PATH=/usr/local/sbin:/usr/local/bin:/sbin:/bin:/usr/sbin:/usr/bin
		0 5 * * * root /sbin/reboot
	END
    rm -f /etc/cron.d/limit_ip   # old entry: /usr/local/sbin/limit-ip does not exist
    cat >/etc/cron.d/limit_ip2 <<-END
		SHELL=/bin/sh
		PATH=/usr/local/sbin:/usr/local/bin:/sbin:/bin:/usr/sbin:/usr/bin
		*/2 * * * * root /usr/bin/limit-ip
	END
    echo "*/1 * * * * root echo -n > /var/log/nginx/access.log" >/etc/cron.d/log.nginx
    echo "*/1 * * * * root echo -n > /var/log/xray/access.log" >/etc/cron.d/log.xray
    echo "5" >/home/daily_reboot

    cat >/etc/rc.local <<'EOF'
#!/bin/sh -e
# rc.local
iptables -C INPUT -p udp --dport 5300 -j ACCEPT 2>/dev/null || iptables -I INPUT -p udp --dport 5300 -j ACCEPT
iface=$(ip -4 route show default | awk '{for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1); exit}}')
[ -n "$iface" ] && { iptables -t nat -C PREROUTING -i "$iface" -p udp --dport 53 -j REDIRECT --to-ports 5300 2>/dev/null || iptables -t nat -I PREROUTING -i "$iface" -p udp --dport 53 -j REDIRECT --to-ports 5300; }
[ -w /proc/sys/net/ipv6/conf/all/disable_ipv6 ] && echo 1 > /proc/sys/net/ipv6/conf/all/disable_ipv6
exit 0
EOF
    chmod +x /etc/rc.local
    systemctl daemon-reload
    svc enable rc-local
    systemctl restart rc-local
    systemctl restart cron
    print_success "Cron & Profile"
}

ins_reality() {
    print_install "Memasang Xray REALITY"
    /usr/local/sbin/reality-setup install || return 1
    print_success "Xray REALITY"
}

enable_services() {
    print_install "Enable Service"
    systemctl daemon-reload
    local s
    for s in netfilter-persistent rc-local cron runn nginx xray haproxy dropbear ws vnstat \
             openvpn-server@server-tcp openvpn-server@server-udp server noobzvpns \
             udp-mini-1 udp-mini-2 udp-mini-3; do
        [[ -n "$(systemctl list-unit-files "${s%%@*}*" 2>/dev/null | grep -E '\.service')" ]] || continue
        svc enable "$s"
        systemctl restart "$s" || print_warn "Service $s gagal start"
    done
    print_success "Enable Service"
}

notify_install() {
    [[ -n "$NOTIF_KEY" && -n "$NOTIF_CHATID" ]] || return 0
    local TEXT
    TEXT="
<code>────────────────────</code>
<b> AUTOSCRIPT PREMIUM </b>
<code>────────────────────</code>
<code>Domain   :</code><code>$(cat /etc/xray/domain)</code>
<code>IPVPS    :</code><code>$IP</code>
<code>ISP      :</code><code>$(sed "s/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g" /etc/xray/isp 2>/dev/null)</code>
<code>OS       :</code><code>${OS_NAME}</code>
<code>DATE     :</code><code>$(date '+%d-%m-%Y %H:%M:%S')</code>
<code>────────────────────</code>
<i>Automatic Notifications From Github</i>
"
    # url-encoded: an ISP name like "AT&T" or a "+" must not break the request
    curl -s --max-time 10 --data-urlencode "chat_id=$NOTIF_CHATID" -d "disable_web_page_preview=1" \
        --data-urlencode "text=$TEXT" -d "parse_mode=html" \
        "https://api.telegram.org/bot$NOTIF_KEY/sendMessage" >/dev/null 2>&1 || true
}

service_report() {
    echo ""
    echo -e "${YELLOW}━━━━━━━━━━━━━ STATUS SERVICE ━━━━━━━━━━━━━${NC}"
    local s st
    for s in ssh dropbear nginx haproxy xray ws openvpn-server@server-tcp openvpn-server@server-udp server noobzvpns udp-mini-1 vnstat cron; do
        st="$(systemctl is-active "$s" 2>/dev/null)"
        if [[ "$st" == "active" ]]; then
            printf "  %-28s ${green}%s${NC}\n" "$s" "running"
        else
            printf "  %-28s ${red}%s${NC}\n" "$s" "${st:-missing}"
        fi
    done
}

instal() {
    step "Repository APT"     fix_apt_sources
    step "Setup sistem"       first_setup
    step "Paket dasar"        base_package
    step "Nginx & HAProxy"    nginx_haproxy_install
    step "Direktori Xray"     make_folder_xray
    pasang_domain
    step "SSL"                pasang_ssl
    step "Xray"               install_xray
    step "Konfigurasi web"    configure_web
    step "SSH"                ssh_setup
    step "Limit IP & UDP"     udp_mini
    step "SlowDNS"            ssh_slow
    step "SSHD"               ins_SSHD
    step "NoobzVPN"           noobzvpn
    step "Dropbear"           ins_dropbear
    step "Vnstat"             ins_vnstat
    step "OpenVPN"            ins_openvpn
    step "Backup & firewall"  ins_backup
    step "Swap & BBR"         ins_swab
    step "Banner"             ins_banner
    step "ePro WebSocket"     ins_epro
    step "Menu"               menu
    step "Xray REALITY"       ins_reality
    step "Cron & profile"     profile
    step "Enable service"     enable_services
    notify_install
}

instal

rm -rf "$WORKDIR"
echo "menu" >/root/.profile
chmod 644 /root/.profile
clear
service_report
echo ""
if ((${#FAILED_STEPS[@]})); then
    echo -e "${red}Langkah yang gagal:${NC}"
    for s in "${FAILED_STEPS[@]}"; do echo -e "  - $s"; done
    echo -e "Log lengkap: ${LOG}"
else
    echo -e "${green} Script Successfull Installed${NC}"
fi
secs_to_human "$(($(date +%s) - start))"
echo -e "Ketik ${green}menu${NC} untuk membuka menu. Disarankan reboot VPS sekarang."
