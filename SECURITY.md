# Politique de sécurité — Vista

Vista est conçu comme une médiathèque 100 % locale et privée, destinée aussi bien aux PC Windows qu'aux serveurs Linux, NAS (OpenMediaVault, CasaOS, Debian/Ubuntu) et conteneurs Docker.

---

## Principes de sécurité (à partir de `v1.3.3`)

### 1. Authentification administrateur (`bcrypt`) & Protection anti-brute-force
- **Assistant de premier démarrage** : sur les installations serveur Linux, Docker et NAS, Vista propose dès la première ouverture de définir un mot de passe administrateur (avec option explicite *Plus tard / réseau privé*).
- **Pré-configuration Docker** : il est possible de définir un mot de passe initial via la variable d'environnement `VISTA_ADMIN_PASSWORD` (dans `.env` ou `docker-compose.yml`). Il est immédiatement haché en **`bcrypt`** dans `/data/config.json` et n'est jamais exposé par l'API (`/api/config`).
- **Sessions sécurisées** : cookies `HttpOnly; SameSite=Lax` signés en **HMAC-SHA256**, et jetons `X-Vista-Token` pour les clients Vista connectés par IP.
- **Anti-brute-force** : limitation stricte à **10 tentatives échouées par période de 5 minutes** par adresse IP (`HTTP 429 Too Many Requests`).

### 2. Zéro source tierce pré-embarquée & Privé par défaut
- **Aucune source pré-configurée** : aucun fichier `sources.json`, aucun indexeur ni aucune URL tierce n'est inclus dans les binaires, installateurs ou images Docker de Vista.
- **Accès réseau privé par défaut** : sur toute nouvelle installation, l'accès des clients Vista par IP est désactivé par défaut (`VISTA_CLIENT_ACCESS=disabled` / *Désactivé (privé)*). L'administrateur choisit explicitement s'il autorise la lecture seule (`read`) ou la lecture/écriture (`readwrite`), et peut consulter la liste en temps réel des adresses IP connectées.
- **Aucune télémétrie** : Vista ne collecte ni n'envoie aucune donnée personnelle ou liste de fichiers vers des serveurs tiers.

### 3. Isolation Docker & NAS
- **Exécution non-root** : le conteneur Docker démarre avec l'utilisateur défini par `PUID` / `PGID` (via `gosu`), jamais en root pour le processus applicatif.
- **Sandbox système de fichiers** : en environnement Docker, l'explorateur de dossiers (`/api/fs/list`) est strictement confiné aux volumes montés `/media`, `/downloads` et `/data`. Il est impossible de parcourir le reste du système hôte depuis l'interface web.
- **Volumes en lecture seule** : vous pouvez monter votre dossier multimédia avec `:ro` (`${MEDIA_PATH}:/media:ro`) si vous souhaitez garantir une lecture seule au niveau noyau.

### 4. Vérification d'intégrité des binaires (`SHA256SUMS.txt`)
- Chaque release officielle publiée sur [`256-kb/vista-app`](https://github.com/256-kb/vista-app/releases) inclut un fichier **`SHA256SUMS.txt`** contenant les empreintes SHA-256 de tous les binaires compilés directement par GitHub Actions (`vista.exe`, `Vista-Setup.exe`, `vista-linux-amd64`, `vista-linux-arm64`).
- Les scripts officiels `install-docker.sh` et `install-linux.sh` téléchargent et **vérifient automatiquement l'empreinte SHA-256** avant toute exécution ou mise à jour du binaire.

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
