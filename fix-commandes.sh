#!/usr/bin/env bash
# Correctif : commandes enregistrées (anti-spam qui bloquait en silence) + message WhatsApp sans emojis
# À lancer depuis la RACINE du projet (dossier contenant api/ et web/) : bash fix-commandes.sh
set -euo pipefail
[ -d api ] && [ -d web ] || { echo "Lancez ce script depuis la racine du projet (api/ et web/ attendus)"; exit 1; }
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
mkdir -p "web/src/pages"
cat > "web/src/pages/Checkout.jsx" <<'__AC_EOF__'
import { useEffect, useMemo, useState } from 'react';
import { Link, useNavigate } from 'react-router-dom';
import { api, dt } from '../api';
import { useI18n } from '../i18n';
import { useCart } from '../store';
import { Field } from '../components/ui';
import { useSettings } from '../components/Layout';
import { buildMessage } from '../whatsapp';

const SLOTS = [['09-12', '09h-12h'], ['12-15', '12h-15h'], ['15-18', '15h-18h'], ['18-20', '18h-20h']];
const DRAFT = 'ac-draft';
const initial = {
  name: '', phone: '', waSame: true, whatsapp: '', email: '', occasion: '', people: '',
  deliveryDate: '', timeSlot: '12-15', cakeMsg: '', allergies: '', mode: 'pickup', address: '', zone: '', note: '',
  consent: false, hp: '',
};

const digits = (s) => String(s).replace(/\D/g, '').replace(/^216/, '');
const fmtPhone = (s) => { const d = digits(s); return d.length === 8 ? `+216 ${d.slice(0, 2)} ${d.slice(2, 5)} ${d.slice(5)}` : s; };
const isoDate = (d) => d.toISOString().slice(0, 10);

