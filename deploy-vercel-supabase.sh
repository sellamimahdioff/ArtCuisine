#!/usr/bin/env bash
# Prépare le projet pour Vercel + Supabase (API serverless, SQL Supabase, réduction des photos, DEPLOY.md)
# À lancer depuis la RACINE du projet (dossier contenant api/ et web/) : bash deploy-vercel-supabase.sh
set -euo pipefail
[ -d api ] && [ -d web ] || { echo "Lancez ce script depuis la racine du projet (api/ et web/ attendus)"; exit 1; }
mkdir -p "."
cat > "DEPLOY.md" <<'__AC_EOF__'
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
__AC_EOF__
mkdir -p "."
cat > "README.md" <<'__AC_EOF__'
# Arts Cuisine — site de commande (React · Node.js · PostgreSQL)

Catalogue FR/AR, panier, formulaire en 3 étapes, envoi de la commande pré-remplie sur WhatsApp, et espace admin (`/admin`).

```
arts-cuisine/
├── docker-compose.yml     PostgreSQL 16 (exécute db/*.sql au 1er démarrage)
├── db/01-schema.sql       tables, contraintes, index
├── db/02-seed.sql         catégories, produits, variantes, paramètres de démo
├── api/                   Node.js + Express (pg, zod, JWT cookie httpOnly)
└── web/                   React + Vite (site client + admin)
```

## Démarrage (3 terminaux)

```bash
# 1) Base de données
docker compose up -d

# 2) API  → http://localhost:4000
cd api && cp .env.example .env && npm install
npm run create-admin -- ameni@exemple.tn "MotDePasseSolide123" owner
npm run dev

# 3) Site  → http://localhost:5173   (admin : /admin)
cd web && npm install && npm run dev
```

Puis : **Admin → Paramètres** et mettre le vrai numéro WhatsApp (`216XXXXXXXX`).

