# Politique de sécurité — Vista

Vista est conçu comme une médiathèque 100 % locale et privée, destinée aussi bien aux PC Windows qu'aux serveurs Linux, NAS (OpenMediaVault, CasaOS, Debian/Ubuntu) et conteneurs Docker.

---

## Principes de sécurité (`v1.3.8+`)

### 1. Authentification administrateur & Invité (`bcrypt`), jetons scopés & Anti-brute-force
- **Assistant de premier démarrage** : sur les installations serveur Linux, Docker et NAS, Vista propose dès la première ouverture de définir un mot de passe administrateur (avec option explicite *Plus tard / réseau privé*).
- **Pré-configuration Docker & permissions `0600`** : il est possible de définir un mot de passe admin initial (`VISTA_ADMIN_PASSWORD`) et un mot de passe **Invité en lecture seule** (`VISTA_GUEST_PASSWORD`). Ils sont immédiatement hachés en **`bcrypt`** dans `/data/config.json` et ne sont jamais exposés par l'API (`/api/config`). Tous les fichiers de données (`config.json`, `vista.db`, `sources.json`, `vista.log`) sont créés et maintenus en **`0600`** (lisibles uniquement par leur propriétaire).
- **Jetons signés HMAC-SHA256 à périmètre limité** :
  - `admin` : session complète pour l'interface web d'administration (cookie `HttpOnly`, `SameSite=None; Secure; Partitioned` en HTTPS/tunnel).
  - `guest` : compte **Invité en lecture seule** séparé de l'administrateur, limité exclusivement à la navigation et à la lecture vidéo (réglages, dossiers, scan, suppression et téléchargements bloqués en `403` et masqués dans l'interface).
  - `client` : jeton restreint pour les clients Vista par IP, incapable d'escalader vers les routes d'administration.
  - `stream:<id>` : jeton temporaire (24 h) limité exclusivement au flux vidéo `/stream/<id>` (utilisé par *Copier le lien*, avec message explicite après expiration).
- **Anti-brute-force résistant à l'usurpation d'IP** : limitation stricte à **10 tentatives échouées par période de 5 minutes** (`HTTP 429`) sur la connexion et le changement de mot de passe. Les en-têtes `X-Forwarded-For` / `CF-Connecting-IP` / `X-Real-IP` sont **ignorés** sauf s'ils proviennent de `127.0.0.1`/`::1` ou d'un proxy explicitement déclaré via `VISTA_TRUSTED_PROXIES` (IP ou CIDR séparés par virgules), et `X-Forwarded-For` est lu **de droite à gauche** pour retenir la première adresse hors proxy déclaré.
- **Accès distant protégé** : l'activation du tunnel distant (`POST /api/remote/start`) est **refusée (`HTTP 403`)** tant qu'aucun mot de passe administrateur n'est défini.

### 2. Protection réseau, CORS/CSRF, DNS rebinding & DLNA strictement local
- **CORS / Anti-CSRF & Anti-DNS rebinding** : l'API (`/api/*`) bloque les requêtes provenant de sites web externes malveillants (`Origin` limité à l'hôte local, au LAN privé, à `256kb.xyz` et aux tunnels `*.trycloudflare.com`) ainsi que les en-têtes `Host` inconnus (protection DNS rebinding ; domaines personnalisés déclarables via `VISTA_ALLOWED_HOSTS`).
- **DLNA limité au réseau local** : les routes UPnP/DLNA (`/dlna/*`) et les accès TV/décodeur ne sont autorisés que depuis une connexion directe sur le réseau local privé, jamais via un tunnel distant ou un reverse proxy.
- **Zéro source tierce pré-embarquée & Privé par défaut** : aucun fichier `sources.json`, aucun indexeur ni aucune URL tierce n'est inclus dans les binaires, installateurs ou images Docker. L'accès des clients Vista par IP est désactivé par défaut (`VISTA_CLIENT_ACCESS=disabled`). Les clients réseau ne peuvent jamais installer ou modifier des sources de recherche (`.py`).
- **Aucune télémétrie** : Vista ne collecte ni n'envoie aucune donnée personnelle ou liste de fichiers vers des serveurs tiers.

### 3. Isolation Docker, NAS & Modules désactivables
- **Exécution non-root** : le conteneur Docker démarre avec l'utilisateur défini par `PUID` / `PGID` (via `gosu`), jamais en root pour le processus applicatif.
- **Sandbox système de fichiers résistante aux liens symboliques** : en environnement Docker, l'explorateur de dossiers (`/api/fs/list`), la configuration (`/api/config`) et le scanner résolvent les liens symboliques (`EvalSymlinks`) et refusent tout chemin sortant de `/media`, `/downloads` et `/data`.
- **Désactivation complète par variable d'environnement** :
  - `VISTA_DISABLE_TORRENTS=1` : désactive totalement le client BitTorrent, la recherche et les sources (routes bloquées en `403`, onglet masqué).
  - `VISTA_DISABLE_REMOTE=1` : désactive totalement le module d'accès à distance / tunnel Cloudflare (`403`).
- **Volumes en lecture seule** : vous pouvez monter votre dossier multimédia avec `:ro` (`${MEDIA_PATH}:/media:ro`) si vous souhaitez garantir une lecture seule au niveau noyau.

### 4. Vérification d'intégrité des binaires (`SHA256SUMS.txt`)
- Le code source de Vista est maintenu dans un dépôt privé (`256-kb/vista`) et compilé automatiquement par GitHub Actions (`CGO_ENABLED=0`, `-trimpath`, `-buildvcs=false`).
- Chaque release officielle publiée sur [`256-kb/vista-app`](https://github.com/256-kb/vista-app/releases) inclut un fichier **`SHA256SUMS.txt`** contenant les empreintes SHA-256 de tous les binaires (`vista.exe`, `Vista-Setup.exe`, `vista-linux-amd64`, `vista-linux-arm64`), vérifiées automatiquement lors de la publication.
- Les scripts officiels `install-docker.sh` et `install-linux.sh` **ainsi que le moteur de mise à jour intégré sous Windows (`vista.exe`)** téléchargent et vérifient automatiquement l'empreinte SHA-256 avant toute exécution ou remplacement du binaire.

Pour vérifier manuellement un binaire téléchargé :

```bash
curl -fsSLO https://github.com/256-kb/vista-app/releases/latest/download/SHA256SUMS.txt
sha256sum -c --ignore-missing SHA256SUMS.txt
```

---

## Signaler une vulnérabilité / Reporting a Vulnerability

Si vous découvrez une faille de sécurité dans Vista :

1. **Ne publiez pas d'exploit public** avant qu'un correctif soit disponible.
2. Signalez le problème en privé via l'onglet **Security → Advisories** du dépôt [`256-kb/vista-app`](https://github.com/256-kb/vista-app/security) ou ouvrez un ticket décrivant les étapes de reproduction et la version concernée.
3. Les versions supportées reçoivent des correctifs rapides en priorité sur la dernière release stable (`v1.3.x`).

| Version | Support sécurité |
| --- | --- |
| `v1.3.x` (dernière) | ✅ Supportée |
| `< v1.3.0` | ❌ Mettre à jour vers la dernière version |
