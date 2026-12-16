#!/usr/bin/env bash
# Mise à jour : photos de produits (compression WebP + stockage en base + import) + correction page Admin > Produits
# À lancer depuis la RACINE du projet (le dossier qui contient api/ et web/) : bash update-images.sh
set -euo pipefail
[ -d api ] && [ -d web ] || { echo "Lancez ce script depuis la racine du projet (api/ et web/ attendus)"; exit 1; }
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

## Production
- `cd web && npm run build` → servir `web/dist` (Vercel/Netlify) avec proxy `/api` vers l'API, ou même domaine.
- API : définir `JWT_SECRET` (long, aléatoire), `DATABASE_URL`, `CORS_ORIGIN`, `NODE_ENV=production` ; HTTPS obligatoire (cookie `secure`).
- Changer `POSTGRES_PASSWORD` dans `docker-compose.yml` et dans `DATABASE_URL`.

## Rôles admin
- `owner` : tout. `assistant` : tableau de bord + commandes uniquement (`npm run create-admin -- email mdp assistant`).
__AC_EOF__
mkdir -p "db"
cat > "db/03-images.sql" <<'__AC_EOF__'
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
__AC_EOF__
mkdir -p "api"
cat > "api/package.json" <<'__AC_EOF__'
{
  "name": "arts-cuisine-api",
  "version": "1.0.0",
  "private": true,
  "type": "module",
  "engines": {
    "node": ">=20"
  },
  "scripts": {
    "dev": "node --watch --env-file=.env src/index.js",
    "start": "node --env-file=.env src/index.js",
    "create-admin": "node --env-file=.env scripts/create-admin.js",
    "import-images": "node --env-file=.env scripts/import-images.js"
  },
  "dependencies": {
    "bcryptjs": "^2.4.3",
    "cookie-parser": "^1.4.6",
    "cors": "^2.8.5",
    "express": "^4.19.2",
    "express-rate-limit": "^7.4.0",
    "helmet": "^7.1.0",
    "jsonwebtoken": "^9.0.2",
    "pg": "^8.12.0",
    "sharp": "^0.33.5",
    "zod": "^3.23.8"
  }
}
__AC_EOF__
mkdir -p "api/src"
cat > "api/src/images.js" <<'__AC_EOF__'
import sharp from 'sharp';
import { q } from './db.js';

// Réglages : petit fichier = peu de stockage (≈ 30-70 Ko par photo)
export const MAX_W = 900;
export const MAX_H = 1125; // ratio 4:5
export const QUALITY = 72;
export const URL_RE = /^\/api\/images\/\d+$/;

export async function ensureImagesTable() {
  await q(`CREATE TABLE IF NOT EXISTS images (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    data bytea NOT NULL,
    mime text NOT NULL DEFAULT 'image/webp',
    width int, height int, bytes int NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now())`);
}

/** Redimensionne + compresse en WebP, retire les métadonnées (EXIF/GPS), corrige l'orientation. */
export async function compress(input) {
  const { data, info } = await sharp(input, { limitInputPixels: 60_000_000 })
    .rotate()
    .resize({ width: MAX_W, height: MAX_H, fit: 'inside', withoutEnlargement: true })
    .webp({ quality: QUALITY, effort: 5 })
    .toBuffer({ resolveWithObject: true });
  return { data, width: info.width, height: info.height, bytes: data.length };
}

export async function saveImage(input) {
  const img = await compress(input);
  const { rows: [r] } = await q(
    'INSERT INTO images (data, mime, width, height, bytes) VALUES ($1,$2,$3,$4,$5) RETURNING id',
    [img.data, 'image/webp', img.width, img.height, img.bytes]);
  return { id: r.id, url: `/api/images/${r.id}`, bytes: img.bytes, width: img.width, height: img.height };
}

/** Supprime les images retirées d'un produit si plus aucun produit ne les utilise. */
export async function deleteUnused(urls) {
  for (const u of urls) {
    if (!URL_RE.test(u)) continue;
    const id = Number(u.split('/').pop());
    await q('DELETE FROM images WHERE id = $1 AND NOT EXISTS (SELECT 1 FROM products WHERE $2 = ANY(images))', [id, u]);
  }
}
__AC_EOF__
mkdir -p "api/src"
cat > "api/src/index.js" <<'__AC_EOF__'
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

