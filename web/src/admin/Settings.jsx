import { useEffect, useState } from 'react';
import { api } from '../api';
import { useToast } from '../components/ui';

export default function Settings() {
  const [s, setS] = useState(null);
  const [reviews, setReviews] = useState([]);
  const [nr, setNr] = useState({ author: '', body: '' });
  const [toast, toastNode] = useToast();

  const loadReviews = () => api.get('/admin/reviews').then(setReviews);
  useEffect(() => { api.get('/admin/settings').then(setS).catch(() => {}); loadReviews().catch(() => {}); }, []);
  if (!s) return <p className="muted">Chargement…</p>;

  const set = (k, v) => setS((x) => ({ ...x, [k]: v }));
  const save = async (e) => {
    e.preventDefault();
    if (!/^216\d{8}$/.test(String(s.whatsapp_number))) return toast('Numéro WhatsApp : format 216XXXXXXXX');
    await api.put('/admin/settings', s); toast('Paramètres enregistrés');
  };
  const addReview = async (e) => {
    e.preventDefault(); await api.post('/admin/reviews', nr); setNr({ author: '', body: '' }); loadReviews();
  };

  return (
    <div className="stack" style={{ maxWidth: 640 }}>
      <h1 style={{ fontSize: '2rem' }}>Paramètres</h1>
      <form className="card stack" style={{ padding: 20 }} onSubmit={save}>
        <label>Numéro WhatsApp de commande (216XXXXXXXX)<input className="input" inputMode="numeric" value={s.whatsapp_number || ''} onChange={(e) => set('whatsapp_number', e.target.value.replace(/\D/g, ''))} dir="ltr" /></label>
        <label>Bandeau d'annonce<input className="input" value={s.announcement || ''} onChange={(e) => set('announcement', e.target.value)} /></label>
        <label>Délai minimum (heures)<input className="input" type="number" min="0" value={s.min_lead_hours ?? 48} onChange={(e) => set('min_lead_hours', Number(e.target.value))} /></label>
        <label>Zones de livraison (une par ligne)<textarea className="input" rows={5} value={(s.delivery_zones || []).join('\n')} onChange={(e) => set('delivery_zones', e.target.value.split('\n').map((x) => x.trim()).filter(Boolean))} /></label>
        <label>Adresse de retrait<input className="input" value={s.address || ''} onChange={(e) => set('address', e.target.value)} /></label>
        <label>Lien Instagram<input className="input" type="url" value={s.instagram || ''} onChange={(e) => set('instagram', e.target.value)} /></label>
        <label className="check"><input type="checkbox" checked={!!s.orders_closed} onChange={(e) => set('orders_closed', e.target.checked)} /> Commandes fermées</label>
        {s.orders_closed && <label>Message affiché<input className="input" value={s.closed_message || ''} onChange={(e) => set('closed_message', e.target.value)} /></label>}
        <button className="btn btn-primary">Enregistrer</button>
      </form>

      <h2 style={{ fontSize: '1.5rem' }}>Avis clients</h2>
      <form className="card stack" style={{ padding: 20 }} onSubmit={addReview}>
        <input className="input" placeholder="Prénom du client" required value={nr.author} onChange={(e) => setNr({ ...nr, author: e.target.value })} />
        <textarea className="input" placeholder="Avis" required value={nr.body} onChange={(e) => setNr({ ...nr, body: e.target.value })} />
        <button className="btn btn-ghost btn-sm">Ajouter l'avis</button>
      </form>
      <div className="card">
        {reviews.map((r) => (
          <div className="order-row row between" key={r.id}>
            <span><strong>{r.author}</strong> — {r.body}</span>
            <button className="btn btn-ghost btn-sm" onClick={async () => { await api.patch(`/admin/reviews/${r.id}`, { is_visible: !r.is_visible }); loadReviews(); }}>{r.is_visible ? 'Masquer' : 'Afficher'}</button>
          </div>
        ))}
      </div>
      {toastNode}
    </div>
  );
}
