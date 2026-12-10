#!/bin/bash
# (Re)install the Xray quota-limit and limit-IP services.
# config/fv-tunnel does the same job with safe downloads (the old wget -O version left an
# empty unit/script behind when a download failed).

REPO="${NAVI_REPO:-https://raw.githubusercontent.com/hayanart/NaviVpn/main/}"
export NAVI_REPO="$REPO"
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
if curl -fsSL --retry 3 --max-time 120 "${REPO}config/fv-tunnel" -o "$tmp" && [[ -s "$tmp" ]]; then
    bash "$tmp"
else
    echo "Download gagal: ${REPO}config/fv-tunnel"
    exit 1
fi
