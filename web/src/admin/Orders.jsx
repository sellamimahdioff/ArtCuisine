import { useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { api, dt } from '../api';
import { STATUS } from './AdminLayout';
import { StatusBadge } from '../components/ui';

export default function Orders() {
  const [status, setStatus] = useState('');
  const [date, setDate] = useState('');
  const [search, setSearch] = useState('');
  const [rows, setRows] = useState(null);

  useEffect(() => {
    const id = setTimeout(() => {
      const qs = new URLSearchParams();
      if (status) qs.set('status', status);
      if (date) qs.set('date', date);
      if (search) qs.set('q', search);
      api.get('/admin/orders?' + qs).then(setRows).catch(() => setRows([]));
    }, 200);
    return () => clearTimeout(id);
  }, [status, date, search]);

  const exportCsv = () => {
    const head = ['ref', 'statut', 'client', 'téléphone', 'date', 'créneau', 'mode', 'total'];
    const lines = (rows || []).map((o) => [o.ref, STATUS[o.status], o.customer_name, o.phone, o.delivery_date, o.time_slot, o.mode, o.total]
      .map((v) => `"${String(v).replace(/"/g, '""')}"`).join(','));
    const blob = new Blob(['﻿' + [head.join(','), ...lines].join('\n')], { type: 'text/csv;charset=utf-8' });
    const a = document.createElement('a'); a.href = URL.createObjectURL(blob); a.download = 'commandes.csv'; a.click();
  };

  return (
    <div className="stack">
      <div className="row between"><h1 style={{ fontSize: '2rem' }}>Commandes</h1><button className="btn btn-ghost btn-sm" onClick={exportCsv}>Export CSV</button></div>
      <div className="row">
        <input className="input grow" type="search" placeholder="Nom, téléphone, référence" aria-label="Recherche" value={search} onChange={(e) => setSearch(e.target.value)} />
        <select className="input" style={{ width: 'auto' }} aria-label="Statut" value={status} onChange={(e) => setStatus(e.target.value)}>
          <option value="">Tous les statuts</option>
          {Object.entries(STATUS).map(([k, v]) => <option key={k} value={k}>{v}</option>)}
        </select>
        <input className="input" style={{ width: 'auto' }} type="date" aria-label="Date de livraison" value={date} onChange={(e) => setDate(e.target.value)} />
      </div>
      <div className="card">
        {rows === null && <p className="muted" style={{ padding: 16 }}>Chargement…</p>}
        {rows?.length === 0 && <p className="muted" style={{ padding: 16 }}>Aucune commande.</p>}
        {rows?.map((o) => (
          <Link to={`/admin/orders/${o.id}`} className="order-row" key={o.id}>
            <div className="row between"><strong>{o.ref} · {o.customer_name}</strong><StatusBadge status={o.status} label={STATUS[o.status]} /></div>
            <div className="row between muted"><span>{o.delivery_date} · {o.time_slot.replace('-', 'h-')}h · {o.mode === 'delivery' ? 'Livraison' : 'Retrait'}</span><strong className="price">{dt(o.total)}</strong></div>
          </Link>
        ))}
      </div>
    </div>
  );
}