// Crée la table des images si elle n'existe pas (bases déjà installées) + nettoie les orphelines > 1 jour
await ensureImagesTable();
await pool.query(`DELETE FROM images i WHERE created_at < now() - interval '1 day'
  AND NOT EXISTS (SELECT 1 FROM products p WHERE ('/api/images/' || i.id) = ANY(p.images))`);

const port = Number(process.env.PORT) || 4000;
app.listen(port, () => console.log(`API prête sur http://localhost:${port}`));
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
    'Cache-Control': 'public, max-age=31536000, immutable', // une image ne change jamais (nouvel id si remplacée)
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
  website: z.string().optional(), // honeypot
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
  if (input.website) return res.status(201).json({ id: 0, ref: 'AC-0000-0000', total: 0 }); // bot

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
mkdir -p "api/src/routes"
cat > "api/src/routes/admin.js" <<'__AC_EOF__'
import { Router } from 'express';
import rateLimit from 'express-rate-limit';
import bcrypt from 'bcryptjs';
import { z } from 'zod';
import express from 'express';
import { q } from '../db.js';
import { saveImage, deleteUnused, URL_RE } from '../images.js';
import { setSession, clearSession, requireAuth, requireOwner } from '../auth.js';

const r = Router();
const wrap = (fn) => (req, res, next) => fn(req, res, next).catch(next);
const loginLimiter = rateLimit({ windowMs: 15 * 60 * 1000, limit: 10 });
const STATUSES = ['new', 'confirmed', 'preparing', 'ready', 'delivered', 'cancelled'];

r.post('/login', loginLimiter, wrap(async (req, res) => {
  const { email, password } = req.body || {};
  const { rows: [u] } = await q('SELECT * FROM admin_users WHERE email = $1', [String(email || '')]);
  if (!u || !(await bcrypt.compare(String(password || ''), u.password_hash)))
    return res.status(401).json({ error: 'INVALID_CREDENTIALS' });
  setSession(res, u);
  res.json({ id: u.id, email: u.email, role: u.role });
}));

r.post('/logout', (_req, res) => { clearSession(res); res.json({ ok: true }); });

r.use(requireAuth);

r.get('/me', (req, res) => res.json(req.user));

r.get('/stats', wrap(async (_req, res) => {
  const { rows: [s] } = await q(
    `SELECT count(*) FILTER (WHERE status='new') AS new_count,
            count(*) FILTER (WHERE status IN ('confirmed','ready') AND delivery_date >= CURRENT_DATE) AS to_deliver,
            count(*) FILTER (WHERE status='preparing') AS preparing,
            COALESCE(sum(total) FILTER (WHERE status <> 'cancelled'
              AND created_at >= date_trunc('month', now())), 0) AS month_total
     FROM orders`);
  const { rows: top } = await q(
    `SELECT oi.name_snapshot AS name, SUM(oi.qty)::int AS qty
     FROM order_items oi JOIN orders o ON o.id = oi.order_id
     WHERE o.created_at >= date_trunc('month', now()) AND o.status <> 'cancelled'
     GROUP BY oi.name_snapshot ORDER BY qty DESC LIMIT 5`);
  res.json({
    new: Number(s.new_count), toDeliver: Number(s.to_deliver),
    preparing: Number(s.preparing), monthTotal: Number(s.month_total), top,
  });
}));

r.get('/orders', wrap(async (req, res) => {
  const { status, date, q: search } = req.query;
  const { rows } = await q(
    `SELECT id, ref, status, customer_name, phone, whatsapp, delivery_date::text AS delivery_date,
            time_slot, mode, total, created_at
     FROM orders
     WHERE ($1::order_status IS NULL OR status = $1::order_status)
       AND ($2::date IS NULL OR delivery_date = $2::date)
       AND ($3::text IS NULL OR lower(customer_name) LIKE '%' || lower($3) || '%'
            OR phone LIKE '%' || $3 || '%' OR ref ILIKE '%' || $3 || '%')
     ORDER BY (status IN ('new','confirmed','preparing','ready')) DESC, delivery_date, created_at DESC
     LIMIT 200`,
    [STATUSES.includes(status) ? status : null, /^\d{4}-\d{2}-\d{2}$/.test(date) ? date : null, search || null]);
  res.json(rows);
}));

