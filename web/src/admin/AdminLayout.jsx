import { createContext, useContext, useEffect, useState } from 'react';
import { NavLink, Outlet, useNavigate } from 'react-router-dom';
import { api } from '../api';
import { Icon } from '../components/ui';

const Me = createContext(null);
export const useMe = () => useContext(Me);

export const STATUS = {
  new: 'Nouvelle', confirmed: 'Confirmée', preparing: 'En préparation',
  ready: 'Prête', delivered: 'Livrée / retirée', cancelled: 'Annulée',
};

export default function AdminLayout() {
  const nav = useNavigate();
  const [me, setMe] = useState(undefined);

  useEffect(() => {
    document.title = 'Admin — Arts Cuisine';
    // L'admin est en français (LTR), quelle que soit la langue du site public
    document.documentElement.dir = 'ltr'; document.documentElement.lang = 'fr';
    const restore = () => {
      let l = 'fr'; try { l = localStorage.getItem('ac-lang') || 'fr'; } catch { /* ignore */ }
      document.documentElement.dir = l === 'ar' ? 'rtl' : 'ltr'; document.documentElement.lang = l;
    };
    const m = document.createElement('meta'); m.name = 'robots'; m.content = 'noindex,nofollow';
    document.head.appendChild(m);
    api.get('/admin/me').then(setMe).catch(() => nav('/admin/login', { replace: true }));
    return () => { m.remove(); restore(); };
  }, [nav]);

  if (!me) return <div className="login muted">Chargement…</div>;
  const owner = me.role === 'owner';
  const links = [
    ['/admin', 'home', 'Tableau de bord', true],
    ['/admin/orders', 'list', 'Commandes'],
    owner && ['/admin/products', 'box', 'Produits'],
    owner && ['/admin/calendar', 'cal', 'Calendrier'],
    owner && ['/admin/settings', 'gear', 'Paramètres'],
  ].filter(Boolean);
  const logout = async () => { await api.post('/admin/logout'); nav('/admin/login'); };

  return (
    <Me.Provider value={me}>
      <div className="admin">
        <aside className="admin-side">
          <div className="logo" style={{ marginBottom: 16 }}>Arts Cuisine</div>
          {links.map(([to, ic, label, end]) => <NavLink key={to} to={to} end={end}><Icon name={ic} /> {label}</NavLink>)}
          <button className="btn btn-ghost btn-sm" style={{ marginTop: 'auto' }} onClick={logout}><Icon name="out" /> Déconnexion</button>
        </aside>
        <div className="admin-main"><Outlet /></div>
        <nav className="tabbar" aria-label="Admin">
          {links.map(([to, ic, label, end]) => <NavLink key={to} to={to} end={end}><Icon name={ic} />{label.split(' ')[0]}</NavLink>)}
          <a href="#out" onClick={(e) => { e.preventDefault(); logout(); }}><Icon name="out" />Quitter</a>
        </nav>
      </div>
    </Me.Provider>
  );
}
