import { useEffect, useState } from 'react';
import { api } from '../api';
import { useToast } from '../components/ui';

const iso = (y, m, d) => `${y}-${String(m + 1).padStart(2, '0')}-${String(d).padStart(2, '0')}`;

export default function Calendar() {
  const now = new Date();
  const [ym, setYm] = useState({ y: now.getFullYear(), m: now.getMonth() });
  const [rules, setRules] = useState({});
  const [sel, setSel] = useState(null);
  const [max, setMax] = useState('');
  const [toast, toastNode] = useToast();

  const load = () => api.get('/admin/availability').then((r) => setRules(Object.fromEntries(r.map((x) => [x.day, x]))));
  useEffect(() => { load().catch(() => {}); }, []);

  const first = new Date(ym.y, ym.m, 1);
  const lead = (first.getDay() + 6) % 7; // lundi en premier
  const days = new Date(ym.y, ym.m + 1, 0).getDate();
  const todayIso = iso(now.getFullYear(), now.getMonth(), now.getDate());
  const shift = (n) => setYm(({ y, m }) => { const d = new Date(y, m + n, 1); return { y: d.getFullYear(), m: d.getMonth() }; });

  const apply = async (is_blocked) => {
    await api.put(`/admin/availability/${sel}`, { is_blocked, max_orders: max === '' ? null : Number(max) });
    toast('Calendrier mis à jour'); setSel(null); load();
  };
  const reset = async () => { await api.del(`/admin/availability/${sel}`); setSel(null); load(); };

  return (
    <div className="stack" style={{ maxWidth: 560 }}>
      <h1 style={{ fontSize: '2rem' }}>Calendrier & disponibilités</h1>
      <div className="row between">
        <button className="btn btn-ghost btn-sm" onClick={() => shift(-1)} aria-label="Mois précédent">←</button>
        <strong>{first.toLocaleDateString('fr-FR', { month: 'long', year: 'numeric' })}</strong>
        <button className="btn btn-ghost btn-sm" onClick={() => shift(1)} aria-label="Mois suivant">→</button>
      </div>
      <div className="cal">
        {['L', 'M', 'M', 'J', 'V', 'S', 'D'].map((d, i) => <div key={i} className="dow">{d}</div>)}
        {Array.from({ length: lead }).map((_, i) => <span key={`e${i}`} />)}
        {Array.from({ length: days }, (_, i) => i + 1).map((d) => {
          const k = iso(ym.y, ym.m, d); const r = rules[k];
          return (
            <button key={k} disabled={k < todayIso} className={r?.is_blocked ? 'blocked' : r?.max_orders != null ? 'limited' : ''}
              aria-label={`${k}${r?.is_blocked ? ' bloqué' : ''}`} onClick={() => { setSel(k); setMax(r?.max_orders ?? ''); }}>{d}</button>
          );
        })}
      </div>
      <p className="muted" style={{ fontSize: '.85rem' }}>Rouge = jour bloqué · Orange = capacité limitée</p>
      {sel && (
        <div className="card stack" style={{ padding: 20 }}>
          <strong>{sel}</strong>
          <label>Capacité max. de commandes (vide = illimité)<input className="input" type="number" min="0" value={max} onChange={(e) => setMax(e.target.value)} /></label>
          <div className="row">
            <button className="btn btn-danger btn-sm" onClick={() => apply(true)}>Bloquer ce jour</button>
            <button className="btn btn-primary btn-sm" onClick={() => apply(false)}>Enregistrer la capacité</button>
            <button className="btn btn-ghost btn-sm" onClick={reset}>Réinitialiser</button>
          </div>
        </div>
      )}
      {toastNode}
    </div>
  );
}