r.get('/orders/:id', wrap(async (req, res) => {
  const { rows: [o] } = await q(`SELECT *, delivery_date::text AS delivery_date FROM orders WHERE id = $1`, [req.params.id]);
  if (!o) return res.status(404).json({ error: 'NOT_FOUND' });
  const { rows: items } = await q('SELECT * FROM order_items WHERE order_id = $1 ORDER BY id', [o.id]);
  const { rows: events } = await q(
    'SELECT * FROM order_events WHERE order_id = $1 ORDER BY created_at DESC', [o.id]);
  res.json({ ...o, items, events });
}));

r.patch('/orders/:id/status', wrap(async (req, res) => {
  const { status, reason } = req.body || {};
  if (!STATUSES.includes(status)) return res.status(400).json({ error: 'BAD_STATUS' });
  if (status === 'cancelled' && !reason) return res.status(400).json({ error: 'REASON_REQUIRED' });
  const { rows: [o] } = await q(
    `UPDATE orders SET status = $2, cancel_reason = CASE WHEN $2::order_status = 'cancelled' THEN $3 ELSE cancel_reason END
     WHERE id = $1 RETURNING id, status`, [req.params.id, status, reason || null]);
  if (!o) return res.status(404).json({ error: 'NOT_FOUND' });
  await q(`INSERT INTO order_events (order_id, admin_id, type, payload) VALUES ($1,$2,'status_change',$3)`,
    [o.id, req.user.id, JSON.stringify({ status, reason: reason || null })]);
  res.json(o);
}));

r.patch('/orders/:id', wrap(async (req, res) => {
  const b = z.object({
    delivery_fee: z.number().min(0).optional(),
    total: z.number().min(0).optional(),
    deposit_paid: z.boolean().optional(),
    deposit_amount: z.number().min(0).optional(),
    internal_note: z.string().max(1000).optional(),
  }).safeParse(req.body);
  if (!b.success) return res.status(400).json({ error: 'VALIDATION' });
  const d = b.data;
  const { rows: [o] } = await q(
    `UPDATE orders SET delivery_fee = COALESCE($2, delivery_fee), total = COALESCE($3, total),
       deposit_paid = COALESCE($4, deposit_paid), deposit_amount = COALESCE($5, deposit_amount),
       internal_note = COALESCE($6, internal_note) WHERE id = $1 RETURNING id`,
    [req.params.id, d.delivery_fee ?? null, d.total ?? null, d.deposit_paid ?? null,
     d.deposit_amount ?? null, d.internal_note ?? null]);
  if (!o) return res.status(404).json({ error: 'NOT_FOUND' });
  await q(`INSERT INTO order_events (order_id, admin_id, type, payload) VALUES ($1,$2,'edit',$3)`,
    [o.id, req.user.id, JSON.stringify(d)]);
  res.json({ ok: true });
}));

// ---------- Owner only ----------
r.post('/images', requireOwner, express.raw({ type: 'image/*', limit: '12mb' }), wrap(async (req, res) => {
  if (!Buffer.isBuffer(req.body) || req.body.length === 0) return res.status(400).json({ error: 'NO_IMAGE' });
  try { res.status(201).json(await saveImage(req.body)); }
  catch { res.status(415).json({ error: 'BAD_IMAGE' }); }
}));

r.get('/products', requireOwner, wrap(async (_req, res) => {
  const { rows } = await q(
    `SELECT p.*, c.name_fr AS category_name,
            COALESCE(json_agg(json_build_object('id',v.id,'label',v.label,'price',v.price,'unit',v.unit,'is_active',v.is_active)
              ORDER BY v.price) FILTER (WHERE v.id IS NOT NULL), '[]') AS variants
     FROM products p JOIN categories c ON c.id = p.category_id
     LEFT JOIN variants v ON v.product_id = p.id
     GROUP BY p.id, c.name_fr, c.sort_order ORDER BY c.sort_order, p.sort_order`);
  res.json(rows);
}));

const ProductSchema = z.object({
  category_id: z.number().int().positive(),
  slug: z.string().regex(/^[a-z0-9-]+$/),
  name_fr: z.string().min(2), name_ar: z.string().optional().nullable(),
  description_fr: z.string().optional().nullable(), description_ar: z.string().optional().nullable(),
  images: z.array(z.string().regex(URL_RE)).max(5).default([]),
  tags: z.array(z.string()).default([]),
  lead_time_hours: z.number().int().min(0).default(48),
  is_active: z.boolean().default(true),
  variants: z.array(z.object({ label: z.string().min(1), price: z.number().min(0), unit: z.string().optional().nullable() })).min(1),
});