export default function Checkout() {
  const { t } = useI18n();
  const nav = useNavigate();
  const settings = useSettings();
  const { items, clear } = useCart();
  const [step, setStep] = useState(1);
  const [form, setForm] = useState(() => {
    try { return { ...initial, ...JSON.parse(localStorage.getItem(DRAFT) || '{}'), consent: false, hp: '' }; } catch { return initial; }
  });
  const [touched, setTouched] = useState({});
  const [unavailable, setUnavailable] = useState([]);
  const [busy, setBusy] = useState(false);
  const [serverErr, setServerErr] = useState('');

  const set = (k) => (e) => setForm((f) => ({ ...f, [k]: e.target.type === 'checkbox' ? e.target.checked : e.target.value }));
  const blur = (k) => () => setTouched((x) => ({ ...x, [k]: true }));

  useEffect(() => { try { localStorage.setItem(DRAFT, JSON.stringify({ ...form, consent: false })); } catch { /* ignore */ } }, [form]);
  useEffect(() => { api.get('/availability?from=' + isoDate(new Date())).then(setUnavailable).catch(() => {}); }, []);

  const minDate = useMemo(() => {
    const d = new Date();
    d.setDate(d.getDate() + Math.ceil(Number(settings.min_lead_hours ?? 48) / 24));
    return isoDate(d);
  }, [settings.min_lead_hours]);
  const subtotal = items.reduce((n, i) => n + i.qty * i.price, 0);

  const errors = {
    name: form.name.trim().length < 3 ? t('err_name') : '',
    phone: digits(form.phone).length !== 8 ? t('err_phone') : '',
    whatsapp: !form.waSame && digits(form.whatsapp).length !== 8 ? t('err_phone') : '',
    email: form.email && !/^\S+@\S+\.\S+$/.test(form.email) ? t('err_email') : '',
    deliveryDate: !form.deliveryDate || form.deliveryDate < minDate ? t('err_date') : unavailable.includes(form.deliveryDate) ? t('err_DATE_UNAVAILABLE') : '',
    address: form.mode === 'delivery' && form.address.trim().length < 3 ? t('err_addr') : '',
  };
  const stepFields = { 1: ['name', 'phone', 'whatsapp', 'email'], 2: ['deliveryDate'], 3: ['address'] };
  const stepValid = (s) => stepFields[s].every((k) => !errors[k]);
  const show = (k) => (touched[k] ? errors[k] : '');
  const next = () => {
    setTouched((x) => ({ ...x, ...Object.fromEntries(stepFields[step].map((k) => [k, true])) }));
    if (stepValid(step)) setStep(step + 1);
  };

  if (items.length === 0)
    return (
      <div className="container section stack" style={{ maxWidth: 640 }}>
        <p className="muted">{t('empty_cart')}</p>
        <Link to="/catalogue" className="btn btn-primary">{t('cta_catalogue')}</Link>
      </div>
    );

  if (settings.orders_closed)
    return <div className="container section"><div className="notice">{settings.closed_message || t('closed')}</div></div>;

  const submit = async () => {
    setServerErr('');
    if (!stepValid(3) || !form.consent) { setTouched((x) => ({ ...x, address: true, consent: true })); return; }
    setBusy(true);
    try {
      const phone = fmtPhone(form.phone);
      const payload = {
        name: form.name.trim(), phone, whatsapp: form.waSame ? phone : fmtPhone(form.whatsapp),
        email: form.email, occasion: form.occasion, peopleCount: form.people ? Number(form.people) : undefined,
        deliveryDate: form.deliveryDate, timeSlot: form.timeSlot, mode: form.mode,
        address: form.mode === 'delivery' ? form.address : '', zone: form.mode === 'delivery' ? form.zone : '',
        allergies: form.allergies, note: [form.cakeMsg && `Message: ${form.cakeMsg}`, form.note].filter(Boolean).join(' | '),
        hp: form.hp,
        items: items.map((i) => ({ variantId: i.variantId, qty: i.qty })),
      };
      const order = await api.post('/orders', payload);
      const slotLabel = SLOTS.find((s) => s[0] === form.timeSlot)[1];
      const message = buildMessage({ t, ref: order.ref, form: { ...form, phone }, items, total: order.total || subtotal, slotLabel });
      sessionStorage.setItem('ac-last', JSON.stringify({ ref: order.ref, message, number: settings.whatsapp_number }));
      clear();
      try { localStorage.removeItem(DRAFT); } catch { /* ignore */ }
      nav('/confirmation');
    } catch (e) {
      setServerErr(t(`err_${e.message}`) === `err_${e.message}` ? t('err_generic') : t(`err_${e.message}`));
    } finally { setBusy(false); }
  };

  const inv = (k) => (show(k) ? { 'aria-invalid': true, 'aria-describedby': `${k}-err` } : {});

  return (
    <div className="container section" style={{ maxWidth: 640 }}>
      <h1 style={{ fontSize: '2.2rem' }}>{t('cta_order')}</h1>
      <div className="progress" aria-hidden="true">{[1, 2, 3].map((n) => <i key={n} className={n <= step ? 'on' : ''} />)}</div>
      <h2 style={{ fontSize: '1.5rem' }}>{step}/3 — {t(`step${step}`)}</h2>

      <div className="stack card" style={{ padding: 24, marginTop: 8 }}>
        {/* honeypot */}
        <input name="hp_x7q" value={form.hp} onChange={set('hp')} tabIndex={-1} autoComplete="off" data-lpignore="true" data-1p-ignore="true" aria-hidden="true" style={{ position: 'absolute', insetInlineStart: '-9999px' }} />

        {step === 1 && (
          <>
            <Field id="name" label={t('name')} error={show('name')}><input id="name" className="input" autoComplete="name" value={form.name} onChange={set('name')} onBlur={blur('name')} {...inv('name')} /></Field>
            <Field id="phone" label={t('phone')} error={show('phone')}><input id="phone" className="input" type="tel" inputMode="numeric" autoComplete="tel" placeholder="+216 20 123 456" value={form.phone} onChange={set('phone')} onBlur={blur('phone')} {...inv('phone')} dir="ltr" /></Field>
            <label className="check"><input type="checkbox" checked={form.waSame} onChange={set('waSame')} /> {t('wa_same')}</label>
            {!form.waSame && <Field id="whatsapp" label={t('wa_phone')} error={show('whatsapp')}><input id="whatsapp" className="input" type="tel" inputMode="numeric" value={form.whatsapp} onChange={set('whatsapp')} onBlur={blur('whatsapp')} {...inv('whatsapp')} dir="ltr" /></Field>}
            <Field id="email" label={t('email')} error={show('email')}><input id="email" className="input" type="email" autoComplete="email" value={form.email} onChange={set('email')} onBlur={blur('email')} {...inv('email')} /></Field>
          </>
        )}

        {step === 2 && (
          <>
            <div className="notice">
              {items.map((i) => <div key={i.variantId}>• {i.name} ({i.label}) × {i.qty} — {dt(i.price * i.qty)}</div>)}
              <div style={{ marginTop: 6 }}><Link to="/panier" style={{ textDecoration: 'underline' }}>{t('my_order')}</Link></div>
            </div>
            <Field id="occasion" label={t('occasion')}>
              <select id="occasion" className="input" value={form.occasion} onChange={set('occasion')}>
                <option value="">—</option>
                {t('occasions').map((o) => <option key={o}>{o}</option>)}
              </select>
            </Field>
            <Field id="people" label={t('people')}><input id="people" className="input" type="number" min="1" inputMode="numeric" value={form.people} onChange={set('people')} /></Field>
            <Field id="deliveryDate" label={t('date')} error={show('deliveryDate')}>
              <input id="deliveryDate" className="input" type="date" min={minDate} value={form.deliveryDate} onChange={set('deliveryDate')} onBlur={blur('deliveryDate')} {...inv('deliveryDate')} />
            </Field>
            <Field id="timeSlot" label={t('slot')}>
              <select id="timeSlot" className="input" value={form.timeSlot} onChange={set('timeSlot')}>{SLOTS.map(([v, l]) => <option key={v} value={v}>{l}</option>)}</select>
            </Field>
            <Field id="cakeMsg" label={t('cake_msg')}><input id="cakeMsg" className="input" maxLength={80} value={form.cakeMsg} onChange={set('cakeMsg')} /></Field>
            <Field id="allergies" label={t('allergies')}>
              <input id="allergies" className="input" value={form.allergies} onChange={set('allergies')} />
              <div className="chips" style={{ flexWrap: 'wrap' }}>
                {t('diet').map((d) => <button type="button" key={d} className="chip" onClick={() => setForm((f) => ({ ...f, allergies: f.allergies.includes(d) ? f.allergies : [f.allergies, d].filter(Boolean).join(', ') }))}>{d}</button>)}
              </div>
            </Field>
          </>
        )}

        {step === 3 && (
          <>
            <div className="variant-opts" role="radiogroup" aria-label={t('mode')}>
              {[['pickup', t('pickup')], ['delivery', t('delivery_mode')]].map(([v, l]) => (
                <button key={v} type="button" role="radio" aria-checked={form.mode === v} className={`chip ${form.mode === v ? 'on' : ''}`} onClick={() => setForm((f) => ({ ...f, mode: v }))}>{l}</button>
              ))}
            </div>
            {form.mode === 'delivery' && (
              <>
                <Field id="address" label={t('address')} error={show('address')}><input id="address" className="input" value={form.address} onChange={set('address')} onBlur={blur('address')} {...inv('address')} /></Field>
                <Field id="zone" label={t('zone')}>
                  <select id="zone" className="input" value={form.zone} onChange={set('zone')}>
                    <option value="">—</option>
                    {(settings.delivery_zones || []).map((z) => <option key={z}>{z}</option>)}
                  </select>
                </Field>
              </>
            )}
            <Field id="note" label={t('comment')}><textarea id="note" className="input" value={form.note} onChange={set('note')} /></Field>
            <label className="check"><input type="checkbox" checked={form.consent} onChange={set('consent')} /> {t('consent')}</label>
            {touched.consent && !form.consent && <span className="err" role="alert">{t('consent')}</span>}
            <p className="notice">{t('no_payment')}</p>
            {serverErr && <p className="err" role="alert">{serverErr}</p>}
          </>
        )}
      </div>

      <div className="sticky-bar row between" style={{ marginTop: 16, borderRadius: 16 }}>
        <div><div className="muted" style={{ fontSize: '.8rem' }}>{t('total_est')}</div><strong className="price">{dt(subtotal)}</strong></div>
        <div className="row">
          {step > 1 && <button className="btn btn-ghost" onClick={() => setStep(step - 1)}>{t('back')}</button>}
          {step < 3
            ? <button className="btn btn-primary" onClick={next}>{t('next')}</button>
            : <button className="btn btn-primary" disabled={busy || !form.consent || !stepValid(3)} onClick={submit}>{busy ? t('sending') : t('send')}</button>}
        </div>
      </div>
    </div>
  );
}
__AC_EOF__
mkdir -p "web/src"
cat > "web/src/whatsapp.js" <<'__AC_EOF__'
import { dt } from './api';

