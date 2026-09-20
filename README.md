# Alfresco Content Services — Community 26.2 (Docker Compose, production)

Bundle de déploiement **clé en main** pour une instance Alfresco Content Services
**Community Edition 26.2** conteneurisée, destinée à un serveur de production
Linux **en réseau interne (LAN)**, sans exposition Internet. Expose les APIs
REST Alfresco aux applications back-office du LAN.

- Aucune licence requise (édition Community).
- Images publiques, versions **épinglées** et vérifiées.
- Reverse proxy **Traefik** avec **TLS interne** (certificat auto-signé dédié,
  remplaçable par la PKI d'entreprise).
- Réseaux Docker isolés : seule l'API web est joignable sur le LAN.
- Secrets générés automatiquement, coffre de métadonnées (keystore) chiffré.
- Scripts d'exploitation : preflight, sauvegarde, restauration, mise à jour.

---

## 1. Architecture

```
                    LAN interne (443 / 80)
                            │
                    ┌───────▼────────┐
                    │  Traefik       │  TLS interne, routage, en-têtes de sécurité
                    │  (reverse proxy)│
                    └───────┬────────┘
              réseau "frontend" (LAN)
        ┌───────────┬───────┴────────┬─────────────┐
        ▼           ▼                ▼             ▼
   ┌─────────┐ ┌─────────┐   ┌────────────┐ ┌──────────────┐
   │ Share   │ │ ACA     │   │ Control    │ │ Alfresco     │
   │ /share  │ │/content │   │ Center     │ │ Repository   │
   └─────────┘ │ -app    │   │ /admin     │ │ /alfresco    │
               └─────────┘   └────────────┘ └──────┬───────┘
              réseau "backend" (interne, aucun accès Internet)
   ┌──────────┬─────────────┬──────────────┬────────┬─────────────┐
   ▼          ▼             ▼              ▼        ▼             ▼
┌────────┐┌──────────┐ ┌────────────┐ ┌─────────┐┌───────────┐┌──────────┐
│Postgres││Elastic   │ │Transform   │ │ActiveMQ ││Batch      ││ (Kibana) │
│  17    ││Search 8  │ │Engine AIO  │ │  6.2    ││Indexing   ││ option   │
└────────┘└──────────┘ └────────────┘ └─────────┘└───────────┘└──────────┘
```

| Service            | Rôle                                    | Image (tag)                                                   |
|--------------------|-----------------------------------------|---------------------------------------------------------------|
| `traefik`          | Reverse proxy + TLS                     | `docker.io/traefik:3.6`                                       |
| `alfresco`         | Référentiel ACS (Repository)            | `docker.io/alfresco/alfresco-content-repository-community:26.2.0` |
| `share`            | UI classique                            | `docker.io/alfresco/alfresco-share:26.2.2`                    |
| `content-app`      | UI moderne (ACA)                        | `docker.io/alfresco/alfresco-content-app:8.0.0`               |
| `control-center`   | Console d'administration                | `quay.io/alfresco/alfresco-control-center:11.0.0`             |
| `transform-core-aio`| Transformations (PDF, texte, images…)  | `docker.io/alfresco/alfresco-transform-core-aio:5.4.4`        |
| `activemq`         | Bus de messages (event2 / transforms)   | `docker.io/alfresco/alfresco-activemq:6.2.9-jre17-rockylinux8`|
| `postgres`         | Base de données (métadonnées)           | `docker.io/postgres:17.9`                                     |
| `elasticsearch`    | Moteur d'indexation plein texte        | `docker.io/elasticsearch:8.17.10`                             |
| `batch-indexing`   | Indexeur (alimente Elasticsearch)       | `docker.io/alfresco/alfresco-elasticsearch-batch-indexing:5.8.0` |
| `kibana` (option)  | Exploration des index (profil)          | `docker.io/kibana:8.17.10`                                    |

> Base de référence : `Alfresco/acs-deployment` (community-compose) et
> `Alfresco/alfresco-docker-installer`. Copie locale dans `vendor/reference/`.

---

## 2. Prérequis

### Serveur (production)

| Ressource | Minimum | Recommandé |
|-----------|---------|------------|
| CPU       | 4 vCPU  | 8 vCPU     |
| RAM       | 8 Gio   | 16 Gio     |
| Disque    | 50 Gio SSD | 200 Gio+ SSD (le content store grossit) |
| OS        | Linux x86_64/arm64, Docker Engine 26+ | Debian 12 / Ubuntu 24.04 LTS / RHEL 9 |

- Ports **80** et **443** libres sur l'interface LAN du serveur (accès des postes/back-office).
- Un **nom interne** (ex. `alfresco.intra.local`) résolu par le DNS interne, **ou** simplement l'**IP LAN** du serveur.
- Kernel : `vm.max_map_count = 262144` (requis par Elasticsearch — appliqué par le script d'installation).

### Poste de déploiement

- `git` / copie du dossier, `scp`/`rsync`, un accès SSH au serveur.

---

## 3. Démarrage rapide

> Toutes les commandes s'exécutent depuis la racine du projet.

```bash
# 0. Copier le dossier sur le serveur (depuis le poste, PAS depuis le serveur)
scp -r ./alfresco user@serveur:/opt/alfresco

# --- Sur le serveur ---
cd /opt/alfresco
chmod +x scripts/*.sh scripts/lib/*.sh     # si copie via scp/clé USB

# 1. Installer Docker (une seule fois, si absent)
sudo ./scripts/00-install-docker.sh

# 2. Générer .env + secrets + keystore + certificat TLS interne
#    -> demandera le nom interne (FQDN) ou l'IP LAN
./scripts/02-generate-secrets.sh alfresco.intra.local

# 3. Vérifier l'hôte (RAM, disque, ports, kernel…)
./scripts/01-preflight.sh

# 4. Télécharger les images
./scripts/03-pull-images.sh

# 5. Démarrer
./scripts/04-start.sh
#    (ou : make start)

# 6. Suivre le démarrage (premier boot : plusieurs minutes)
docker compose logs -f alfresco
./scripts/06-status.sh
```

**Note importante sur le mot de passe admin** : le mot de passe admin
(`ALFRESCO_ADMIN_PASSWORD`) est appliqué **uniquement au premier démarrage sur
une base vide**. Il est stocké sous forme de **hash NTLM (MD4)** — c'est
`ALFRESCO_ADMIN_PASSWORD_HASH`, calculé automatiquement par
`02-generate-secrets.sh` (la propriété `alfresco_user_store.adminpassword`
attend le hash, pas le clair). Le script affiche le mot de passe en clair une
fois et le stocke dans `.env`.

### Accès

| Interface          | URL |
|--------------------|-----|
| UI moderne (ACA)   | `https://<domaine>/content-app/` |
| UI classique Share | `https://<domaine>/share/` |
| Console admin      | `https://<domaine>/admin/` (ou `/control-center/`) |
| API REST Alfresco  | `https://<domaine>/alfresco/api/-default-/public/alfresco/versions/1/` |
| API Explorer       | `https://<domaine>/alfresco/api-explorer` |

Identifiant par défaut : **admin** / le mot de passe généré.

### Accès API pour le back-office (LAN)

Le back-office appelle les APIs REST via le reverse proxy, en HTTP Basic ou par ticket :

| Usage | URL |
|-------|-----|
| Découverte de l'API | `https://<host>/alfresco/api/-default-/public/alfresco/versions/1/` |
| Authentification (ticket) | `POST https://<host>/alfresco/api/-default-/public/authentication/versions/1/tickets` |
| Exemple de test | `curl -k -u admin:<pwd> https://<host>/alfresco/api/-default-/public/alfresco/versions/1/nodes/-root-/children` |

- Créer un **compte de service dédié** (pas `admin`) et un site/dossier réservé au back-office.
- CSRF est **désactivé par défaut** (`ALFRESCO_CSRF_ENABLED=false`) car les appels
  serveur-à-serveur n'envoient pas d'en-tête `Origin`/`Referer`. Le repasser à
  `true` si seuls des navigateurs consomment l'API.
- Certificat auto-signé : **importer `config/traefik/certs/server.crt`** dans le
  truststore du back-office, ou remplacer par un certificat de la PKI interne
  (voir §5).

---

## 4. Fichiers du projet

```
alfresco/
├── docker-compose.yml          # Stack complète (11 services)
├── .env.example                # Modèle de configuration (copié en .env)
├── .env                        # Secrets réels (généré, jamais commité)
├── Makefile                    # Raccourcis (make start, make backup…)
├── config/
│   ├── alfresco/
│   │   ├── keystore/keystore    # Coffre PKCS12/AES des métadonnées (généré)
│   │   └── extension/           # Surcharges de config / ressources custom
│   └── traefik/
│       ├── certs/server.crt|key # Certificat TLS interne (généré)
│       └── dynamic/tls.yml      # Certificat par défaut de Traefik (généré)
├── scripts/
│   ├── lib/common.sh            # Fonctions partagées
│   ├── 00-install-docker.sh     # Installation Docker Engine + Compose
│   ├── 01-preflight.sh          # Contrôles avant démarrage
│   ├── 02-generate-secrets.sh   # Secrets + keystore + certificat TLS
│   ├── 03-pull-images.sh        # Pull (+ export offline avec --save)
│   ├── 04-start.sh              # Démarrage
│   ├── 05-stop.sh               # Arrêt (volumes conservés)
│   ├── 06-status.sh             # État, santé, endpoints, logs d'erreurs
│   ├── 07-backup.sh             # Sauvegarde (--offline pour cohérence)
│   ├── 08-restore.sh            # Restauration
│   ├── 09-upgrade.sh            # Sauvegarde + pull + recréation
│   ├── 10-generate-cert.sh      # Certificat auto-signé (LAN)
│   └── images.txt               # Liste des images épinglées
├── vendor/
│   ├── get-docker.sh            # Script officiel d'installation Docker
│   ├── docker-compose-linux-*   # Binaires Compose v2 (x86_64 / aarch64)
│   └── reference/               # Compose officiels Alfresco (traçabilité)
└── backups/                     # Sauvegardes (créé à la volée)
```

---

## 5. Sécurité (règles de l'art appliquées)

- **TLS interne** : redirection HTTP→HTTPS permanente (301), certificat
  auto-signé dédié au host interne (remplaçable par la PKI d'entreprise).
- **Isolation réseau** : seule Traefik publie des ports (LAN). Postgres,
  Elasticsearch, ActiveMQ et Transform sont sur un réseau Docker
  `internal` **sans accès Internet ni exposition hôte**.
- **Secrets** : générés aléatoirement (28+ caractères), stockés dans `.env`
  en `chmod 600`, jamais dans le compose ni dans Git.
- **Coffre de métadonnées** : keystore **PKCS12 / AES-256** propre au
  déploiement (l'algorithme DES/JCEKS par défaut, obsolète, est remplacé).
- **CSRF** : désactivé par défaut pour les appels API server-à-serveur
  (`ALFRESCO_CSRF_ENABLED=false`) ; à activer si seuls des navigateurs
  consomment l'API.
- **En-têtes de sécurité** : HSTS 1 an, `X-Content-Type-Options: nosniff`,
  `Referrer-Policy`.
- **Rotation des logs** : driver `json-file` limité à 10 Mo × 5 par conteneur.
- **Moindre privilège** : `no-new-privileges` sur Traefik, healthchecks stricts,
  `restart: unless-stopped`.

### Durcissements optionnels (à envisager)

1. **Remplacer le certificat auto-signé** par un certificat de la PKI interne :
   écraser `config/traefik/certs/server.crt` et `server.key`, puis
   `docker compose restart traefik`.
2. **Activer la sécurité Elasticsearch** (`xpack.security.enabled=true` +
   certificats) puis configurer `batch-indexing` avec des credentials. Le
   réseau interne limite déjà l'exposition.
3. **Restreindre `/alfresco/api`** aux seules IP du back-office via un middleware
   Traefik `ipAllowList`, ou ajouter une authentification (SAML/OIDC).
4. **Firewall** : n'autoriser que 22/80/443, et le 443/80 seulement depuis les
   VLAN applicatifs concernés.
5. **Activer CSRF** (`ALFRESCO_CSRF_ENABLED=true`) si aucun client
   non-navigateur n'appelle l'API.

---

## 6. Exploitation

```bash
make status                    # état + santé + endpoints + erreurs récentes
make logs                      # logs du repository
make backup                    # sauvegarde à chaud (sans coupure)
make backup-offline            # sauvegarde cohérente (arrêt bref du repo)
make upgrade                   # sauvegarde + pull + recréation
./scripts/08-restore.sh backups/20260101-120000   # restauration
```

### Sauvegarde / restauration

`07-backup.sh` capture dans `backups/<horodatage>/` :

- `alfresco.dump` — dump PostgreSQL (format `-Fc`, restauration via `pg_restore`)
- `alf_data.tar.gz` — le content store (fichiers binaires)
- `config.tar.gz` — configuration
- `env.backup` — le fichier `.env` (contient les secrets → **chiffrer ce backup**)
- `MANIFEST.txt` — versions et date

L'index Elasticsearch n'est **pas** sauvegardé : il se reconstruit depuis le
repository (service `batch-indexing`). La vérité = base + content store + keystore.

#### Emplacement des données

| Donnée | Emplacement |
|--------|-------------|
| Documents (contenu) | volume `alfresco_alfdata` → `/var/lib/docker/volumes/alfresco_alfdata/_data` |
| Métadonnées | volume `alfresco_pgdata` (PostgreSQL) |
| Coffre de chiffrement | `config/alfresco/keystore/keystore` (bind) |
| Index de recherche | volume `alfresco_esdata` (reconstructible) |
| Secrets | `.env` |

#### Sauvegarde automatique (installée)

Une tâche **cron** est en place (`/etc/cron.d/alfresco-backup`) : chaque nuit à
**02:00**, sauvegarde cohérente (`--offline`) puis copie externe. Le log est
dans `/var/log/alfresco-backup.log` (rotation via logrotate).

#### Externalisation

Les sauvegardes locales sont sur le **même disque** que les données : ce n'est
pas une vraie sauvegarde. La copie externe est configurée dans `.env` :

```ini
BACKUP_REMOTE=/mnt/backup-dsi/alfresco
BACKUP_REMOTE_MOUNT=/mnt/backup-dsi
```

Le cron appelle `11-sync-backup.sh` après chaque sauvegarde. Si le partage
n'est pas monté, la copie est **refusée** (garde-fou `BACKUP_REMOTE_MOUNT`).
Si `BACKUP_REMOTE` est vide, la copie externe est simplement ignorée.

##### Partage Windows (CIFS/SMB) — `\\SRVIVRY2\shares3\DSI\_BACKUP`

Le partage est monté sur `/mnt/backup-dsi` via `/etc/fstab` :

```
//SRVIVRY2/shares3/DSI/_BACKUP /mnt/backup-dsi cifs credentials=/etc/alfresco-cifs.cred,vers=3.0,iocharset=utf8,uid=0,gid=0,file_mode=0644,dir_mode=0755,_netdev,nofail 0 0
```

**Identifiants SMB : `/etc/alfresco-cifs.cred`** (chmod 600, hors dépôt) :

```ini
username=<utilisateur>
domain=<domaine>
password=<mot de passe>
```

Pour **changer le mot de passe** (ex. fin d'un compte temporaire) :

```bash
nano /etc/alfresco-cifs.cred          # éditer username/domain/password
umount /mnt/backup-dsi && mount /mnt/backup-dsi   # recharger
make sync-backup                       # vérifier
```

> Alternative SSH/rsync : `BACKUP_REMOTE=user@hote:/chemin` + clé SSH
> (`ssh-copy-id`). Le montage CIFS reste la méthode utilisée ici.

### Mise à jour

1. Sauvegarder (`make backup-offline`).
2. Modifier les variables `*_TAG` dans `.env` (lire les notes de version !).
3. `make upgrade` puis `make status`.

Les migrations de base Alfresco appliquent automatiquement les scripts de
schéma au démarrage. **Ne jamais revenir en arrière** de version sans
restaurer une sauvegarde antérieure.

### Kibana (exploration des index)

```bash
docker compose --profile observability up -d
# Kibana n'est pas exposé publiquement. Accès via tunnel :
ssh -L 5601:kibana:5601 user@serveur   # puis http://localhost:5601
```

---

## 7. Déploiement hors-ligne (air-gapped)

Sur une machine connectée disposant de Docker, produire une archive d'images :

```bash
./scripts/03-pull-images.sh --save alfresco-images.tar
```

Copier `alfresco-images.tar` + le dossier projet sur le serveur isolé, puis :

```bash
docker load -i alfresco-images.tar
cp vendor/docker-compose-linux-x86_64 /usr/local/bin/docker-compose
chmod +x /usr/local/bin/docker-compose
```

`vendor/` contient déjà : le script d'installation Docker (`get-docker.sh`) et
les binaires Compose v2 pour `x86_64` et `aarch64`.

> Le déploiement étant **interne**, aucun accès Internet n'est nécessaire au
> runtime : le certificat TLS est auto-signé (ou fourni par votre PKI). C'est
> donc compatible air-gapped par conception.

---

## 8. Personnalisation

### Propriétés Alfresco supplémentaires

Les options JVM `-D...` se modifient dans `docker-compose.yml` (section
`alfresco.environment.JAVA_OPTS`). Pour des propriétés dans
`alfresco-global.properties`, déposez un fichier dans
`config/alfresco/extension/` (monté dans le classpath du repository).

### Modules / AMPs

Les AMPs ne s'installent pas à chaud : créez une image dérivée à partir de
`docker.io/alfresco/alfresco-content-repository-community:26.2.0` (ou Share),
ajoutez les AMPs puis référencez votre image dans le compose. Voir
`Alfresco/alfresco-dockerfiles-bakery`.

### Ressources

Ajustez `ALFRESCO_MEM_LIMIT`, `*_CPUS`, `ELASTICSEARCH_JAVA_OPTS`,
`POSTGRES_SHARED_BUFFERS`… dans `.env` puis `docker compose up -d`.

---

## 9. Dépannage

| Symptôme | Piste |
|----------|-------|
| `alfresco` reste *starting* | Premier boot long ; `docker compose logs -f alfresco`. Vérifier keystore + certificat (`01-preflight.sh`). |
| Avertissement certificat TLS | Normal avec un auto-signé : importer `config/traefik/certs/server.crt` côté client, ou fournir un certificat PKI. |
| Erreur Traefik au démarrage | Vérifier `config/traefik/dynamic/tls.yml` et la présence de `config/traefik/certs/server.{crt,key}`. |
| `batch-indexing` *unhealthy* | Vérifier Elasticsearch (`docker compose logs elasticsearch`) et `vm.max_map_count`. |
| Admin password non appliqué | La base n'était pas vide (mot de passe déjà défini). Changer via la console admin ou la base. |
| API back-office renvoie 403 | CSRF actif alors que le client n'envoie pas `Origin`/`Referer` → mettre `ALFRESCO_CSRF_ENABLED=false` et redémarrer `alfresco`. |
| Erreur `vm.max_map_count too low` | `sudo sysctl -w vm.max_map_count=262144` puis redémarrer. |

Diagnostic complet : `make status`, puis `docker compose logs -f <service>`.

---

## 10. Licence & support

- Alfresco Content Services **Community Edition** : LGPL v3 (pas de support
  commercial). La branche Enterprise nécessite une licence et l'accès au
  registre `quay.io` privé (non couvert ici).
- Composants tiers : PostgreSQL, Elasticsearch (Elastic License / SSPL —
  vérifier la conformité d'usage), Traefik (MIT), ActiveMQ (Apache 2.0).

---

## 11. Intégration GED — VibeDélib

Un **site Alfresco dédié** reçoit les documents archivés par l'application
VibeDélib (archivage des séances : convocations, dossiers, PV, registre…).

| Élément | Valeur |
|---------|--------|
| Site | `VibeDelib` (visibilité PUBLIC) |
| Racine GED | `/Sites/VibeDelib/documentLibrary` |
| Compte de service | `delib` — rôle **SiteContributor** |
| Auth API | HTTP Basic sur l'API REST publique v1 |
| Nœud documentLibrary | `73eaf1df-9ac2-45f5-aaf1-df9ac205f5c5` |

> `delib` est un utilisateur de repository classique (pas administrateur).
> Son mot de passe est celui fourni à la création ; il n'est **pas** stocké
> dans ce dépôt.

### Paramétrage côté VibeDélib (Paramétrages / GED)

| Champ de l'écran | Valeur |
|------------------|--------|
| Mode | `Alfresco` |
| URL du serveur Alfresco | `https://10.103.130.106/` |
| Compte technique | `delib` |
| Mot de passe | *mot de passe du compte `delib`* |
| Dossier racine | `/Sites/VibeDelib/documentLibrary` |
| Archivage actif | activé (auto à la clôture selon le besoin) |

### Pourquoi `documentLibrary` et pas `/Sites/VibeDelib`

`/Sites/<id>` est la **racine du site** : elle héberge `documentLibrary` mais
aussi `wiki`, `blog`, `discussions`, `dataLists`… La **bibliothèque
documentaire** (`/Sites/<id>/documentLibrary`) est l'emplacement prévu pour les
documents : droits par rôle (`SiteContributor`, `SiteConsumer`…), versioning et
indexation de recherche y sont définis. C'est donc la bonne pratique.

### Rôle du compte technique

`SiteContributor` = créer dossiers et documents, déposer de nouvelles versions,
sans administration ni suppression du contenu des autres. Suffisant et
least-privilege pour l'archivage. (`SiteCollaborator` si l'app doit aussi
supprimer/modifier du contenu produit par d'autres ; `SiteManager` à éviter.)

### Vérifier rapidement

```bash
# Découverte + résolution de la racine (authentification Basic)
curl -k -u delib:'<mot de passe>' https://10.103.130.106/alfresco/api/discovery
curl -k -u delib:'<mot de passe>' \
  'https://10.103.130.106/alfresco/api/-default-/public/alfresco/versions/1/nodes/-root-?relativePath=Sites/VibeDelib/documentLibrary&fields=id,name,isFolder'
```

---

## 12. Publication via Nginx Proxy Manager (NPM)

Architecture retenue : le DNS pointe vers **NPM**, qui termine le TLS avec le
certificat de la ville et relaie vers le Traefik d'Alfresco.

```
client → alfresco.ivry.local (DNS → NPM) → NPM (TLS cert ville)
       → https://10.103.130.106:443 (Traefik, cert auto-signé) → Alfresco
```

### DNS
`alfresco.ivry.local` (A) → **IP de l'hôte NPM** (comme les autres `*.ivry.local`).

### Proxy Host NPM

| Champ | Valeur |
|-------|--------|
| Domain Names | `alfresco.ivry.local` |
| Scheme | `https` |
| Forward Hostname / IP | `10.103.130.106` |
| Forward Port | `443` |
| Websockets Support | ON |
| Block Common Exploits | ON |
| Cache Assets | OFF |
| SSL Certificate | certificat ville (ou wildcard `*.ivry.local`) |
| Force SSL / HTTP2 | ON |
| **SSL Verify** | **OFF** (Traefik présente un certificat auto-signé) |

Onglet **Advanced** :
```nginx
client_max_body_size 5g;
proxy_read_timeout 600s;
proxy_send_timeout 600s;
proxy_connect_timeout 600s;
proxy_request_buffering off;
```

> Scheme **https** obligatoire : le Traefik d'Alfresco redirige HTTP→HTTPS ;
> relayer en http provoquerait une boucle. `SSL Verify` OFF sinon 502.

### Côté Alfresco (déjà configuré)

- `.env` : `DOMAIN=alfresco.ivry.local` + `HOST_IP=10.103.130.106`.
- Traefik accepte **les deux hosts** (nom DNS **et** IP) — la migration est
  transparente, `https://10.103.130.106/` continue de fonctionner.
- Certificat auto-signé régénéré avec `SAN = DNS:alfresco.ivry.local, DNS:alfresco, IP:10.103.130.106`.

Une fois NPM en place, basculer l'URL de VibeDélib sur
`https://alfresco.ivry.local/` (Paramétrages / GED).

