#!/usr/bin/env bash
set -euo pipefail

# Vista — Installateur / Mise a jour conteneur Docker (Linux / CasaOS / Debian / Ubuntu)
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
mkdir -p "$STACK_DIR" "$DEFAULT_DATA" "$DEFAULT_DATA/bin" "$DEFAULT_MEDIA" "$DEFAULT_DOWNLOADS"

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
# Securite (recommande sur NAS / serveur reseau)
# Mot de passe admin initial (hashe en bcrypt au 1er demarrage; sinon assistant web a la 1ere visite)
VISTA_ADMIN_PASSWORD=
# Mot de passe invite en lecture seule optionnel (permet uniquement de regarder les films)
VISTA_GUEST_PASSWORD=
# Acces des clients Vista par IP : disabled (defaut prive), read (lecture seule), readwrite
VISTA_CLIENT_ACCESS=disabled
# Couper completement BitTorrent/recherche ou l'acces distant (1 = desactive, 0 = actif)
VISTA_DISABLE_TORRENTS=0
VISTA_DISABLE_REMOTE=0
# Proxies de confiance (IP ou CIDR separes par virgules, ex: 172.17.0.1) pour X-Forwarded-For
VISTA_TRUSTED_PROXIES=
# Domaines autorises supplementaires (anti-DNS rebinding, ex: vista.exemple.fr)
VISTA_ALLOWED_HOSTS=
# Adresse publique ou Tailscale utilisee par « Copier le lien » (ex: http://100.123.154.24:8080)
VISTA_SHARE_URL=
EOF
else
  grep -q '^VISTA_ADMIN_PASSWORD=' "$STACK_DIR/.env" || printf '\nVISTA_ADMIN_PASSWORD=\n' >> "$STACK_DIR/.env"
  grep -q '^VISTA_GUEST_PASSWORD=' "$STACK_DIR/.env" || printf 'VISTA_GUEST_PASSWORD=\n' >> "$STACK_DIR/.env"
  grep -q '^VISTA_CLIENT_ACCESS=' "$STACK_DIR/.env" || printf 'VISTA_CLIENT_ACCESS=disabled\n' >> "$STACK_DIR/.env"
  grep -q '^VISTA_DISABLE_TORRENTS=' "$STACK_DIR/.env" || printf 'VISTA_DISABLE_TORRENTS=0\n' >> "$STACK_DIR/.env"
  grep -q '^VISTA_DISABLE_REMOTE=' "$STACK_DIR/.env" || printf 'VISTA_DISABLE_REMOTE=0\n' >> "$STACK_DIR/.env"
  grep -q '^VISTA_TRUSTED_PROXIES=' "$STACK_DIR/.env" || printf 'VISTA_TRUSTED_PROXIES=\n' >> "$STACK_DIR/.env"
  grep -q '^VISTA_ALLOWED_HOSTS=' "$STACK_DIR/.env" || printf 'VISTA_ALLOWED_HOSTS=\n' >> "$STACK_DIR/.env"
  grep -q '^VISTA_SHARE_URL=' "$STACK_DIR/.env" || printf 'VISTA_SHARE_URL=\n' >> "$STACK_DIR/.env"
fi

set -a
. "$STACK_DIR/.env"
set +a

# Verification du port HTTP (sauf si c'est deja le conteneur vista qui tourne dessus)
TARGET_PORT="${VISTA_PORT:-8080}"
VISTA_RUNNING="$(docker inspect -f '{{.State.Running}}' vista 2>/dev/null || echo false)"
if [ "$VISTA_RUNNING" != "true" ]; then
  PORT_BUSY=0
  if command -v ss >/dev/null 2>&1; then
    ss -H -ltn "sport = :${TARGET_PORT}" 2>/dev/null | grep -q . && PORT_BUSY=1
  elif command -v netstat >/dev/null 2>&1; then
    netstat -ltn 2>/dev/null | awk '{print $4}' | grep -Eq "[:.]${TARGET_PORT}$" && PORT_BUSY=1
  fi
  if [ "$PORT_BUSY" -eq 1 ]; then
    echo "[Vista] ERREUR : le port TCP ${TARGET_PORT} est deja utilise sur cette machine !"
    echo "  Modifiez VISTA_PORT dans $STACK_DIR/.env (ex: VISTA_PORT=8085) puis relancez ce script."
    exit 1
  fi
fi

BIN_DIR="${DATA_PATH:-$DEFAULT_DATA}/bin"
mkdir -p "$BIN_DIR"

RELEASE_BASE="https://github.com/256-kb/vista-app/releases/latest/download"
BIN_NAME="vista-linux-${ARCH}"
TMP_BIN="$BIN_DIR/vista.new"
TMP_SUMS="$BIN_DIR/SHA256SUMS.txt"
trap 'rm -f "$TMP_BIN" "$TMP_SUMS"' EXIT