export function buildMessage({ t, ref, form, items, total, slotLabel }) {
  const lines = [
    t('unit_wa_hello'),
    `${t('wa_order')} (${t('ref')} : ${ref})`,
    '',
    `${t('wa_name')} : ${form.name}`,
    `${t('wa_tel')} : ${form.phone}`,
    '',
    `${t('wa_items')} :`,
    ...items.map((i) => `- ${i.name} (${i.label}) × ${i.qty} — ${dt(i.price * i.qty)}`),
    '',
    `${t('wa_total')} : ${dt(total)}`,
    '',
    `${t('wa_date')} : ${form.deliveryDate} — ${slotLabel}`,
    `${t('wa_mode')} : ${form.mode === 'delivery' ? `${t('delivery_mode')} — ${[form.zone, form.address].filter(Boolean).join(', ')}` : t('pickup')}`,
  ];
  if (form.occasion) lines.push(`${t('wa_occ')} : ${form.occasion}`);
  if (form.allergies) lines.push(`${t('wa_allergy')} : ${form.allergies}`);
  if (form.cakeMsg) lines.push(`${t('wa_note')} : ${form.cakeMsg}`);
  if (form.note) lines.push(`${form.note}`);
  lines.push('', t('wa_thanks'));
  return lines.join('\n');
}

