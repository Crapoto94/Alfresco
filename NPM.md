# NPM — Publication d'Alfresco (alfresco.ivry.local)

Fiche de configuration pour **Nginx Proxy Manager**.
NPM termine le TLS avec le certificat de la ville et relaie vers le Traefik
d'Alfresco (certificat auto-signé).

```
client → alfresco.ivry.local (DNS → NPM) → NPM (TLS cert ville)
       → https://10.103.130.106:443 (Traefik auto-signé) → Alfresco
```

---

## 1. DNS

| Type | Nom | Valeur |
|------|-----|--------|
| A | `alfresco.ivry.local` | **IP de l'hôte NPM** (comme les autres `*.ivry.local`) |

> Ne pas pointer vers `10.103.130.106` (le serveur Alfresco) : le trafic doit
> passer par NPM pour bénéficier du certificat ville.

---

## 2. Proxy Host (Hosts → Proxy Hosts → Add Proxy Host)

### Onglet « Details »

| Champ | Valeur |
|-------|--------|
| Domain Names | `alfresco.ivry.local` |
| Scheme | **`https`** |
| Forward Hostname / IP | `10.103.130.106` |
| Forward Port | **`443`** |
| Cache Assets | OFF |
| Block Common Exploits | **ON** |
| Websockets Support | **ON** |

### Onglet « SSL »

| Champ | Valeur |
|-------|--------|
| SSL Certificate | certificat **ville** (ou wildcard `*.ivry.local`) |
| Force SSL | **ON** |
| HTTP/2 Support | ON |
| HSTS Enabled | ON (optionnel) |
| **SSL Verify / Verify SSL Certificate** | **OFF** |

### Onglet « Advanced »

```nginx
client_max_body_size 5g;
proxy_read_timeout 600s;
proxy_send_timeout 600s;
proxy_connect_timeout 600s;
proxy_request_buffering off;
```

---

## 3. Points d'attention

- **Scheme = `https`** (pas http) : le Traefik d'Alfresco redirige HTTP → HTTPS.
  Un relais en http provoquerait une **boucle de redirection**.
- **SSL Verify = OFF** : le backend Alfresco présente un certificat
  auto-signé ; sinon NPM renvoie **502 Bad Gateway**.
- **Websockets ON** : nécessaire pour Alfresco Share et la Content App.
- **`client_max_body_size`** élevé : les dépôts de documents peuvent être
  volumineux (5 Go).

---

## 4. Côté Alfresco (déjà en place)

| Élément | Valeur |
|---------|--------|
| Serveur / Traefik | `https://10.103.130.106/` (auto-signé) |
| Hosts acceptés par Traefik | `alfresco.ivry.local` **et** `10.103.130.106` |
| Certificat | `SAN = DNS:alfresco.ivry.local, DNS:alfresco, IP:10.103.130.106` |
| URL VibeDélib (GED) | `https://alfresco.ivry.local/` |
| Compte technique | `delib` (SiteContributor) |
| Dossier racine GED | `/Sites/VibeDelib/documentLibrary` |

> La bascule est transparente : `https://10.103.130.106/` continue de
> fonctionner même après activation de NPM.

---

## 5. Vérification

Depuis un poste du réseau, une fois le DNS et le Proxy Host en place :

```bash
# Résolution
nslookup alfresco.ivry.local

# UI (doit répondre 200/302, certificat ville valide, sans -k)
curl -I https://alfresco.ivry.local/alfresco/
curl -I https://alfresco.ivry.local/share/
curl -I https://alfresco.ivry.local/content-app/
curl -I https://alfresco.ivry.local/admin/

# API (compte technique)
curl -u delib:'<mot de passe>' https://alfresco.ivry.local/alfresco/api/discovery
```

Attendu : code `200` (ou `302` pour `/share/`) et aucun avertissement de
certificat (le certificat ville est reconnu).
