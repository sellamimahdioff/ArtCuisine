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
