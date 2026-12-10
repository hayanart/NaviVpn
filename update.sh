#!/bin/bash
# Update menu scripts of NaviVpn from GitHub.
REPO="${NAVI_REPO:-https://raw.githubusercontent.com/hayanart/NaviVpn/main/}"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

clear
fun_bar() {
    (
        [[ -e $HOME/fim ]] && rm -f $HOME/fim
        "$1" >"$TMP/update.log" 2>&1
        echo $? >"$TMP/rc"
        touch $HOME/fim
    ) >/dev/null 2>&1 &
    tput civis
    echo -ne "  \033[0;33mPlease Wait Loading \033[1;37m- \033[0;33m["
    while true; do
        for ((i = 0; i < 18; i++)); do
            echo -ne "\033[0;32m#"
            sleep 0.1s
        done
        [[ -e $HOME/fim ]] && rm -f $HOME/fim && break
        echo -e "\033[0;33m]"
        sleep 1s
        tput cuu1
        tput dl1
        echo -ne "  \033[0;33mPlease Wait Loading \033[1;37m- \033[0;33m["
    done
    echo -e "\033[0;33m]\033[1;37m -\033[1;32m OK !\033[1;37m"
    tput cnorm
}

get() { # path dest mode
    curl -fsSL --retry 3 --max-time 120 "${REPO}$1" -o "$TMP/dl" && [[ -s "$TMP/dl" ]] && install -m "$3" "$TMP/dl" "$2"
}

res1() {
    get menu/menu.zip "$TMP/menu.zip" 644 || return 1
    unzip -o -q "$TMP/menu.zip" -d "$TMP" || return 1
    chmod +x "$TMP"/menu/*
    cp -f "$TMP"/menu/* /usr/local/sbin/
    get backupx /usr/local/sbin/backupx 755
    # limit-ip, limit.<proto> and their units (old installs have older vmip/vlip/trip units)
    get config/fv-tunnel "$TMP/fv-tunnel" 755 && bash "$TMP/fv-tunnel"
    # old installs: markers with trailing spaces ("#ssgrpc ") are not found by the menus' sed '/#ssgrpc$/'
    sed -i -E 's/^(#(vless|vmess|trojanws|ssws|vlessgrpc|vmessgrpc|trojangrpc|ssgrpc|vlessreality))[[:space:]]+$/\1/' /etc/xray/config.json 2>/dev/null
    # Xray REALITY: only on installs whose HAProxy already routes it (haproxy.cfg from this repo)
    if grep -q 'be_reality' /etc/haproxy/haproxy.cfg 2>/dev/null && ! grep -q '"tag": *"vless-reality"' /etc/xray/config.json 2>/dev/null; then
        [[ -s /etc/haproxy/reality.sni ]] || echo "www.microsoft.com" >/etc/haproxy/reality.sni
        /usr/local/sbin/reality-setup install >/dev/null 2>&1
    fi
    # installs from this repo (fe_slowdns): new SlowDNS mux (routes on first bytes), tested first
    if grep -q 'fe_slowdns' /etc/haproxy/haproxy.cfg 2>/dev/null && ! grep -q 'sd_http' /etc/haproxy/haproxy.cfg; then
        if get config/haproxy.cfg "$TMP/haproxy.cfg" 644; then
            sed -i "s/xxx/$(cat /etc/xray/domain 2>/dev/null)/g" "$TMP/haproxy.cfg"
            hv=$(haproxy -v 2>/dev/null | head -1 | grep -oE '[0-9]+\.[0-9]+' | head -1)
            [[ -n $hv && "$(printf '%s\n1.9\n' "$hv" | sort -V | head -1)" == "$hv" && $hv != 1.9 ]] &&
                sed -i '/ssl-default-bind-ciphersuites/d' "$TMP/haproxy.cfg"
            if haproxy -c -f "$TMP/haproxy.cfg" >/dev/null 2>&1; then
                cp -a /etc/haproxy/haproxy.cfg /etc/haproxy/haproxy.cfg.pre-update
                cat "$TMP/haproxy.cfg" >/etc/haproxy/haproxy.cfg
                systemctl reload haproxy 2>/dev/null || systemctl restart haproxy
            fi
        fi
    fi
    # SlowDNS on plain dnstt -> ePro server (HTTP Custom 8.x); same key and NS
    if [[ -f /etc/systemd/system/server.service && -s /etc/xray/dns && "$(uname -m)" == x86_64 ]] &&
        ! grep -q 'slowdns-epro' /etc/systemd/system/server.service && [[ ${NAVI_SLOWDNS:-epro} != dnstt ]]; then
        get files/nameserver "$TMP/nameserver" 755 && NS_PRESET="$(cat /etc/xray/dns)" bash "$TMP/nameserver" >/dev/null 2>&1
    fi
    return 0
}

lol() { if command -v lolcat >/dev/null 2>&1; then lolcat; else cat; fi; }

echo -e ""
echo -e "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" | lol
echo -e " \e[1;97;101m            UPDATE SCRIPT               \033[0m"
echo -e "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" | lol
echo -e ""
echo -e "  \033[1;91m Update Script Service\033[1;37m"
fun_bar res1
if [[ "$(cat "$TMP/rc" 2>/dev/null)" != "0" ]]; then
    echo -e "  \033[1;31mUpdate gagal, cek koneksi VPS ke GitHub.\033[0m"
fi
echo -e "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" | lol
echo -e ""
read -n 1 -s -r -p "Press [ Enter ] to back on menu"
menu