r.post('/products', requireOwner, wrap(async (req, res) => {
  const p = ProductSchema.safeParse(req.body);
  if (!p.success) return res.status(400).json({ error: 'VALIDATION', details: p.error.flatten() });
  const d = p.data;
  const { rows: [row] } = await q(
    `INSERT INTO products (category_id, slug, name_fr, name_ar, description_fr, description_ar, images, tags, lead_time_hours, is_active)
     VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10) RETURNING id`,
    [d.category_id, d.slug, d.name_fr, d.name_ar, d.description_fr, d.description_ar, d.images, d.tags, d.lead_time_hours, d.is_active]);
  for (const v of d.variants)
    await q('INSERT INTO variants (product_id,label,price,unit) VALUES ($1,$2,$3,$4)', [row.id, v.label, v.price, v.unit]);
  res.status(201).json(row);
}));

r.patch('/products/:id', requireOwner, wrap(async (req, res) => {
  const p = ProductSchema.partial().safeParse(req.body);
  if (!p.success) return res.status(400).json({ error: 'VALIDATION' });
  const d = p.data;
  const { rows: [before] } = await q('SELECT images FROM products WHERE id = $1', [req.params.id]);
  await q(
    `UPDATE products SET category_id=COALESCE($2,category_id), name_fr=COALESCE($3,name_fr), name_ar=COALESCE($4,name_ar),
       description_fr=COALESCE($5,description_fr), description_ar=COALESCE($6,description_ar),
       images=COALESCE($7,images), tags=COALESCE($8,tags), lead_time_hours=COALESCE($9,lead_time_hours),
       is_active=COALESCE($10,is_active) WHERE id=$1`,
    [req.params.id, d.category_id ?? null, d.name_fr ?? null, d.name_ar ?? null, d.description_fr ?? null,
     d.description_ar ?? null, d.images ?? null, d.tags ?? null, d.lead_time_hours ?? null, d.is_active ?? null]);
  if (d.images && before) await deleteUnused(before.images.filter((u) => !d.images.includes(u)));
  if (d.variants) {
    await q('UPDATE variants SET is_active=false WHERE product_id=$1', [req.params.id]);
    for (const v of d.variants)
      await q(`INSERT INTO variants (product_id,label,price,unit) VALUES ($1,$2,$3,$4)
               ON CONFLICT (product_id,label) DO UPDATE SET price=EXCLUDED.price, unit=EXCLUDED.unit, is_active=true`,
        [req.params.id, v.label, v.price, v.unit]);
  }
  res.json({ ok: true });
}));

r.delete('/products/:id', requireOwner, wrap(async (req, res) => {
  const { rows: [old] } = await q('DELETE FROM products WHERE id = $1 RETURNING images', [req.params.id]);
  if (old) await deleteUnused(old.images);
  res.json({ ok: true });
}));

r.get('/categories', requireOwner, wrap(async (_req, res) => {
  const { rows } = await q('SELECT * FROM categories ORDER BY sort_order');
  res.json(rows);
}));

r.get('/availability', wrap(async (_req, res) => {
  const { rows } = await q(
    `SELECT day::text AS day, is_blocked, max_orders, note FROM availability WHERE day >= CURRENT_DATE ORDER BY day`);
  res.json(rows);
}));

r.put('/availability/:day', requireOwner, wrap(async (req, res) => {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(req.params.day)) return res.status(400).json({ error: 'BAD_DATE' });
  const { is_blocked = false, max_orders = null, note = null } = req.body || {};
  await q(
    `INSERT INTO availability (day,is_blocked,max_orders,note) VALUES ($1,$2,$3,$4)
     ON CONFLICT (day) DO UPDATE SET is_blocked=$2, max_orders=$3, note=$4`,
    [req.params.day, !!is_blocked, max_orders, note]);
  res.json({ ok: true });
}));

r.delete('/availability/:day', requireOwner, wrap(async (req, res) => {
  await q('DELETE FROM availability WHERE day = $1', [req.params.day]);
  res.json({ ok: true });
}));

r.get('/settings', requireOwner, wrap(async (_req, res) => {
  const { rows } = await q('SELECT key, value FROM settings');
  res.json(Object.fromEntries(rows.map((x) => [x.key, x.value])));
}));

