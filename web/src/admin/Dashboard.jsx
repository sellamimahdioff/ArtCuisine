import { useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { api, dt } from '../api';
import { useMe, STATUS } from './AdminLayout';
import { StatusBadge, Icon } from '../components/ui';
import { waChat } from '../whatsapp';

export default function Dashboard() {
  const me = useMe();
  const [stats, setStats] = useState(null);
  const [orders, setOrders] = useState([]);

  useEffect(() => {
    api.get('/admin/stats').then(setStats).catch(() => {});
    api.get('/admin/orders?status=new').then(setOrders).catch(() => {});
  }, []);

  const today = new Date().toLocaleDateString('fr-FR', { weekday: 'long', day: 'numeric', month: 'long' });
  return (
    <div className="stack">
      <div className="row between"><h1 style={{ fontSize: '2rem' }}>Bonjour {me.email.split('@')[0]}</h1><span className="muted">{today}</span></div>
      {stats && (
        <div className="kpis">
          <div className="card kpi"><b>{stats.new}</b>Nouvelles</div>
          <div className="card kpi"><b>{stats.toDeliver}</b>À livrer</div>
          <div className="card kpi"><b>{stats.preparing}</b>En préparation</div>
          <div className="card kpi"><b>{dt(stats.monthTotal)}</b>Ce mois</div>
        </div>
      )}
      <h2 style={{ fontSize: '1.5rem' }}>Commandes à traiter</h2>
      <div className="card">
        {orders.length === 0 && <p className="muted" style={{ padding: 16 }}>Aucune nouvelle commande.</p>}
        {orders.map((o) => (
          <div className="order-row" key={o.id}>
            <div className="row between"><strong>{o.ref} · {o.customer_name}</strong><StatusBadge status={o.status} label={STATUS[o.status]} /></div>
            <div className="muted">{o.delivery_date} · {o.time_slot.replace('-', 'h-')}h · {o.mode === 'delivery' ? 'Livraison' : 'Retrait'}</div>
            <div className="row between">
              <strong className="price">{dt(o.total)}</strong>
              <div className="row">
                <a className="btn btn-wa btn-sm" target="_blank" rel="noreferrer" href={waChat(o.whatsapp || o.phone)}><Icon name="wa" /> WhatsApp</a>
                <Link className="btn btn-ghost btn-sm" to={`/admin/orders/${o.id}`}>Ouvrir</Link>
              </div>
            </div>
          </div>
        ))}
      </div>
      {stats?.top?.length > 0 && (
        <>
          <h2 style={{ fontSize: '1.5rem' }}>Produits les plus commandés (mois)</h2>
          <div className="card">{stats.top.map((t) => <div key={t.name} className="order-row row between"><span>{t.name}</span><strong>× {t.qty}</strong></div>)}</div>
        </>
      )}
    </div>
  );
}