export const waUrl = (number, text) =>
  `https://wa.me/${String(number || '').replace(/\D/g, '')}?text=${encodeURIComponent(text)}`;

export const waChat = (phone, text = '') => {
  let n = String(phone || '').replace(/\D/g, '');
  if (n.length === 8) n = '216' + n;
  return `https://wa.me/${n}${text ? `?text=${encodeURIComponent(text)}` : ''}`;
};
__AC_EOF__
mkdir -p "web/src"
cat > "web/src/i18n.jsx" <<'__AC_EOF__'
import { createContext, useContext, useEffect, useState } from 'react';

const dict = {
  fr: {
    brand: 'Arts Cuisine',
    nav_catalogue: 'Catalogue', nav_order: 'Commander', nav_reviews: 'Avis',
    hero_title: 'Le fait-maison qui sublime vos occasions',
    hero_sub: 'Salé • Gâteaux • Hlou arbi • Chocolat • Brunch',
    cta_order: 'Commander maintenant', cta_catalogue: 'Voir le catalogue',
    categories: 'Nos catégories', favorites: 'Les coups de cœur',
    how: 'Comment commander ?', how1: 'Choisissez vos produits', how2: 'Remplissez le formulaire', how3: 'Confirmez sur WhatsApp',
    reviews: 'Avis clients', homemade: '100 % fait maison, sans conservateurs',
    all: 'Tout', search: 'Rechercher un produit', from: 'dès', add: 'Ajouter', add_to_order: 'Ajouter à ma commande',
    ask_wa: 'Demander sur WhatsApp', size: 'Taille', qty: 'Quantité', lead: (h) => `Commandez ${h} h à l'avance`,
    my_order: 'Ma commande', empty_cart: 'Votre commande est vide.', subtotal: 'Sous-total',
    delivery: 'Livraison', to_confirm: 'à confirmer', total_est: 'Total estimé', continue: 'Continuer',
    no_payment: 'Le prix final est confirmé par WhatsApp. Aucun paiement en ligne.',
    step1: 'Vos informations', step2: 'Votre commande', step3: 'Livraison ou retrait',
    name: 'Nom et prénom', phone: 'Téléphone', wa_same: 'Mon numéro WhatsApp est le même', wa_phone: 'Numéro WhatsApp', email: 'Email (facultatif)',
    occasion: 'Occasion', people: 'Nombre de personnes', date: 'Date souhaitée', slot: 'Créneau', cake_msg: 'Message / personnalisation',
    allergies: 'Allergies / régime', mode: 'Mode', pickup: 'Retrait à Sfax', delivery_mode: 'Livraison', address: 'Adresse (quartier, rue, repère)',
    zone: 'Zone', comment: 'Commentaire', consent: "J'accepte d'être contacté(e) sur WhatsApp pour confirmer ma commande",
    back: 'Retour', next: 'Suivant', send: 'Envoyer la commande', sending: 'Envoi…',
    done_title: 'Votre commande est prête', ref: 'Réf', last_step: "Dernière étape : envoyez-la à Ameni sur WhatsApp pour confirmation.",
    send_wa: 'Envoyer sur WhatsApp', copy: 'Copier le message', copied: 'Copié', home: "Retour à l'accueil",
    err_name: 'Au moins 3 caractères', err_phone: 'Numéro tunisien à 8 chiffres', err_email: 'Email invalide', err_date: 'Choisissez une date', err_addr: 'Adresse requise',
    err_DATE_UNAVAILABLE: "Cette date n'est plus disponible.", err_TOO_SOON: 'Date trop proche : respectez le délai minimum.',
    err_ORDERS_CLOSED: 'Les commandes sont fermées.', err_generic: 'Une erreur est survenue, réessayez.',
    closed: 'Commandes fermées', pickup_info: 'Retrait à Sfax', loading: 'Chargement…', none: 'Aucun résultat.',
    occasions: ['Anniversaire', 'Mariage', 'Eid', 'Brunch', 'Baby shower', 'Autre'],
    diet: ['Sans gluten', 'Sans lactose', 'Sans fruits secs'],
    footer: 'Sfax • Livraison / Retrait', new_tag: 'Nouveau', eid_tag: 'Eid', best_tag: 'Best-seller',
    cart: 'Panier', lang: 'العربية', unit_wa_hello: 'Bonjour Arts Cuisine', wa_order: 'Je souhaite passer commande', wa_name: 'Nom', wa_tel: 'Tél',
    wa_items: 'Commande', wa_total: 'Total estimé', wa_date: 'Date', wa_mode: 'Mode', wa_occ: 'Occasion', wa_allergy: 'Allergies', wa_note: 'Note', wa_thanks: 'Merci !',
  },
  ar: {
    brand: 'آرتس كوزين',
    nav_catalogue: 'الكتالوغ', nav_order: 'اطلب', nav_reviews: 'آراء الزبائن',
    hero_title: 'نوفر كل الأذواق لضيافاتكم ومناسباتكم',
    hero_sub: 'مالح • حلويات • حلو عربي • شوكولا • برانش',
    cta_order: 'اطلب الآن', cta_catalogue: 'تصفح الكتالوغ',
    categories: 'أصنافنا', favorites: 'المفضلة', how: 'كيف تطلب؟', how1: 'اختر منتجاتك', how2: 'عمّر الاستمارة', how3: 'أكّد عبر واتساب',
    reviews: 'آراء الزبائن', homemade: 'صنع منزلي 100% بدون مواد حافظة',
    all: 'الكل', search: 'ابحث عن منتج', from: 'من', add: 'أضف', add_to_order: 'أضف إلى طلبي',
    ask_wa: 'اسأل عبر واتساب', size: 'الحجم', qty: 'الكمية', lead: (h) => `اطلب قبل ${h} ساعة`,
    my_order: 'طلبي', empty_cart: 'طلبك فارغ.', subtotal: 'المجموع الفرعي', delivery: 'التوصيل', to_confirm: 'يؤكد لاحقا', total_est: 'المجموع التقديري', continue: 'متابعة',
    no_payment: 'لا يوجد دفع إلكتروني: سنؤكد معك الطلب عبر واتساب.',
    step1: 'معلوماتك', step2: 'طلبك', step3: 'التوصيل أو الاستلام',
    name: 'الاسم واللقب', phone: 'الهاتف', wa_same: 'رقم واتساب هو نفسه', wa_phone: 'رقم واتساب', email: 'البريد الإلكتروني (اختياري)',
    occasion: 'المناسبة', people: 'عدد الأشخاص', date: 'التاريخ المطلوب', slot: 'الفترة', cake_msg: 'رسالة / تخصيص',
    allergies: 'حساسية / نظام غذائي', mode: 'الطريقة', pickup: 'الاستلام من صفاقس', delivery_mode: 'التوصيل', address: 'العنوان (الحي، الشارع، معلم)',
    zone: 'المنطقة', comment: 'ملاحظة', consent: 'أوافق على التواصل معي عبر واتساب لتأكيد طلبي',
    back: 'رجوع', next: 'التالي', send: 'إرسال الطلب', sending: 'جاري الإرسال…',
    done_title: 'طلبك جاهز', ref: 'المرجع', last_step: 'الخطوة الأخيرة: أرسله إلى أميمة عبر واتساب للتأكيد.',
    send_wa: 'أرسل عبر واتساب', copy: 'نسخ الرسالة', copied: 'تم النسخ', home: 'العودة للرئيسية',
    err_name: '3 أحرف على الأقل', err_phone: 'رقم تونسي من 8 أرقام', err_email: 'بريد غير صالح', err_date: 'اختر تاريخا', err_addr: 'العنوان مطلوب',
    err_DATE_UNAVAILABLE: 'هذا التاريخ لم يعد متاحا.', err_TOO_SOON: 'التاريخ قريب جدا: احترم الأجل الأدنى.',
    err_ORDERS_CLOSED: 'الطلبات مغلقة.', err_generic: 'حدث خطأ، أعد المحاولة.',
    closed: 'الطلبات مغلقة', pickup_info: 'الاستلام من صفاقس', loading: 'جاري التحميل…', none: 'لا نتائج.',
    occasions: ['عيد ميلاد', 'زفاف', 'عيد', 'برانش', 'استقبال مولود', 'أخرى'],
    diet: ['بدون غلوتين', 'بدون لاكتوز', 'بدون غلال جافة'],
    footer: 'صفاقس • توصيل / استلام', new_tag: 'جديد', eid_tag: 'العيد', best_tag: 'الأكثر طلبا',
    cart: 'السلة', lang: 'Français', unit_wa_hello: 'مرحبا آرتس كوزين', wa_order: 'أرغب في تقديم طلب', wa_name: 'الاسم', wa_tel: 'الهاتف',
    wa_items: 'الطلب', wa_total: 'المجموع التقديري', wa_date: 'التاريخ', wa_mode: 'الطريقة', wa_occ: 'المناسبة', wa_allergy: 'الحساسية', wa_note: 'ملاحظة', wa_thanks: 'شكرا!',
  },
};