echo "[Vista] Telechargement de la derniere version de ${BIN_NAME}..."
curl -fsSL "${RELEASE_BASE}/${BIN_NAME}" -o "$TMP_BIN"

echo "[Vista] Verification de l'integrite cryptographique (SHA-256)..."
curl -fsSL "${RELEASE_BASE}/SHA256SUMS.txt" -o "$TMP_SUMS"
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

chmod +x "$TMP_BIN"
mv -f "$TMP_BIN" "$BIN_DIR/vista"
rm -f "$TMP_SUMS"
trap - EXIT

# Construit l'image runtime Debian (ffmpeg, python3, ca-certificates, gosu) UNE SEULE FOIS.
# Les mises a jour suivantes ne relancent plus jamais apt-get ni docker build !
if ! docker image inspect vista-runtime:local >/dev/null 2>&1; then
  echo "[Vista] Construction unique de l'image runtime (ffmpeg, python3, certificats)..."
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

  cat > "$STACK_DIR/Dockerfile" <<'EOF'
FROM debian:bookworm-slim

RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates \
      tzdata \
      ffmpeg \
      python3 \
      curl \
      gosu \
    && rm -rf /var/lib/apt/lists/*

COPY entrypoint.sh /usr/local/bin/vista-entrypoint.sh
RUN chmod +x /usr/local/bin/vista-entrypoint.sh \
    && mkdir -p /data /media /downloads

ENV VISTA_DOCKER=1 \
    VISTA_HEADLESS=1 \
    VISTA_CONFIG=/data/config.json \
    VISTA_DATA_DIR=/data \
    VISTA_MEDIA_DIR=/media \
    VISTA_DOWNLOAD_DIR=/downloads \
    VISTA_PORT=8080 \
    PUID=1000 \
    PGID=1000 \
    TZ=Europe/Paris

WORKDIR /data
VOLUME ["/data", "/media", "/downloads"]
EXPOSE 8080/tcp 1900/udp

HEALTHCHECK --interval=30s --timeout=5s --start-period=15s --retries=3 \
  CMD curl -fsS "http://127.0.0.1:${VISTA_PORT:-8080}/healthz" || exit 1

ENTRYPOINT ["/usr/local/bin/vista-entrypoint.sh"]
CMD ["/data/bin/vista", "--headless"]
EOF

  docker build -t vista-runtime:local "$STACK_DIR"
else
  echo "[Vista] Image runtime deja presente — mise a jour instantanee sans reconstruction !"
fi

cat > "$STACK_DIR/docker-compose.yml" <<EOF
name: vista
services:
  vista:
    image: vista-runtime:local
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
      - VISTA_ADMIN_PASSWORD=${VISTA_ADMIN_PASSWORD:-}
      - VISTA_GUEST_PASSWORD=${VISTA_GUEST_PASSWORD:-}
      - VISTA_CLIENT_ACCESS=${VISTA_CLIENT_ACCESS:-disabled}
      - VISTA_DISABLE_TORRENTS=${VISTA_DISABLE_TORRENTS:-0}
      - VISTA_DISABLE_REMOTE=${VISTA_DISABLE_REMOTE:-0}
      - VISTA_TRUSTED_PROXIES=${VISTA_TRUSTED_PROXIES:-}
      - VISTA_ALLOWED_HOSTS=${VISTA_ALLOWED_HOSTS:-}
      - VISTA_SHARE_URL=${VISTA_SHARE_URL:-}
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

cd "$STACK_DIR"

# Si le conteneur vista tourne deja avec vista-runtime:local, un simple restart suffit (1 seconde) !
CURRENT_IMG="$(docker inspect -f '{{.Config.Image}}' vista 2>/dev/null || true)"
if [ "$CURRENT_IMG" = "vista-runtime:local" ]; then
  echo "[Vista] Redemarrage instantane du conteneur Vista..."
  docker restart vista
elif command -v casaos-cli >/dev/null 2>&1; then
  echo "[Vista] Enregistrement natif dans CasaOS (icone + port ${VISTA_PORT:-8080})..."
  docker compose down >/dev/null 2>&1 || true
  casaos-cli app-management uninstall vista >/dev/null 2>&1 || true
  if ! casaos-cli app-management install -f "$STACK_DIR/docker-compose.yml"; then
    docker compose up -d
  fi
else
  docker compose up -d
fi

LAN_IP="$(hostname -I 2>/dev/null | awk '{print $1}')"
[ -z "$LAN_IP" ] && LAN_IP="localhost"

echo ""
echo "===================================================="
echo "  Vista est a jour et actif en conteneur Docker !"
echo "  Interface web : http://${LAN_IP}:${VISTA_PORT:-8080}"
echo "  Configuration : $STACK_DIR/.env"
echo "  Securite      : assistant mot de passe au 1er acces"
echo "  Logs          : docker logs -f vista"
echo "  Mise a jour   : relancez cette commande (~2 sec !)"
echo "===================================================="