r.put('/settings', requireOwner, wrap(async (req, res) => {
  const allowed = ['whatsapp_number', 'min_lead_hours', 'orders_closed', 'closed_message',
    'announcement', 'delivery_zones', 'address', 'instagram'];
  for (const [k, v] of Object.entries(req.body || {})) {
    if (!allowed.includes(k)) continue;
    await q(`INSERT INTO settings (key,value) VALUES ($1,$2::jsonb)
             ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value`, [k, JSON.stringify(v)]);
  }
  res.json({ ok: true });
}));

r.get('/reviews', requireOwner, wrap(async (_req, res) => {
  const { rows } = await q('SELECT * FROM reviews ORDER BY created_at DESC');
  res.json(rows);
}));

r.post('/reviews', requireOwner, wrap(async (req, res) => {
  const { author, body, rating = 5 } = req.body || {};
  if (!author) return res.status(400).json({ error: 'VALIDATION' });
  await q('INSERT INTO reviews (author, body, rating) VALUES ($1,$2,$3)', [author, body || null, rating]);
  res.status(201).json({ ok: true });
}));

r.patch('/reviews/:id', requireOwner, wrap(async (req, res) => {
  await q('UPDATE reviews SET is_visible = $2 WHERE id = $1', [req.params.id, !!req.body?.is_visible]);
  res.json({ ok: true });
}));

export default r;
__AC_EOF__
mkdir -p "api/scripts"
cat > "api/scripts/import-images.js" <<'__AC_EOF__'
// Import en masse : npm run import-images -- <dossier>
// Nommer les fichiers d'après le slug du produit : plateau-sale-mixte.jpg, plateau-sale-mixte-2.jpg …
// (le fichier sans suffixe ou "-1" devient la couverture). Remplace les images existantes du produit.
import fs from 'node:fs';
import path from 'node:path';
import { pool, q } from '../src/db.js';
import { ensureImagesTable, saveImage, deleteUnused } from '../src/images.js';

const dir = process.argv[2];
if (!dir || !fs.existsSync(dir)) { console.error('Usage: npm run import-images -- <dossier>'); process.exit(1); }

await ensureImagesTable();
const files = fs.readdirSync(dir).filter((f) => /\.(jpe?g|png|webp|heic|avif|gif)$/i.test(f)).sort();
const bySlug = new Map();
for (const f of files) {
  const base = path.parse(f).name.toLowerCase();
  const slug = base.replace(/-\d+$/, '');
  bySlug.set(slug, [...(bySlug.get(slug) || []), f]);
}

let total = 0;
for (const [slug, list] of bySlug) {
  // couverture d'abord : "slug.jpg" ou "slug-1.jpg", puis -2, -3…
  const rank = (f) => Number(path.parse(f).name.match(/-(\d+)$/)?.[1] ?? 1);
  list.sort((a, b) => rank(a) - rank(b));
  const { rows: [p] } = await q('SELECT id, images FROM products WHERE slug = $1', [slug]);
  if (!p) { console.warn(`- ignoré (aucun produit "${slug}") : ${list.join(', ')}`); continue; }
  const urls = [];
  for (const f of list.slice(0, 5)) {
    try {
      const r = await saveImage(fs.readFileSync(path.join(dir, f)));
      urls.push(r.url); total += r.bytes;
      console.log(`✓ ${f} → ${r.url} (${Math.round(r.bytes / 1024)} Ko, ${r.width}×${r.height})`);
    } catch (e) { console.warn(`✗ ${f} : ${e.message}`); }
  }
  if (urls.length) {
    await q('UPDATE products SET images = $2 WHERE id = $1', [p.id, urls]);
    await deleteUnused(p.images);
  }
}
console.log(`Terminé : ${Math.round(total / 1024)} Ko stockés au total.`);
await pool.end();
__AC_EOF__
mkdir -p "web/src/admin"
cat > "web/src/admin/Products.jsx" <<'__AC_EOF__'
import { useEffect, useState } from 'react';
import { api, dt } from '../api';
import { useMe } from './AdminLayout';
import { useToast } from '../components/ui';

const kb = (n) => `${Math.round(n / 1024)} Ko`;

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
        const res = await fetch('/api/admin/images', { method: 'POST', credentials: 'include', headers: { 'Content-Type': file.type || 'image/jpeg' }, body: file });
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
mkdir -p "web/src/pages"
cat > "web/src/pages/Product.jsx" <<'__AC_EOF__'
import { useEffect, useState } from 'react';
import { Link, useNavigate, useParams } from 'react-router-dom';
import { api, dt } from '../api';
import { useI18n } from '../i18n';
import { useCart } from '../store';
import { Qty, Icon, useToast } from '../components/ui';
import { useSettings } from '../components/Layout';
import { waChat } from '../whatsapp';

