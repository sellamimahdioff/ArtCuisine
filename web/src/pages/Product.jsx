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
