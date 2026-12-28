#!/usr/bin/env bash
set -euo pipefail

# Vista — Installateur serveur Linux (Debian / Ubuntu)
# Usage :
#   curl -fsSL https://raw.githubusercontent.com/256-kb/vista-app/main/install-linux.sh | sudo bash

INSTALL_DIR="/opt/vista"
SERVICE_FILE="/etc/systemd/system/vista.service"
RELEASE_BASE="https://github.com/256-kb/vista-app/releases/latest/download"

if [ "$(id -u)" -ne 0 ]; then
  echo "[Vista] Veuillez executer ce script avec sudo : sudo bash install-linux.sh"
  exit 1
fi

RAW_ARCH="$(uname -m)"
case "$RAW_ARCH" in
  x86_64|amd64) ARCH="amd64" ;;
  aarch64|arm64) ARCH="arm64" ;;
  *)
    echo "[Vista] Architecture $RAW_ARCH non prise en charge (amd64 ou arm64 requis)."
    exit 1
    ;;
esac

BIN_NAME="vista-linux-${ARCH}"
DOWNLOAD_URL="${RELEASE_BASE}/${BIN_NAME}"
SUMS_URL="${RELEASE_BASE}/SHA256SUMS.txt"

download_file() {
  local url="$1"
  local dest="$2"
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL "$url" -o "$dest"
  elif command -v wget >/dev/null 2>&1; then
    wget -qO "$dest" "$url"
  else
    echo "[Vista] Installez curl ou wget puis relancez."
    exit 1
  fi
}

echo "[Vista] Preparation du dossier $INSTALL_DIR (arch: $ARCH)..."
mkdir -p "$INSTALL_DIR"

TMP_BIN="$INSTALL_DIR/vista.new"
TMP_SUMS="$INSTALL_DIR/SHA256SUMS.txt"
trap 'rm -f "$TMP_BIN" "$TMP_SUMS"' EXIT

echo "[Vista] Telechargement de la derniere version (${BIN_NAME})..."
download_file "$DOWNLOAD_URL" "$TMP_BIN"

echo "[Vista] Verification de l'integrite cryptographique (SHA-256)..."
download_file "$SUMS_URL" "$TMP_SUMS"
EXPECTED_SHA="$(tr -d '\r' < "$TMP_SUMS" | awk -v f="$BIN_NAME" '$2 == f {print tolower($1); exit}')"
if [ -z "$EXPECTED_SHA" ]; then
  echo "[Vista] ERREUR : empreinte SHA-256 introuvable pour ${BIN_NAME} dans SHA256SUMS.txt."
  exit 1
fi
if command -v sha256sum >/dev/null 2>&1; then
  ACTUAL_SHA="$(sha256sum "$TMP_BIN" | awk '{print tolower($1)}')"
elif command -v shasum >/dev/null 2>&1; then
  ACTUAL_SHA="$(shasum -a 256 "$TMP_BIN" | awk '{print tolower($1)}')"
else
  echo "[Vista] ERREUR : sha256sum ou shasum est requis pour verifier l'integrite du binaire."
  exit 1
fi
if [ "$ACTUAL_SHA" != "$EXPECTED_SHA" ]; then
  echo "[Vista] ERREUR : verification SHA-256 echouee !"
  echo "  Attendu : $EXPECTED_SHA"
  echo "  Recu    : $ACTUAL_SHA"
  exit 1
fi
echo "[Vista] Empreinte SHA-256 verifiee (${ACTUAL_SHA:0:16}...)."

if systemctl is-active --quiet vista.service 2>/dev/null; then
  echo "[Vista] Arret du service existant..."
  systemctl stop vista.service
fi

chmod +x "$TMP_BIN"
mv -f "$TMP_BIN" "$INSTALL_DIR/vista"
rm -f "$TMP_SUMS"
trap - EXIT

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
echo "  Securite      : assistant mot de passe au 1er acces"
echo "  Logs          : journalctl -u vista -f"
echo "  Statut        : systemctl status vista"
echo "===================================================="
