import { useState } from 'react';
import { Link, Navigate } from 'react-router-dom';
import { useI18n } from '../i18n';
import { Icon } from '../components/ui';
import { useSettings } from '../components/Layout';
import { waUrl } from '../whatsapp';

export default function Confirmation() {
  const { t } = useI18n();
  const settings = useSettings();
  const [copied, setCopied] = useState(false);
  let last = null;
  try { last = JSON.parse(sessionStorage.getItem('ac-last') || 'null'); } catch { /* ignore */ }
  if (!last) return <Navigate to="/" replace />;
  const number = last.number || settings.whatsapp_number;

  const copy = async () => {
    try { await navigator.clipboard.writeText(last.message); setCopied(true); } catch { /* ignore */ }
  };

  return (
    <div className="container section center stack" style={{ maxWidth: 560 }}>
      <div className="success-ico"><Icon name="check" style={{ width: 36, height: 36, strokeWidth: 2.4 }} /></div>
      <h1 style={{ fontSize: '2.2rem' }}>{t('done_title')}</h1>
      <p><strong>{t('ref')} : {last.ref}</strong></p>
      <p className="muted">{t('last_step')}</p>
      <a className="btn btn-wa btn-block" href={waUrl(number, last.message)} target="_blank" rel="noreferrer"><Icon name="wa" /> {t('send_wa')}</a>
      <button className="btn btn-ghost btn-block" onClick={copy}>{copied ? t('copied') : t('copy')}</button>
      <Link to="/" className="btn btn-ghost btn-block">{t('home')}</Link>
    </div>
  );
}