## Photos des produits (stockées en base, compressées)
- **Admin → Produits → Modifier → « + Ajouter des photos »** : jusqu'à 5 par produit, la 1re est la couverture (★ pour changer).
- Chaque photo est réduite automatiquement côté serveur : **WebP, 900×1125 px max, qualité 72, EXIF/GPS supprimés** → en général 30 à 90 Ko au lieu de plusieurs Mo.
- Import en masse (dossier de photos nommées d'après le produit) :
  ```bash
  cd api
  npm run import-images -- ../mes-photos     # ex. plateau-sale-mixte.jpg, plateau-sale-mixte-2.jpg
  ```
- Les photos retirées d'un produit sont supprimées de la base. Taille utilisée : `select pg_size_pretty(sum(bytes)) from images;`

## Remise à zéro de la base
```bash
docker compose down -v && docker compose up -d
```

## Production (Vercel + Supabase)
Procédure complète pas à pas : **[DEPLOY.md](DEPLOY.md)**.

## Rôles admin
- `owner` : tout. `assistant` : tableau de bord + commandes uniquement (`npm run create-admin -- email mdp assistant`).
__AC_EOF__
mkdir -p "db/supabase"
cat > "db/supabase/setup.sql" <<'__AC_EOF__'
-- ============================================================
-- Arts Cuisine — installation Supabase (à coller dans SQL Editor, une seule fois)
-- = schéma + index + images + sécurité (RLS). Les données de démo sont dans db/02-seed.sql (facultatif).
-- ============================================================
CREATE EXTENSION IF NOT EXISTS pg_trgm;
CREATE EXTENSION IF NOT EXISTS citext;

CREATE TYPE order_status AS ENUM ('new','confirmed','preparing','ready','delivered','cancelled');
CREATE TYPE delivery_mode AS ENUM ('pickup','delivery');
CREATE TYPE admin_role AS ENUM ('owner','assistant');

CREATE OR REPLACE FUNCTION set_updated_at() RETURNS trigger AS $$
BEGIN NEW.updated_at = now(); RETURN NEW; END;
$$ LANGUAGE plpgsql;

CREATE TABLE categories (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  slug text NOT NULL UNIQUE,
  name_fr text NOT NULL,
  name_ar text,
  sort_order int NOT NULL DEFAULT 0,
  is_active boolean NOT NULL DEFAULT true
);

CREATE TABLE products (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  category_id bigint NOT NULL REFERENCES categories(id) ON DELETE RESTRICT,
  slug text NOT NULL UNIQUE,
  name_fr text NOT NULL,
  name_ar text,
  description_fr text,
  description_ar text,
  images text[] NOT NULL DEFAULT '{}',
  tags text[] NOT NULL DEFAULT '{}',
  lead_time_hours int NOT NULL DEFAULT 48 CHECK (lead_time_hours >= 0),
  sort_order int NOT NULL DEFAULT 0,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TRIGGER trg_products_updated BEFORE UPDATE ON products
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE variants (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  product_id bigint NOT NULL REFERENCES products(id) ON DELETE CASCADE,
  label text NOT NULL,
  price numeric(10,3) NOT NULL CHECK (price >= 0),
  unit text,
  is_active boolean NOT NULL DEFAULT true,
  UNIQUE (product_id, label)
);

CREATE SEQUENCE order_ref_seq START 1;

CREATE TABLE orders (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  ref text NOT NULL UNIQUE DEFAULT
    ('AC-' || to_char(now(),'YYYY') || '-' || lpad(nextval('order_ref_seq')::text, 4, '0')),
  status order_status NOT NULL DEFAULT 'new',
  customer_name text NOT NULL,
  phone text NOT NULL,
  whatsapp text,
  email citext,
  occasion text,
  people_count int CHECK (people_count > 0),
  delivery_date date NOT NULL,
  time_slot text NOT NULL,
  mode delivery_mode NOT NULL,
  address text,
  zone text,
  allergies text,
  customer_note text,
  inspiration_url text,
  subtotal numeric(10,3) NOT NULL DEFAULT 0,
  delivery_fee numeric(10,3) NOT NULL DEFAULT 0,
  total numeric(10,3) NOT NULL DEFAULT 0,
  deposit_paid boolean NOT NULL DEFAULT false,
  deposit_amount numeric(10,3) NOT NULL DEFAULT 0,
  internal_note text,
  cancel_reason text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (mode = 'pickup' OR address IS NOT NULL)
);
CREATE TRIGGER trg_orders_updated BEFORE UPDATE ON orders
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE order_items (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  order_id bigint NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
  product_id bigint REFERENCES products(id) ON DELETE SET NULL,
  variant_id bigint REFERENCES variants(id) ON DELETE SET NULL,
  name_snapshot text NOT NULL,
  qty int NOT NULL CHECK (qty > 0),
  unit_price numeric(10,3) NOT NULL CHECK (unit_price >= 0),
  options jsonb NOT NULL DEFAULT '{}'
);

CREATE TABLE admin_users (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  email citext NOT NULL UNIQUE,
  password_hash text NOT NULL,
  role admin_role NOT NULL DEFAULT 'assistant',
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE order_events (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  order_id bigint NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
  admin_id bigint REFERENCES admin_users(id) ON DELETE SET NULL,
  type text NOT NULL,
  payload jsonb NOT NULL DEFAULT '{}',
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE availability (
  day date PRIMARY KEY,
  is_blocked boolean NOT NULL DEFAULT false,
  max_orders int CHECK (max_orders >= 0),
  note text
);

CREATE TABLE reviews (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  product_id bigint REFERENCES products(id) ON DELETE SET NULL,
  author text NOT NULL,
  body text,
  image_url text,
  rating smallint CHECK (rating BETWEEN 1 AND 5),
  is_visible boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE settings (
  key text PRIMARY KEY,
  value jsonb NOT NULL
);

-- ============ INDEX ============
CREATE INDEX idx_products_category   ON products (category_id);
CREATE INDEX idx_variants_product    ON variants (product_id);
CREATE INDEX idx_order_items_order   ON order_items (order_id);
CREATE INDEX idx_order_items_product ON order_items (product_id);
CREATE INDEX idx_order_events_order  ON order_events (order_id, created_at DESC);
CREATE INDEX idx_reviews_product     ON reviews (product_id);
CREATE INDEX idx_products_catalog    ON products (category_id, sort_order) WHERE is_active;
CREATE INDEX idx_products_tags       ON products USING gin (tags);
CREATE INDEX idx_products_name_trgm  ON products USING gin (name_fr gin_trgm_ops);
CREATE INDEX idx_orders_status_date  ON orders (status, delivery_date);
CREATE INDEX idx_orders_active       ON orders (delivery_date, time_slot)
  WHERE status IN ('new','confirmed','preparing','ready');
CREATE INDEX idx_orders_created      ON orders (created_at DESC);
CREATE INDEX idx_orders_phone        ON orders (phone);
CREATE INDEX idx_orders_name_lower   ON orders (lower(customer_name));
CREATE INDEX idx_availability_blocked ON availability (day) WHERE is_blocked;
CREATE INDEX idx_reviews_visible     ON reviews (created_at DESC) WHERE is_visible;

-- Images de produits stockées en base (WebP compressé côté API, ≈ 30-70 Ko par photo)
CREATE TABLE IF NOT EXISTS images (
  id         bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  data       bytea NOT NULL,
  mime       text NOT NULL DEFAULT 'image/webp',
  width      int,
  height     int,
  bytes      int NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

-- ============ SÉCURITÉ SUPABASE ============
-- Supabase expose par défaut les tables via une API publique (PostgREST, clé "anon").
-- On active la sécurité par ligne SANS aucune règle : seule notre API (rôle postgres) peut lire/écrire.
ALTER TABLE categories   ENABLE ROW LEVEL SECURITY;
ALTER TABLE products     ENABLE ROW LEVEL SECURITY;
ALTER TABLE variants     ENABLE ROW LEVEL SECURITY;
ALTER TABLE orders       ENABLE ROW LEVEL SECURITY;
ALTER TABLE order_items  ENABLE ROW LEVEL SECURITY;
ALTER TABLE order_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE admin_users  ENABLE ROW LEVEL SECURITY;
ALTER TABLE availability ENABLE ROW LEVEL SECURITY;
ALTER TABLE reviews      ENABLE ROW LEVEL SECURITY;
ALTER TABLE settings     ENABLE ROW LEVEL SECURITY;
ALTER TABLE images       ENABLE ROW LEVEL SECURITY;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    REVOKE ALL ON ALL TABLES    IN SCHEMA public FROM anon, authenticated;
    REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM anon, authenticated;
    REVOKE ALL ON ALL FUNCTIONS IN SCHEMA public FROM anon, authenticated;
  END IF;
END $$;
__AC_EOF__
mkdir -p "api"
cat > "api/.env.example" <<'__AC_EOF__'
PORT=4000
DATABASE_URL=postgres://artscuisine:change_me@localhost:5432/artscuisine
JWT_SECRET=change-this-to-a-long-random-string
CORS_ORIGIN=http://localhost:5173
NODE_ENV=development

# --- Supabase (production) ---
# DATABASE_URL=postgresql://postgres.<ref>:<mot-de-passe>@aws-0-eu-west-3.pooler.supabase.com:6543/postgres
# DATABASE_SSL=true
__AC_EOF__
mkdir -p "api/src"
cat > "api/src/app.js" <<'__AC_EOF__'
import express from 'express';
import helmet from 'helmet';
import cors from 'cors';
import cookieParser from 'cookie-parser';
import { pool } from './db.js';
import publicRoutes from './routes/public.js';
import adminRoutes from './routes/admin.js';
import { ensureImagesTable } from './images.js';

const app = express();
app.set('trust proxy', 1);
app.use(helmet());
app.use(cors({ origin: process.env.CORS_ORIGIN?.split(',') || true, credentials: true }));
app.use(express.json({ limit: '200kb' }));
app.use(cookieParser());

// Initialisation unique (au démarrage local ou au "cold start" serverless) :
// table des images si absente + nettoyage des images orphelines de plus d'un jour.
let ready = null;
const init = async () => {
  await ensureImagesTable();
  await pool.query(`DELETE FROM images i WHERE created_at < now() - interval '1 day'
    AND NOT EXISTS (SELECT 1 FROM products p WHERE ('/api/images/' || i.id) = ANY(p.images))`);
};
app.use((_req, _res, next) => {
  ready ??= init().catch((e) => { ready = null; throw e; });
  ready.then(() => next(), next);
});

app.get('/api/health', async (_req, res) => {
  await pool.query('SELECT 1');
  res.json({ ok: true });
});
app.use('/api', publicRoutes);
app.use('/api/admin', adminRoutes);

app.use((err, _req, res, _next) => {
  const known = ['DATE_UNAVAILABLE', 'INVALID_ITEM', 'ORDERS_CLOSED', 'TOO_SOON'];
  if (known.includes(err.message)) return res.status(409).json({ error: err.message });
  console.error(err);
  res.status(500).json({ error: 'SERVER_ERROR' });
});

export default app;
__AC_EOF__
mkdir -p "api/src"
cat > "api/src/index.js" <<'__AC_EOF__'
// Démarrage local / serveur classique. (Sur Vercel, c'est api/api/index.js qui est utilisé.)
import app from './app.js';

const port = Number(process.env.PORT) || 4000;
app.listen(port, () => console.log(`API prête sur http://localhost:${port}`));
__AC_EOF__
mkdir -p "api/api"
cat > "api/api/index.js" <<'__AC_EOF__'
// Point d'entrée Vercel (fonction serverless) : exporte l'application Express.
import app from '../src/app.js';

export default app;
__AC_EOF__
mkdir -p "api"
cat > "api/vercel.json" <<'__AC_EOF__'
{
  "$schema": "https://openapi.vercel.sh/vercel.json",
  "regions": ["cdg1"],
  "functions": { "api/index.js": { "maxDuration": 30, "memory": 1024 } },
  "rewrites": [{ "source": "/(.*)", "destination": "/api" }],
  "crons": [{ "path": "/api/health", "schedule": "0 6 * * *" }]
}
__AC_EOF__
mkdir -p "api/src"
cat > "api/src/db.js" <<'__AC_EOF__'
import pg from 'pg';

// bigint (int8) -> Number : les ids restent des nombres dans le JSON (sûr à cette échelle)
pg.types.setTypeParser(20, (v) => Number(v));

const serverless = !!process.env.VERCEL;

export const pool = new pg.Pool({
  connectionString: process.env.DATABASE_URL,
  // Supabase impose SSL : DATABASE_SSL=true (ne pas ajouter ?sslmode= dans l'URL)
  ssl: process.env.DATABASE_SSL === 'true' ? { rejectUnauthorized: false } : undefined,
  // serverless : peu de connexions par instance (le pooler Supabase répartit le reste)
  max: serverless ? 3 : 10,
  idleTimeoutMillis: serverless ? 10_000 : 30_000,
  connectionTimeoutMillis: 10_000,
});

export const q = (text, params) => pool.query(text, params);

export async function getSettings() {
  const { rows } = await q('SELECT key, value FROM settings');
  return Object.fromEntries(rows.map((r) => [r.key, r.value]));
}
__AC_EOF__
mkdir -p "api/src"
cat > "api/src/auth.js" <<'__AC_EOF__'
import jwt from 'jsonwebtoken';

if (process.env.NODE_ENV === 'production' && (process.env.JWT_SECRET || '').length < 24)
  throw new Error('JWT_SECRET manquant ou trop court (24 caractères minimum) : définissez-le dans les variables d\'environnement.');
const SECRET = process.env.JWT_SECRET || 'dev-secret';
const COOKIE = 'ac_session';

export function setSession(res, user) {
  const token = jwt.sign({ id: user.id, role: user.role, email: user.email }, SECRET, { expiresIn: '8h' });
  res.cookie(COOKIE, token, {
    httpOnly: true,
    sameSite: 'lax',
    secure: process.env.NODE_ENV === 'production',
    maxAge: 8 * 3600 * 1000,
  });
}

export const clearSession = (res) => res.clearCookie(COOKIE);

export function requireAuth(req, res, next) {
  try {
    req.user = jwt.verify(req.cookies[COOKIE], SECRET);
    next();
  } catch {
    res.status(401).json({ error: 'UNAUTHORIZED' });
  }
}

export function requireOwner(req, res, next) {
  if (req.user?.role !== 'owner') return res.status(403).json({ error: 'FORBIDDEN' });
  next();
}
__AC_EOF__
mkdir -p "api/src/routes"
cat > "api/src/routes/public.js" <<'__AC_EOF__'
import { Router } from 'express';
import rateLimit from 'express-rate-limit';
import { z } from 'zod';
import { pool, q, getSettings } from '../db.js';

const r = Router();
const wrap = (fn) => (req, res, next) => fn(req, res, next).catch(next);
const orderLimiter = rateLimit({ windowMs: 10 * 60 * 1000, limit: 15, standardHeaders: true, legacyHeaders: false });

r.get('/settings/public', wrap(async (_req, res) => {
  const s = await getSettings();
  res.json({
    whatsapp_number: s.whatsapp_number,
    min_lead_hours: s.min_lead_hours,
    orders_closed: s.orders_closed,
    closed_message: s.closed_message,
    announcement: s.announcement,
    delivery_zones: s.delivery_zones,
    address: s.address,
    instagram: s.instagram,
  });
}));

r.get('/categories', wrap(async (_req, res) => {
  const { rows } = await q('SELECT id, slug, name_fr, name_ar FROM categories WHERE is_active ORDER BY sort_order');
  res.json(rows);
}));

r.get('/products', wrap(async (req, res) => {
  const { category, q: search, tag } = req.query;
  const { rows } = await q(
    `SELECT p.id, p.slug, p.name_fr, p.name_ar, p.images[1] AS cover, p.tags, p.lead_time_hours,
            c.slug AS category, MIN(v.price) AS price_from
     FROM products p
     JOIN categories c ON c.id = p.category_id AND c.is_active
     JOIN variants v ON v.product_id = p.id AND v.is_active
     WHERE p.is_active
       AND ($1::text IS NULL OR c.slug = $1)
       AND ($2::text IS NULL OR p.name_fr ILIKE '%' || $2 || '%' OR p.name_ar ILIKE '%' || $2 || '%')
       AND ($3::text IS NULL OR p.tags @> ARRAY[$3]::text[])
     GROUP BY p.id, c.slug
     ORDER BY p.sort_order, p.id`,
    [category || null, search || null, tag || null]
  );
  res.json(rows);
}));

r.get('/products/:slug', wrap(async (req, res) => {
  const { rows } = await q(
    `SELECT p.*, c.slug AS category FROM products p JOIN categories c ON c.id = p.category_id
     WHERE p.slug = $1 AND p.is_active`, [req.params.slug]);
  if (!rows[0]) return res.status(404).json({ error: 'NOT_FOUND' });
  const { rows: variants } = await q(
    'SELECT id, label, price, unit FROM variants WHERE product_id = $1 AND is_active ORDER BY price', [rows[0].id]);
  res.json({ ...rows[0], variants });
}));

// Jours indisponibles (bloqués ou capacité atteinte) dans une plage
r.get('/availability', wrap(async (req, res) => {
  const from = /^\d{4}-\d{2}-\d{2}$/.test(req.query.from) ? req.query.from : new Date().toISOString().slice(0, 10);
  const to = /^\d{4}-\d{2}-\d{2}$/.test(req.query.to) ? req.query.to : null;
  const { rows } = await q(
    `SELECT a.day::text AS day FROM availability a
     LEFT JOIN LATERAL (SELECT count(*) n FROM orders o
        WHERE o.delivery_date = a.day AND o.status <> 'cancelled') cnt ON true
     WHERE a.day >= $1::date AND ($2::date IS NULL OR a.day <= $2::date)
       AND (a.is_blocked OR (a.max_orders IS NOT NULL AND cnt.n >= a.max_orders))
     ORDER BY a.day`, [from, to]);
  res.json(rows.map((x) => x.day));
}));

r.get('/images/:id(\\d+)', wrap(async (req, res) => {
  const { rows: [img] } = await q('SELECT data, mime, bytes FROM images WHERE id = $1', [req.params.id]);
  if (!img) return res.status(404).end();
  res.set({
    'Content-Type': img.mime,
    'Content-Length': img.bytes,
    'Cache-Control': 'public, max-age=31536000, s-maxage=31536000, immutable', // une image ne change jamais (nouvel id si remplacée)
    'Cross-Origin-Resource-Policy': 'cross-origin',
    ETag: `"img-${req.params.id}"`,
  });
  if (req.headers['if-none-match'] === `"img-${req.params.id}"`) return res.status(304).end();
  res.send(img.data);
}));

r.get('/reviews', wrap(async (_req, res) => {
  const { rows } = await q(
    'SELECT id, author, body, image_url, rating FROM reviews WHERE is_visible ORDER BY created_at DESC LIMIT 12');
  res.json(rows);
}));

const tnPhone = /^(\+?216)?\s?\d{2}\s?\d{3}\s?\d{3}$/;
const opt = (s) => s.optional().or(z.literal(''));
const OrderSchema = z.object({
  name: z.string().trim().min(3).max(120),
  phone: z.string().regex(tnPhone),
  whatsapp: opt(z.string().regex(tnPhone)),
  email: opt(z.string().email()),
  occasion: opt(z.string().max(40)),
  peopleCount: z.number().int().positive().max(1000).optional(),
  deliveryDate: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
  timeSlot: z.enum(['09-12', '12-15', '15-18', '18-20']),
  mode: z.enum(['pickup', 'delivery']),
  address: opt(z.string().max(300)),
  zone: opt(z.string().max(60)),
  allergies: opt(z.string().max(200)),
  note: opt(z.string().max(300)),
  hp: z.string().optional(), // honeypot (champ caché : jamais rempli par un humain)
  items: z.array(z.object({
    variantId: z.number().int().positive(),
    qty: z.number().int().min(1).max(100),
    options: z.record(z.any()).optional(),
  })).min(1).max(40),
}).refine((o) => o.mode === 'pickup' || (o.address && o.address.trim().length > 2), {
  path: ['address'], message: 'ADDRESS_REQUIRED',
});

r.post('/orders', orderLimiter, wrap(async (req, res) => {
  const parsed = OrderSchema.safeParse(req.body);
  if (!parsed.success) return res.status(400).json({ error: 'VALIDATION', details: parsed.error.flatten() });
  const input = parsed.data;
  // Honeypot rempli => refus EXPLICITE (jamais de fausse confirmation : on ne perd pas une vraie commande en silence)
  if (input.hp) return res.status(400).json({ error: 'SPAM' });

  const settings = await getSettings();
  if (settings.orders_closed === true) throw new Error('ORDERS_CLOSED');

  const client = await pool.connect();
  try {
    await client.query('BEGIN');

    // Délai minimum
    const leadDays = Math.ceil(Number(settings.min_lead_hours ?? 48) / 24);
    const { rows: [lead] } = await client.query(
      `SELECT $1::date >= (now() AT TIME ZONE 'Africa/Tunis')::date + $2::int AS ok`,
      [input.deliveryDate, leadDays]);
    if (!lead.ok) throw new Error('TOO_SOON');

    // Disponibilité de la date
    const { rows: [slot] } = await client.query(
      `SELECT NOT COALESCE(a.is_blocked,false)
              AND (a.max_orders IS NULL OR cnt.n < a.max_orders) AS ok
       FROM (SELECT $1::date AS day) d
       LEFT JOIN availability a ON a.day = d.day
       LEFT JOIN LATERAL (SELECT count(*) n FROM orders
          WHERE delivery_date = d.day AND status <> 'cancelled') cnt ON true`,
      [input.deliveryDate]);
    if (!slot.ok) throw new Error('DATE_UNAVAILABLE');

    // Prix recalculés côté serveur
    const ids = [...new Set(input.items.map((i) => i.variantId))];
    const { rows: variants } = await client.query(
      `SELECT v.id, v.price, p.id AS product_id, p.name_fr || ' - ' || v.label AS name
       FROM variants v JOIN products p ON p.id = v.product_id
       WHERE v.id = ANY($1) AND v.is_active AND p.is_active`, [ids]);
    const byId = new Map(variants.map((v) => [Number(v.id), v]));
    let subtotal = 0;
    const lines = input.items.map((i) => {
      const v = byId.get(i.variantId);
      if (!v) throw new Error('INVALID_ITEM');
      subtotal += Number(v.price) * i.qty;
      return { ...i, v };
    });

    const { rows: [order] } = await client.query(
      `INSERT INTO orders (customer_name, phone, whatsapp, email, occasion, people_count, delivery_date,
                           time_slot, mode, address, zone, allergies, customer_note, subtotal, total)
       VALUES ($1,$2,$3,NULLIF($4,''),NULLIF($5,''),$6,$7,$8,$9,NULLIF($10,''),NULLIF($11,''),NULLIF($12,''),NULLIF($13,''),$14,$14)
       RETURNING id, ref, total`,
      [input.name, input.phone, input.whatsapp || input.phone, input.email || '', input.occasion || '',
       input.peopleCount ?? null, input.deliveryDate, input.timeSlot, input.mode,
       input.address || '', input.zone || '', input.allergies || '', input.note || '', subtotal]);

    for (const l of lines) {
      await client.query(
        `INSERT INTO order_items (order_id, product_id, variant_id, name_snapshot, qty, unit_price, options)
         VALUES ($1,$2,$3,$4,$5,$6,$7)`,
        [order.id, l.v.product_id, l.variantId, l.v.name, l.qty, l.v.price, JSON.stringify(l.options ?? {})]);
    }
    await client.query(
      `INSERT INTO order_events (order_id, type, payload) VALUES ($1,'created','{}')`, [order.id]);

    await client.query('COMMIT');
    res.status(201).json({ id: order.id, ref: order.ref, total: Number(order.total) });
  } catch (e) {
    await client.query('ROLLBACK');
    throw e;
  } finally {
    client.release();
  }
}));

export default r;
__AC_EOF__
mkdir -p "web"
cat > "web/vercel.json" <<'__AC_EOF__'
{
  "$schema": "https://openapi.vercel.sh/vercel.json",
  "rewrites": [
    { "source": "/api/:path*", "destination": "https://REMPLACER-PAR-VOTRE-API.vercel.app/api/:path*" },
    { "source": "/((?!api/).*)", "destination": "/index.html" }
  ]
}
__AC_EOF__
mkdir -p "web/src/admin"
cat > "web/src/admin/Products.jsx" <<'__AC_EOF__'
import { useEffect, useState } from 'react';
import { api, dt } from '../api';
import { useMe } from './AdminLayout';
import { useToast } from '../components/ui';

const kb = (n) => `${Math.round(n / 1024)} Ko`;

// Réduit la photo dans le navigateur avant l'envoi (≤ 1600 px, WebP) : upload rapide en 4G
// et requête toujours sous la limite de 4,5 Mo de Vercel.
async function shrink(file) {
  try {
    const bmp = await createImageBitmap(file, { imageOrientation: 'from-image' });
    const k = Math.min(1, 1600 / Math.max(bmp.width, bmp.height));
    const c = document.createElement('canvas');
    c.width = Math.round(bmp.width * k); c.height = Math.round(bmp.height * k);
    c.getContext('2d').drawImage(bmp, 0, 0, c.width, c.height);
    const blob = await new Promise((r) => c.toBlob(r, 'image/webp', 0.85));
    return blob && blob.size < file.size ? blob : file;
  } catch { return file; } // format non décodable par le navigateur : l'envoi tentera l'original
}

const empty = { id: null, category_id: '', slug: '', name_fr: '', name_ar: '', description_fr: '', description_ar: '', tags: '', lead_time_hours: 48, variants: '', images: [] };
const slugify = (s) => s.toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '').replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '');

export default function Products() {
  useMe();
  const [rows, setRows] = useState([]);
  const [cats, setCats] = useState([]);
  const [edit, setEdit] = useState(null);
  const [toast, toastNode] = useToast();

  const load = () => api.get('/admin/products').then(setRows);
  useEffect(() => { load().catch(() => {}); api.get('/admin/categories').then(setCats).catch(() => {}); }, []);

  const open = (p) => setEdit(p ? {
    ...p, name_ar: p.name_ar || '', description_fr: p.description_fr || '', description_ar: p.description_ar || '',
    tags: p.tags.join(', '), images: p.images || [],
    variants: p.variants.filter((v) => v.is_active).map((v) => `${v.label} | ${Number(v.price)}`).join('\n'),
  } : { ...empty, category_id: cats[0]?.id || '' });

  const save = async (e) => {
    e.preventDefault();
    const variants = edit.variants.split('\n').map((l) => l.trim()).filter(Boolean).map((l) => {
      const [label, price] = l.split('|').map((x) => x.trim());
      return { label, price: Number(price) };
    });
    if (variants.some((v) => !v.label || Number.isNaN(v.price))) return toast('Variantes : « libellé | prix » par ligne');
    const body = {
      category_id: Number(edit.category_id), slug: edit.slug || slugify(edit.name_fr), name_fr: edit.name_fr, name_ar: edit.name_ar || null,
      description_fr: edit.description_fr || null, description_ar: edit.description_ar || null,
      images: edit.images,
      tags: edit.tags.split(',').map((x) => x.trim()).filter(Boolean), lead_time_hours: Number(edit.lead_time_hours), variants,
    };
    try {
      if (edit.id) await api.patch(`/admin/products/${edit.id}`, body); else await api.post('/admin/products', body);
      setEdit(null); toast('Produit enregistré'); load();
    } catch { toast('Erreur : vérifiez les champs (slug unique)'); }
  };
  const toggle = async (p) => { await api.patch(`/admin/products/${p.id}`, { is_active: !p.is_active }); load(); };
  const del = async (p) => { if (window.confirm(`Supprimer « ${p.name_fr} » ?`)) { await api.del(`/admin/products/${p.id}`); load(); } };
  const [uploading, setUploading] = useState(false);
  const upload = async (e) => {
    const files = [...e.target.files]; e.target.value = '';
    const room = 5 - edit.images.length;
    if (files.length > room) toast(`Maximum 5 photos par produit`);
    setUploading(true);
    for (const file of files.slice(0, Math.max(room, 0))) {
      try {
        const body = await shrink(file);
        if (body.size > 4_000_000) throw new Error('TOO_BIG');
        const res = await fetch('/api/admin/images', { method: 'POST', credentials: 'include', headers: { 'Content-Type': body.type || 'image/jpeg' }, body });
        if (!res.ok) throw new Error();
        const img = await res.json();
        setEdit((x) => ({ ...x, images: [...x.images, img.url] }));
        toast(`${file.name} : ${kb(file.size)} → ${kb(img.bytes)}`);
      } catch { toast(`Échec : ${file.name} (JPG, PNG ou WebP)`); }
    }
    setUploading(false);
  };
  const removeImg = (u) => setEdit((x) => ({ ...x, images: x.images.filter((i) => i !== u) }));
  const makeCover = (u) => setEdit((x) => ({ ...x, images: [u, ...x.images.filter((i) => i !== u)] }));
  const f = (k) => (e) => setEdit((x) => ({ ...x, [k]: e.target.value }));

  if (edit)
    return (
      <form className="stack card" style={{ padding: 20, maxWidth: 640 }} onSubmit={save}>
        <h1 style={{ fontSize: '1.8rem' }}>{edit.id ? 'Modifier' : 'Nouveau'} produit</h1>
        <label>Catégorie<select className="input" required value={edit.category_id} onChange={f('category_id')}>{cats.map((c) => <option key={c.id} value={c.id}>{c.name_fr}</option>)}</select></label>
        <label>Nom (FR)<input className="input" required value={edit.name_fr} onChange={f('name_fr')} /></label>
        <label>Nom (AR)<input className="input" dir="rtl" value={edit.name_ar} onChange={f('name_ar')} /></label>
        <label>Slug (URL)<input className="input" pattern="[a-z0-9-]*" placeholder="auto" value={edit.slug} onChange={f('slug')} /></label>
        <label>Description (FR)<textarea className="input" value={edit.description_fr} onChange={f('description_fr')} /></label>
        <label>Description (AR)<textarea className="input" dir="rtl" value={edit.description_ar} onChange={f('description_ar')} /></label>
        <div>
          <div className="label">Photos ({edit.images.length}/5) — la 1re est la couverture</div>
          <div className="row" style={{ marginTop: 8 }}>
            {edit.images.map((u, i) => (
              <div key={u} style={{ width: 96 }}>
                <img src={u} alt="" style={{ width: 96, height: 120, objectFit: 'cover', borderRadius: 10, border: '1px solid var(--c-border)' }} />
                <div className="row" style={{ gap: 4, marginTop: 4 }}>
                  {i > 0 && <button type="button" className="btn btn-ghost btn-sm" style={{ padding: '4px 8px', minHeight: 36 }} onClick={() => makeCover(u)}>★</button>}
                  <button type="button" className="btn btn-danger btn-sm" style={{ padding: '4px 8px', minHeight: 36 }} aria-label="Retirer la photo" onClick={() => removeImg(u)}>✕</button>
                </div>
              </div>
            ))}
          </div>
          {edit.images.length < 5 && (
            <label className="btn btn-ghost btn-sm" style={{ marginTop: 8, cursor: 'pointer' }}>
              {uploading ? 'Compression…' : '+ Ajouter des photos'}
              <input type="file" accept="image/*" multiple hidden disabled={uploading} onChange={upload} />
            </label>
          )}
          <p className="muted" style={{ fontSize: '.8rem' }}>Les photos sont réduites automatiquement (WebP, 900 px max) pour économiser l'espace.</p>
        </div>
        <label>Variantes — une par ligne : « libellé | prix DT »<textarea className="input" required rows={4} value={edit.variants} onChange={f('variants')} placeholder={'30 pièces | 65\n50 pièces | 100'} /></label>
        <label>Tags (séparés par des virgules : nouveau, eid, best-seller)<input className="input" value={edit.tags} onChange={f('tags')} /></label>
        <label>Délai de préparation (heures)<input className="input" type="number" min="0" value={edit.lead_time_hours} onChange={f('lead_time_hours')} /></label>
        <div className="row"><button className="btn btn-primary">Enregistrer</button><button type="button" className="btn btn-ghost" onClick={() => setEdit(null)}>Annuler</button></div>
        {toastNode}
      </form>
    );

  return (
    <div className="stack">
      <div className="row between"><h1 style={{ fontSize: '2rem' }}>Produits</h1><button className="btn btn-primary btn-sm" onClick={() => open(null)}>+ Ajouter</button></div>
      <div className="card">
        {rows.map((p) => (
          <div className="order-row" key={p.id} style={{ opacity: p.is_active ? 1 : 0.55 }}>
            <div className="row between"><span className="row">{p.images?.[0] && <img src={p.images[0]} alt="" width="40" height="50" style={{ objectFit: 'cover', borderRadius: 8 }} />}<strong>{p.name_fr}</strong></span><span className="muted">{p.category_name}</span></div>
            <div className="muted">{p.variants.filter((v) => v.is_active).map((v) => `${v.label} ${dt(v.price)}`).join(' · ')}</div>
            <div className="row">
              <button className="btn btn-ghost btn-sm" onClick={() => open(p)}>Modifier</button>
              <button className="btn btn-ghost btn-sm" onClick={() => toggle(p)}>{p.is_active ? 'Masquer' : 'Afficher'}</button>
              <button className="btn btn-danger btn-sm" onClick={() => del(p)}>Supprimer</button>
            </div>
          </div>
        ))}
      </div>
      {toastNode}
    </div>
  );
}
__AC_EOF__
echo "✅ Fichiers mis à jour. Suite : ouvrez DEPLOY.md et suivez les étapes (Supabase → GitHub → Vercel)."
