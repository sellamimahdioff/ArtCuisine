import { createContext, useContext, useEffect, useState } from 'react';
import { Link, NavLink, Outlet } from 'react-router-dom';
import { api } from '../api';
import { useI18n } from '../i18n';
import { useCart } from '../store';
import { Icon } from './ui';
import { waChat } from '../whatsapp';

const SettingsCtx = createContext({});
export const useSettings = () => useContext(SettingsCtx);

export default function Layout() {
  const { t, lang, setLang } = useI18n();
  const count = useCart((s) => s.items.reduce((n, i) => n + i.qty, 0));
  const [settings, setSettings] = useState({});
  useEffect(() => { api.get('/settings/public').then(setSettings).catch(() => {}); }, []);

  return (
    <SettingsCtx.Provider value={settings}>
      {settings.announcement && <div className="banner">{settings.announcement}</div>}
      <header className="header">
        <div className="container header-in">
          <Link to="/" className="logo" aria-label={t('brand')}>Arts Cuisine</Link>
          <nav className="nav" aria-label="Navigation principale">
            <NavLink to="/catalogue">{t('nav_catalogue')}</NavLink>
            <NavLink to="/commander">{t('nav_order')}</NavLink>
            <a href="/#avis">{t('nav_reviews')}</a>
          </nav>
          <button className="lang-btn" onClick={() => setLang(lang === 'fr' ? 'ar' : 'fr')}>{t('lang')}</button>
          <Link to="/panier" className="icon-btn" aria-label={`${t('cart')} (${count})`}>
            <Icon name="cart" />
            {count > 0 && <span className="badge-count">{count}</span>}
          </Link>
        </div>
      </header>
      <main><Outlet /></main>
      <footer className="footer">
        <div className="container stack">
          <div className="logo" style={{ marginInlineEnd: 0 }}>Arts Cuisine</div>
          <p>📍 {t('footer')} — {t('homemade')}</p>
          {settings.instagram && <a href={settings.instagram} target="_blank" rel="noreferrer">Instagram @arts.cuisine</a>}
          <p style={{ fontSize: '.8rem' }}>© {new Date().getFullYear()} Arts Cuisine by Ameni Affes</p>
        </div>
      </footer>
      {settings.whatsapp_number && (
        <a className="wa-float" href={waChat(settings.whatsapp_number)} target="_blank" rel="noreferrer" aria-label="WhatsApp">
          <Icon name="wa" />
        </a>
      )}
    </SettingsCtx.Provider>
  );
}