export default function Product() {
  const { slug } = useParams();
  const nav = useNavigate();
  const { t, pick } = useI18n();
  const settings = useSettings();
  const add = useCart((s) => s.add);
  const [p, setP] = useState(null);
  const [missing, setMissing] = useState(false);
  const [vid, setVid] = useState(null);
  const [qty, setQty] = useState(1);
  const [pic, setPic] = useState(0);
  const [toast, toastNode] = useToast();

  useEffect(() => {
    api.get(`/products/${slug}`).then((d) => { setP(d); setVid(d.variants[0]?.id); }).catch(() => setMissing(true));
  }, [slug]);

  if (missing) return <div className="container section"><p>{t('none')}</p><Link to="/catalogue" className="btn btn-ghost">{t('nav_catalogue')}</Link></div>;
  if (!p) return <div className="container section muted">{t('loading')}</div>;

  const v = p.variants.find((x) => x.id === vid);
  const name = pick(p, 'name');
  const addToCart = () => {
    add({ variantId: v.id, productId: p.id, name, label: v.label, price: Number(v.price), qty, image: p.images?.[0] || null });
    return true;
  };

  return (
    <div className="container section" style={{ maxWidth: 760 }}>
      <Link to="/catalogue" className="muted">← {t('nav_catalogue')}</Link>
      <div className="card" style={{ marginTop: 16 }}>
        <div className="pcard-img" style={{ aspectRatio: '4/5', maxHeight: 560 }}>
          {p.images?.[pic] ? <img src={p.images[pic]} alt={name} style={{ objectFit: 'cover', width: '100%', height: '100%' }} /> : <span className="ph" aria-hidden="true">{name.slice(0, 1)}</span>}
        </div>
        {p.images?.length > 1 && (
          <div className="row" style={{ padding: '12px 24px 0' }}>
            {p.images.map((u, i) => (
              <button key={u} type="button" className="icon-btn" aria-label={`Photo ${i + 1}`} aria-pressed={i === pic} onClick={() => setPic(i)}
                style={{ width: 56, height: 56, padding: 0, borderRadius: 10, overflow: 'hidden', outline: i === pic ? '2px solid var(--c-primary)' : '1px solid var(--c-border)' }}>
                <img src={u} alt="" style={{ width: '100%', height: '100%', objectFit: 'cover' }} />
              </button>
            ))}
          </div>
        )}
        <div className="stack" style={{ padding: 24 }}>
          <h1 style={{ fontSize: '2.2rem' }}>{name}</h1>
          <p className="muted">{pick(p, 'description')}</p>
          <div>
            <div className="label" id="size-l">{t('size')}</div>
            <div className="variant-opts" role="radiogroup" aria-labelledby="size-l" style={{ marginTop: 8 }}>
              {p.variants.map((x) => (
                <button key={x.id} role="radio" aria-checked={x.id === vid} className={`chip ${x.id === vid ? 'on' : ''}`} onClick={() => setVid(x.id)}>
                  {x.label} — {dt(x.price)}
                </button>
              ))}
            </div>
          </div>
          <div className="row"><span className="label">{t('qty')}</span><Qty value={qty} onChange={(n) => setQty(Math.max(1, Math.min(100, n)))} /></div>
          <p className="notice">⏱ {t('lead', p.lead_time_hours)}</p>
          <p className="price" style={{ fontSize: '1.4rem' }}>{dt(Number(v?.price || 0) * qty)}</p>
          <button className="btn btn-primary btn-block" onClick={() => { addToCart(); toast('✓'); }}>{t('add_to_order')}</button>
          <button className="btn btn-ghost btn-block" onClick={() => { addToCart(); nav('/commander'); }}>{t('cta_order')}</button>
          {settings.whatsapp_number && (
            <a className="btn btn-wa btn-block" target="_blank" rel="noreferrer"
               href={waChat(settings.whatsapp_number, `${t('unit_wa_hello')}\n${name} (${v?.label}) × ${qty}`)}>
              <Icon name="wa" /> {t('ask_wa')}
            </a>
          )}
        </div>
      </div>
      {toastNode}
    </div>
  );
}
__AC_EOF__
echo "✅ Fichiers mis à jour. Suite : cd api && npm install   (installe sharp), puis relancer npm run dev"
