#!/usr/bin/env bash
set -euo pipefail

# Vista — Installateur conteneur Docker (Linux / CasaOS / Debian / Ubuntu)
# Usage :
#   curl -fsSL https://raw.githubusercontent.com/256-kb/vista-app/main/install-docker.sh | sudo bash

if [ "$(id -u)" -ne 0 ]; then
  echo "[Vista] Veuillez executer ce script avec sudo : sudo bash install-docker.sh"
  exit 1
fi

if ! command -v docker >/dev/null 2>&1; then
  echo "[Vista] Docker n'est pas installe. Installez-le puis relancez :"
  echo "  curl -fsSL https://get.docker.com | sudo sh"
  exit 1
fi

if ! docker compose version >/dev/null 2>&1; then
  echo "[Vista] Le plugin 'docker compose' est requis (apt install -y docker-compose-plugin)."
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

# Detection automatique CasaOS vs Linux standard
if [ -d "/DATA/AppData" ]; then
  STACK_DIR="/DATA/AppData/vista"
  DEFAULT_DATA="/DATA/AppData/vista/data"
  DEFAULT_MEDIA="/DATA/Media"
  DEFAULT_DOWNLOADS="/DATA/Downloads"
  echo "[Vista] Environnement CasaOS detecte ($STACK_DIR)"
else
  STACK_DIR="/opt/vista-docker"
  DEFAULT_DATA="$STACK_DIR/data"
  DEFAULT_MEDIA="$STACK_DIR/media"
  DEFAULT_DOWNLOADS="$STACK_DIR/downloads"
fi

TARGET_UID="${SUDO_UID:-1000}"
TARGET_GID="${SUDO_GID:-1000}"
if [ "$TARGET_UID" = "0" ]; then
  TARGET_UID=1000
  TARGET_GID=1000
fi

echo "[Vista] Preparation du dossier $STACK_DIR (arch: $ARCH)..."
mkdir -p "$STACK_DIR" "$DEFAULT_DATA" "$DEFAULT_MEDIA" "$DEFAULT_DOWNLOADS"

cat > "$STACK_DIR/entrypoint.sh" <<'EOF'
#!/bin/sh
set -eu

DATA_DIR="${VISTA_DATA_DIR:-/data}"
MEDIA_DIR="${VISTA_MEDIA_DIR:-/media}"
DOWNLOADS_DIR="${VISTA_DOWNLOAD_DIR:-/downloads}"
PUID="${PUID:-1000}"
PGID="${PGID:-1000}"

mkdir -p "$DATA_DIR" "$MEDIA_DIR" "$DOWNLOADS_DIR"

if [ "$(id -u)" = "0" ]; then
  if [ "$PUID" = "0" ] && [ "$PGID" = "0" ]; then
    exec "$@"
  fi
  chown -R "$PUID:$PGID" "$DATA_DIR" 2>/dev/null || true
  chown "$PUID:$PGID" "$DOWNLOADS_DIR" 2>/dev/null || true
  exec gosu "$PUID:$PGID" "$@"
fi

exec "$@"
EOF
chmod +x "$STACK_DIR/entrypoint.sh"

cat > "$STACK_DIR/Dockerfile" <<EOF
FROM debian:bookworm-slim

