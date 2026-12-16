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
