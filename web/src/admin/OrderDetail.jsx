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