const Ctx = createContext(null);

export function I18nProvider({ children }) {
  const [lang, setLang] = useState(() => {
    try { return localStorage.getItem('ac-lang') || 'fr'; } catch { return 'fr'; }
  });
  useEffect(() => {
    document.documentElement.lang = lang;
    document.documentElement.dir = lang === 'ar' ? 'rtl' : 'ltr';
    try { localStorage.setItem('ac-lang', lang); } catch { /* ignore */ }
  }, [lang]);
  const t = (k, ...a) => {
    const v = dict[lang][k] ?? dict.fr[k] ?? k;
    return typeof v === 'function' ? v(...a) : v;
  };
  const pick = (o, field) => (lang === 'ar' && o[`${field}_ar`]) || o[`${field}_fr`];
  return <Ctx.Provider value={{ lang, setLang, t, pick }}>{children}</Ctx.Provider>;
}

export const useI18n = () => useContext(Ctx);
__AC_EOF__
mkdir -p "web/src/admin"
cat > "web/src/admin/OrderDetail.jsx" <<'__AC_EOF__'
import { useCallback, useEffect, useState } from 'react';
import { Link, useParams } from 'react-router-dom';
import { api, dt } from '../api';
import { STATUS } from './AdminLayout';
import { StatusBadge, Icon, useToast } from '../components/ui';
import { waChat } from '../whatsapp';

