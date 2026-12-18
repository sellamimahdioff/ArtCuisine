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
