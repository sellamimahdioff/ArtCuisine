# Déploiement — Vercel (site + API) + Supabase (base de données)

```
Navigateur ──► Vercel "web"  (site React, /admin)
                  │  /api/*  (réécriture : même domaine → cookies admin OK)
                  ▼
              Vercel "api"  (fonction serverless Express, région Paris cdg1)
                  │  SQL via le pooler Supabase (port 6543, SSL)
                  ▼
              Supabase Postgres (Paris) — données + photos (bytea)
```

Deux projets Vercel pour un seul dépôt GitHub : `web` (dossier `web/`) et `api` (dossier `api/`).

## Avant de commencer
- Comptes : GitHub, Supabase, Vercel. Git installé (`git --version`).
- **Coûts / conditions à vérifier avant de lancer un vrai commerce :**
  - Vercel *Hobby* est réservé à un usage personnel non commercial (conditions Vercel) → un commerce relève du plan *Pro*.
  - Supabase *Free* : projet mis en pause après environ 1 semaine sans activité, 500 Mo de base, pas de sauvegardes quotidiennes (réservées aux plans payants). Le cron quotidien `/api/health` fourni limite le risque de pause, sans le garantir.

## 1. Supabase (base de données)
1. supabase.com → **New project** : nom `arts-cuisine`, région **West EU (Paris)**, mot de passe de base **alphanumérique** (sans `@ : / ? #`), à noter.
2. **SQL Editor → New query** : coller tout `db/supabase/setup.sql` → **Run**. (Tables, index, photos et sécurité RLS.)
3. Nouvelle requête : coller `db/02-seed.sql` → **Run** (données de démo, facultatif).
4. **Table Editor** : 11 tables, chacune avec le badge « RLS enabled ».
5. Bouton **Connect** → **Transaction pooler** → copier l'URI (port **6543**) et remplacer `[YOUR-PASSWORD]`.
   - Ne pas utiliser « Direct connection » : elle est en IPv6, Vercel ne peut pas s'y connecter.
   - L'utilisateur doit être de la forme `postgres.<ref>`.

## 2. Créer le compte admin dans Supabase (depuis ton PC)
```powershell
cd api
$env:DATABASE_URL="postgresql://postgres.xxxx:MOTDEPASSE@aws-0-eu-west-3.pooler.supabase.com:6543/postgres"
$env:DATABASE_SSL="true"
node scripts/create-admin.js ameni@exemple.tn "MotDePasseSolide123" owner
Remove-Item Env:DATABASE_URL, Env:DATABASE_SSL
```
Vérifier : Table Editor → `admin_users` contient 1 ligne.

## 3. GitHub
```powershell
cd ..                      # racine du projet (contient api/ et web/)
git init
git add .
git status                 # vérifier : aucun fichier .env dans la liste
git commit -m "Arts Cuisine"
git branch -M main
git remote add origin https://github.com/TON-COMPTE/arts-cuisine.git   # dépôt PRIVÉ créé sur github.com
git push -u origin main
```

## 4. Vercel — projet « api »
1. Vercel → **Add New → Project** → importer le dépôt.
2. **Root Directory** : `api` · **Framework Preset** : **Other** · laisser Build/Output par défaut.
3. **Environment Variables** :

| Nom | Valeur |
|---|---|
| `DATABASE_URL` | URI du pooler Supabase (étape 1.5) |
| `DATABASE_SSL` | `true` |
| `JWT_SECRET` | généré par `node -e "console.log(require('crypto').randomBytes(48).toString('hex'))"` |

4. **Deploy**, puis ouvrir `https://<projet-api>.vercel.app/api/health` → `{"ok":true}`.
   - Si une page de connexion Vercel s'affiche : **Settings → Deployment Protection** → désactiver pour ce projet.

## 5. Vercel — projet « web »
1. Éditer `web/vercel.json` : remplacer `https://REMPLACER-PAR-VOTRE-API.vercel.app` par l'URL réelle de l'API.
2. `git add . ; git commit -m "URL API" ; git push`
3. Vercel → **Add New → Project** → même dépôt → **Root Directory** : `web` · preset **Vite** (détecté) · aucune variable.
4. **Deploy**, puis ouvrir le site : le catalogue doit s'afficher.

## 6. Finaliser
1. Projet **api** → Settings → Environment Variables → ajouter `CORS_ORIGIN` = URL du site web → **Redeploy**.
2. `https://<site>/admin` → connexion → **Paramètres** : numéro WhatsApp réel (`216XXXXXXXX`).
3. Ajouter les produits et les photos (Admin → Produits), ou import en masse en local :
   `DATABASE_URL`/`DATABASE_SSL` comme à l'étape 2, puis `node scripts/import-images.js ..\mes-photos`.
4. **Test complet depuis un téléphone** : commande → WhatsApp → vérifier la commande dans l'admin.

## 7. Domaine personnalisé (facultatif)
Projet **web** → Settings → Domains → ajouter le domaine, créer les enregistrements DNS indiqués, puis mettre à jour `CORS_ORIGIN` (projet api) et redéployer.

## Mises à jour ensuite
```powershell
git add . ; git commit -m "modif" ; git push     # Vercel redéploie tout seul
```
Après le changement d'une variable d'environnement : **Redeploy** (elles ne s'appliquent qu'aux nouveaux déploiements).

## Dépannage
| Symptôme | Cause / solution |
|---|---|
| `ENETUNREACH`, `ETIMEDOUT` vers `db.xxx.supabase.co` | « Direct connection » utilisée : prendre le **Transaction pooler** |
| `self-signed certificate in certificate chain` | `DATABASE_SSL=true` manquant |
| `password authentication failed` | mauvais mot de passe ; le réinitialiser (Supabase → Settings → Database) ; éviter les caractères spéciaux |
| `Tenant or user not found` | l'utilisateur doit être `postgres.<ref>` avec le pooler |
| `/api/health` renvoie une page HTML Vercel | Deployment Protection active sur le projet api |
| Erreur `JWT_SECRET manquant` | variable absente ou < 24 caractères ; l'ajouter puis Redeploy |
| Connexion admin OK puis déconnecté | ouvrir l'admin via l'URL du **site web** (pas celle de l'API) ; vérifier `JWT_SECRET` |
| Erreur de build « entrypoint » sur l'API | Framework Preset à mettre sur **Other**, Root Directory `api` |
| Page blanche / 404 en rafraîchissant `/admin` | `web/vercel.json` absent ou modifié (réécriture SPA) |
| Photos refusées | formats JPG/PNG/WebP ; la photo est réduite avant envoi (limite Vercel 4,5 Mo par requête) |
| Logs | Vercel → projet → **Logs** ; Supabase → **Logs** |
