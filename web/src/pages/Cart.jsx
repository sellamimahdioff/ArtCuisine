import { Link } from 'react-router-dom';
import { dt } from '../api';
import { useI18n } from '../i18n';
import { useCart } from '../store';
import { Qty, Icon } from '../components/ui';

export default function Cart() {
  const { t } = useI18n();
  const { items, setQty, remove } = useCart();
  const subtotal = items.reduce((n, i) => n + i.qty * i.price, 0);

  return (
    <div className="container section stack" style={{ maxWidth: 720 }}>
      <h1 style={{ fontSize: '2.2rem' }}>{t('my_order')}</h1>
      {items.length === 0 ? (
        <>
          <p className="muted">{t('empty_cart')}</p>
          <Link to="/catalogue" className="btn btn-primary">{t('cta_catalogue')}</Link>
        </>
      ) : (
        <>
          <div className="card">
            {items.map((i) => (
              <div className="line" key={i.variantId}>
                <div className="thumb" aria-hidden="true">{i.name.slice(0, 1)}</div>
                <div>
                  <strong>{i.name}</strong>
                  <div className="muted">{i.label} · {dt(i.price)}</div>
                  <Qty value={i.qty} onChange={(n) => setQty(i.variantId, n)} />
                </div>
                <div className="stack" style={{ textAlign: 'end' }}>
                  <strong>{dt(i.price * i.qty)}</strong>
                  <button className="icon-btn" aria-label="Supprimer" onClick={() => remove(i.variantId)}><Icon name="trash" /></button>
                </div>
              </div>
            ))}
          </div>
          <div className="card" style={{ padding: 24 }}>
            <div className="row between"><span>{t('subtotal')}</span><strong>{dt(subtotal)}</strong></div>
            <div className="row between muted"><span>{t('delivery')}</span><span>{t('to_confirm')}</span></div>
            <hr style={{ border: 0, borderTop: '1px solid var(--c-border)' }} />
            <div className="row between"><strong>{t('total_est')}</strong><strong className="price" style={{ fontSize: '1.3rem' }}>{dt(subtotal)}</strong></div>
          </div>
          <p className="notice">{t('no_payment')}</p>
          <Link to="/commander" className="btn btn-primary btn-block">{t('continue')}</Link>
        </>
      )}
    </div>
  );
}