const MESSAGES = {
  Confirmation: (o) => `Bonjour ${o.customer_name}, votre commande ${o.ref} est confirmée pour le ${o.delivery_date}. Total : ${dt(o.total)}. Merci ! — Arts Cuisine`,
  'Demande de précisions': (o) => `Bonjour ${o.customer_name}, pour votre commande ${o.ref}, pourriez-vous nous préciser : `,
  'Commande prête': (o) => `Bonjour ${o.customer_name}, votre commande ${o.ref} est prête`,
  'En route': (o) => `Bonjour ${o.customer_name}, votre commande ${o.ref} est en route`,
  Remerciement: (o) => `Merci ${o.customer_name} pour votre confiance ! Votre avis nous aide beaucoup`,
};
const FLOW = ['new', 'confirmed', 'preparing', 'ready', 'delivered'];

export default function OrderDetail() {
  const { id } = useParams();
  const [o, setO] = useState(null);
  const [fee, setFee] = useState('');
  const [total, setTotal] = useState('');
  const [dep, setDep] = useState('');
  const [depPaid, setDepPaid] = useState(false);
  const [note, setNote] = useState('');
  const [toast, toastNode] = useToast();

  const load = useCallback(() => api.get(`/admin/orders/${id}`).then((d) => {
    setO(d); setFee(d.delivery_fee); setTotal(d.total); setDep(d.deposit_amount); setDepPaid(d.deposit_paid); setNote(d.internal_note || '');
  }), [id]);
  useEffect(() => { load().catch(() => {}); }, [load]);

  if (!o) return <p className="muted">Chargement…</p>;

  const setStatus = async (status) => {
    let reason;
    if (status === 'cancelled') { reason = window.prompt("Motif d'annulation (obligatoire) :"); if (!reason) return; }
    await api.patch(`/admin/orders/${id}/status`, { status, reason });
    toast('Statut mis à jour'); load();
  };
  const save = async () => {
    await api.patch(`/admin/orders/${id}`, { delivery_fee: Number(fee), total: Number(total), deposit_paid: depPaid, deposit_amount: Number(dep), internal_note: note });
    toast('Enregistré'); load();
  };
  const idx = FLOW.indexOf(o.status);
  const nextStatus = idx >= 0 && idx < FLOW.length - 1 ? FLOW[idx + 1] : null;
  const wa = o.whatsapp || o.phone;

  return (
    <div className="stack" style={{ maxWidth: 760 }}>
      <Link to="/admin/orders" className="muted">← Commandes</Link>
      <div className="row between"><h1 style={{ fontSize: '2rem' }}>{o.ref}</h1><StatusBadge status={o.status} label={STATUS[o.status]} /></div>

      <div className="card stack" style={{ padding: 20 }}>
        <strong>{o.customer_name}</strong>
        <div className="row">
          <a className="btn btn-wa btn-sm" target="_blank" rel="noreferrer" href={waChat(wa)}><Icon name="wa" /> Écrire</a>
          <a className="btn btn-ghost btn-sm" href={`tel:${o.phone.replace(/\s/g, '')}`}>Appeler {o.phone}</a>
        </div>
        <div className="chips" aria-label="Messages prédéfinis">
          {Object.entries(MESSAGES).map(([k, f]) => <a key={k} className="chip" target="_blank" rel="noreferrer" href={waChat(wa, f(o))}>{k}</a>)}
        </div>
      </div>

      <div className="card" style={{ padding: 20 }}>
        <h3>Articles</h3>
        {o.items.map((i) => <div key={i.id} className="row between"><span>{i.name_snapshot} × {i.qty}</span><span>{dt(i.unit_price * i.qty)}</span></div>)}
        <hr style={{ border: 0, borderTop: '1px solid var(--c-border)' }} />
        <div className="row between"><span>Sous-total</span><span>{dt(o.subtotal)}</span></div>
      </div>

      <div className="card stack" style={{ padding: 20 }}>
        <div>📅 {o.delivery_date} · {o.time_slot.replace('-', 'h-')}h</div>
        <div>🚚 {o.mode === 'delivery' ? `Livraison — ${[o.zone, o.address].filter(Boolean).join(', ')}` : 'Retrait à Sfax'}</div>
        {o.occasion && <div>🎂 {o.occasion}{o.people_count ? ` · ${o.people_count} pers.` : ''}</div>}
        {o.allergies && <div>⚠️ {o.allergies}</div>}
        {o.customer_note && <div>📝 {o.customer_note}</div>}
        {o.cancel_reason && <div className="err">Motif d'annulation : {o.cancel_reason}</div>}
      </div>

      <div className="card stack" style={{ padding: 20 }}>
        <div className="row">
          <label className="grow">Frais de livraison (DT)<input className="input" type="number" min="0" step="0.5" value={fee} onChange={(e) => setFee(e.target.value)} /></label>
          <label className="grow">Total final (DT)<input className="input" type="number" min="0" step="0.5" value={total} onChange={(e) => setTotal(e.target.value)} /></label>
        </div>
        <div className="row">
          <label className="check"><input type="checkbox" checked={depPaid} onChange={(e) => setDepPaid(e.target.checked)} /> Acompte reçu</label>
          <input className="input grow" type="number" min="0" step="0.5" aria-label="Montant acompte" value={dep} onChange={(e) => setDep(e.target.value)} />
        </div>
        <label>Notes internes<textarea className="input" value={note} onChange={(e) => setNote(e.target.value)} /></label>
        <button className="btn btn-primary" onClick={save}>Enregistrer</button>
      </div>

      <div className="row">
        {nextStatus && <button className="btn btn-primary" onClick={() => setStatus(nextStatus)}>Passer à : {STATUS[nextStatus]}</button>}
        {o.status !== 'cancelled' && o.status !== 'delivered' && <button className="btn btn-danger" onClick={() => setStatus('cancelled')}>Annuler la commande</button>}
      </div>

      <div className="card" style={{ padding: 20 }}>
        <h3>Historique</h3>
        {o.events.map((e) => (
          <div key={e.id} className="muted" style={{ fontSize: '.88rem' }}>
            {new Date(e.created_at).toLocaleString('fr-FR')} — {e.type === 'status_change' ? `Statut → ${STATUS[e.payload.status]}` : e.type === 'created' ? 'Commande créée' : 'Modification'}
          </div>
        ))}
      </div>
      {toastNode}
    </div>
  );
}
__AC_EOF__
echo "✅ Correctif appliqué. Redémarrez l'API (Ctrl+C puis npm run dev) ; le site se recharge tout seul."
