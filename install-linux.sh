#!/usr/bin/env bash
set -euo pipefail

# Vista — Installateur serveur Linux (Debian / Ubuntu)
# Usage :
#   curl -fsSL https://raw.githubusercontent.com/256-kb/vista-app/main/install-linux.sh | sudo bash

INSTALL_DIR="/opt/vista"
SERVICE_FILE="/etc/systemd/system/vista.service"
DOWNLOAD_URL="https://github.com/256-kb/vista-app/releases/latest/download/vista-linux-amd64"

if [ "$(id -u)" -ne 0 ]; then
  echo "[Vista] Veuillez executer ce script avec sudo : sudo bash install-linux.sh"
  exit 1
fi

ARCH="$(uname -m)"
if [ "$ARCH" != "x86_64" ] && [ "$ARCH" != "amd64" ]; then
  echo "[Vista] Architecture $ARCH non prise en charge (x86_64 requis)."
  exit 1
fi

echo "[Vista] Preparation du dossier $INSTALL_DIR..."
mkdir -p "$INSTALL_DIR"

if systemctl is-active --quiet vista.service 2>/dev/null; then
  echo "[Vista] Arret du service existant..."
  systemctl stop vista.service
fi

echo "[Vista] Telechargement de la derniere version de Vista pour Linux..."
if command -v curl >/dev/null 2>&1; then
  curl -fL "$DOWNLOAD_URL" -o "$INSTALL_DIR/vista.new"
elif command -v wget >/dev/null 2>&1; then
  wget -O "$INSTALL_DIR/vista.new" "$DOWNLOAD_URL"
else
  echo "[Vista] Installez curl ou wget puis relancez."
  exit 1
fi

chmod +x "$INSTALL_DIR/vista.new"
mv -f "$INSTALL_DIR/vista.new" "$INSTALL_DIR/vista"

# Optional FFmpeg check for MKV AC3/DTS audio transcoding
if ! command -v ffmpeg >/dev/null 2>&1; then
  echo "[Vista] Conseil : installez ffmpeg pour la conversion audio MKV (apt update && apt install -y ffmpeg)"
fi

echo "[Vista] Configuration du service systemd ($SERVICE_FILE)..."
cat > "$SERVICE_FILE" <<EOF
[Unit]
Description=Vista Media & DLNA Server
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
WorkingDirectory=$INSTALL_DIR
ExecStart=$INSTALL_DIR/vista --headless
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now vista.service

LAN_IP="$(hostname -I 2>/dev/null | awk '{print $1}')"
[ -z "$LAN_IP" ] && LAN_IP="localhost"

echo ""
echo "===================================================="
echo "  Vista est installe et actif en service continu !"
echo "  Interface web : http://${LAN_IP}:8080"
echo "  Logs          : journalctl -u vista -f"
echo "  Statut        : systemctl status vista"
echo "===================================================="