RUN apt-get update && apt-get install -y --no-install-recommends \\
      ca-certificates \\
      tzdata \\
      ffmpeg \\
      python3 \\
      curl \\
      gosu \\
    && rm -rf /var/lib/apt/lists/*

ARG VISTA_ARCH=${ARCH}
ARG CACHE_BUST=1

RUN echo "Fetch Vista (\${VISTA_ARCH}) build=\${CACHE_BUST}" \\
    && curl -fsSL "https://github.com/256-kb/vista-app/releases/latest/download/vista-linux-\${VISTA_ARCH}" -o /usr/local/bin/vista \\
    && chmod +x /usr/local/bin/vista

COPY entrypoint.sh /usr/local/bin/vista-entrypoint.sh
RUN chmod +x /usr/local/bin/vista-entrypoint.sh \\
    && mkdir -p /data /media /downloads

ENV VISTA_DOCKER=1 \\
    VISTA_HEADLESS=1 \\
    VISTA_CONFIG=/data/config.json \\
    VISTA_DATA_DIR=/data \\
    VISTA_MEDIA_DIR=/media \\
    VISTA_DOWNLOAD_DIR=/downloads \\
    VISTA_PORT=8080 \\
    PUID=1000 \\
    PGID=1000 \\
    TZ=Europe/Paris

WORKDIR /data
VOLUME ["/data", "/media", "/downloads"]
EXPOSE 8080/tcp 1900/udp

HEALTHCHECK --interval=30s --timeout=5s --start-period=15s --retries=3 \\
  CMD curl -fsS "http://127.0.0.1:\${VISTA_PORT:-8080}/healthz" || exit 1

ENTRYPOINT ["/usr/local/bin/vista-entrypoint.sh"]
CMD ["vista", "--headless"]
EOF

if [ ! -f "$STACK_DIR/.env" ]; then
  cat > "$STACK_DIR/.env" <<EOF
PUID=${TARGET_UID}
PGID=${TARGET_GID}
TZ=Europe/Paris
VISTA_PORT=8080
DATA_PATH=${DEFAULT_DATA}
MEDIA_PATH=${DEFAULT_MEDIA}
DOWNLOADS_PATH=${DEFAULT_DOWNLOADS}
VISTA_DLNA_ENABLED=true
VISTA_DLNA_NAME=Vista
VISTA_DLNA_HOST=
VISTA_TMDB_API_KEY=
EOF
fi

# Charge .env pour injecter les chemins reels dans docker-compose.yml (compatible CasaOS app-management)
set -a
. "$STACK_DIR/.env"
set +a

cat > "$STACK_DIR/docker-compose.yml" <<EOF
name: vista
services:
  vista:
    image: vista:local
    build:
      context: .
      dockerfile: Dockerfile
    container_name: vista
    restart: unless-stopped
    network_mode: host
    environment:
      - PUID=${PUID:-1000}
      - PGID=${PGID:-1000}
      - TZ=${TZ:-Europe/Paris}
      - VISTA_PORT=${VISTA_PORT:-8080}
      - VISTA_DLNA_ENABLED=${VISTA_DLNA_ENABLED:-true}
      - VISTA_DLNA_NAME=${VISTA_DLNA_NAME:-Vista}
      - VISTA_DLNA_HOST=${VISTA_DLNA_HOST:-}
      - VISTA_TMDB_API_KEY=${VISTA_TMDB_API_KEY:-}
    volumes:
      - ${DATA_PATH:-$DEFAULT_DATA}:/data
      - ${MEDIA_PATH:-$DEFAULT_MEDIA}:/media
      - ${DOWNLOADS_PATH:-$DEFAULT_DOWNLOADS}:/downloads
x-casaos:
  architectures:
    - amd64
    - arm64
  main: vista
  author: 256-kb
  category: Media
  icon: https://raw.githubusercontent.com/256-kb/vista-app/main/logo.png
  title:
    en_us: Vista
  tagline:
    en_us: Local Apple TV+ style media library, DLNA & BitTorrent
    fr_fr: Mediatheque locale type Apple TV+, DLNA et BitTorrent
  port_map: "${VISTA_PORT:-8080}"
  scheme: http
  index: /
EOF

# Stop native systemd service if previously installed on the same port
if systemctl is-active --quiet vista.service 2>/dev/null; then
  echo "[Vista] Arret de l'ancien service systemd vista.service..."
  systemctl stop vista.service || true
  systemctl disable vista.service || true
fi

echo "[Vista] Construction et demarrage du conteneur Docker Vista..."
cd "$STACK_DIR"
docker compose build --build-arg "VISTA_ARCH=${ARCH}" --build-arg "CACHE_BUST=$(date +%s)"

if command -v casaos-cli >/dev/null 2>&1; then
  echo "[Vista] Enregistrement natif dans CasaOS (icone + port 8080)..."
  docker compose down >/dev/null 2>&1 || true
  casaos-cli app-management uninstall vista >/dev/null 2>&1 || true
  if ! casaos-cli app-management install -f "$STACK_DIR/docker-compose.yml"; then
    echo "[Vista] Fallback demarrage docker compose..."
    docker compose up -d
  fi
else
  docker compose up -d
fi

LAN_IP="$(hostname -I 2>/dev/null | awk '{print $1}')"
[ -z "$LAN_IP" ] && LAN_IP="localhost"

echo ""
echo "===================================================="
echo "  Vista est installe et actif en conteneur Docker !"
echo "  Interface web : http://${LAN_IP}:8080"
echo "  Configuration : $STACK_DIR/.env"
echo "  Logs          : docker logs -f vista"
echo "  Mise a jour   : relancez simplement cette commande"
echo "===================================================="
