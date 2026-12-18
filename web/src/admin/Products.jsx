import { useEffect, useState } from 'react';
import { api, dt } from '../api';
import { useMe } from './AdminLayout';
import { useToast } from '../components/ui';

const kb = (n) => `${Math.round(n / 1024)} Ko`;

// Réduit la photo dans le navigateur avant l'envoi (≤ 1600 px, WebP) : upload rapide en 4G
// et requête toujours sous la limite de 4,5 Mo de Vercel.
async function shrink(file) {
  try {
    const bmp = await createImageBitmap(file, { imageOrientation: 'from-image' });
    const k = Math.min(1, 1600 / Math.max(bmp.width, bmp.height));
    const c = document.createElement('canvas');
    c.width = Math.round(bmp.width * k); c.height = Math.round(bmp.height * k);
    c.getContext('2d').drawImage(bmp, 0, 0, c.width, c.height);
    const blob = await new Promise((r) => c.toBlob(r, 'image/webp', 0.85));
    return blob && blob.size < file.size ? blob : file;
  } catch { return file; } // format non décodable par le navigateur : l'envoi tentera l'original
}

const empty = { id: null, category_id: '', slug: '', name_fr: '', name_ar: '', description_fr: '', description_ar: '', tags: '', lead_time_hours: 48, variants: '', images: [] };
const slugify = (s) => s.toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '').replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '');

export default function Products() {
  useMe();
  const [rows, setRows] = useState([]);
  const [cats, setCats] = useState([]);
  const [edit, setEdit] = useState(null);
  const [toast, toastNode] = useToast();

  const load = () => api.get('/admin/products').then(setRows);
  useEffect(() => { load().catch(() => {}); api.get('/admin/categories').then(setCats).catch(() => {}); }, []);

  const open = (p) => setEdit(p ? {
    ...p, name_ar: p.name_ar || '', description_fr: p.description_fr || '', description_ar: p.description_ar || '',
    tags: p.tags.join(', '), images: p.images || [],
    variants: p.variants.filter((v) => v.is_active).map((v) => `${v.label} | ${Number(v.price)}`).join('\n'),
  } : { ...empty, category_id: cats[0]?.id || '' });

  const save = async (e) => {
    e.preventDefault();
    const variants = edit.variants.split('\n').map((l) => l.trim()).filter(Boolean).map((l) => {
      const [label, price] = l.split('|').map((x) => x.trim());
      return { label, price: Number(price) };
    });
    if (variants.some((v) => !v.label || Number.isNaN(v.price))) return toast('Variantes : « libellé | prix » par ligne');
    const body = {
      category_id: Number(edit.category_id), slug: edit.slug || slugify(edit.name_fr), name_fr: edit.name_fr, name_ar: edit.name_ar || null,
      description_fr: edit.description_fr || null, description_ar: edit.description_ar || null,
      images: edit.images,
      tags: edit.tags.split(',').map((x) => x.trim()).filter(Boolean), lead_time_hours: Number(edit.lead_time_hours), variants,
    };
    try {
      if (edit.id) await api.patch(`/admin/products/${edit.id}`, body); else await api.post('/admin/products', body);
      setEdit(null); toast('Produit enregistré'); load();
    } catch { toast('Erreur : vérifiez les champs (slug unique)'); }
  };
  const toggle = async (p) => { await api.patch(`/admin/products/${p.id}`, { is_active: !p.is_active }); load(); };
  const del = async (p) => { if (window.confirm(`Supprimer « ${p.name_fr} » ?`)) { await api.del(`/admin/products/${p.id}`); load(); } };
  const [uploading, setUploading] = useState(false);
  const upload = async (e) => {
    const files = [...e.target.files]; e.target.value = '';
    const room = 5 - edit.images.length;
    if (files.length > room) toast(`Maximum 5 photos par produit`);
    setUploading(true);
    for (const file of files.slice(0, Math.max(room, 0))) {
      try {
        const body = await shrink(file);
        if (body.size > 4_000_000) throw new Error('TOO_BIG');
        const res = await fetch('/api/admin/images', { method: 'POST', credentials: 'include', headers: { 'Content-Type': body.type || 'image/jpeg' }, body });
        if (!res.ok) throw new Error();
        const img = await res.json();
        setEdit((x) => ({ ...x, images: [...x.images, img.url] }));
        toast(`${file.name} : ${kb(file.size)} → ${kb(img.bytes)}`);
      } catch { toast(`Échec : ${file.name} (JPG, PNG ou WebP)`); }
    }
    setUploading(false);
  };
  const removeImg = (u) => setEdit((x) => ({ ...x, images: x.images.filter((i) => i !== u) }));
  const makeCover = (u) => setEdit((x) => ({ ...x, images: [u, ...x.images.filter((i) => i !== u)] }));
  const f = (k) => (e) => setEdit((x) => ({ ...x, [k]: e.target.value }));

  if (edit)
    return (
      <form className="stack card" style={{ padding: 20, maxWidth: 640 }} onSubmit={save}>
        <h1 style={{ fontSize: '1.8rem' }}>{edit.id ? 'Modifier' : 'Nouveau'} produit</h1>
        <label>Catégorie<select className="input" required value={edit.category_id} onChange={f('category_id')}>{cats.map((c) => <option key={c.id} value={c.id}>{c.name_fr}</option>)}</select></label>
        <label>Nom (FR)<input className="input" required value={edit.name_fr} onChange={f('name_fr')} /></label>
        <label>Nom (AR)<input className="input" dir="rtl" value={edit.name_ar} onChange={f('name_ar')} /></label>
        <label>Slug (URL)<input className="input" pattern="[a-z0-9-]*" placeholder="auto" value={edit.slug} onChange={f('slug')} /></label>
        <label>Description (FR)<textarea className="input" value={edit.description_fr} onChange={f('description_fr')} /></label>
        <label>Description (AR)<textarea className="input" dir="rtl" value={edit.description_ar} onChange={f('description_ar')} /></label>
        <div>
          <div className="label">Photos ({edit.images.length}/5) — la 1re est la couverture</div>
          <div className="row" style={{ marginTop: 8 }}>
            {edit.images.map((u, i) => (
              <div key={u} style={{ width: 96 }}>
                <img src={u} alt="" style={{ width: 96, height: 120, objectFit: 'cover', borderRadius: 10, border: '1px solid var(--c-border)' }} />
                <div className="row" style={{ gap: 4, marginTop: 4 }}>
                  {i > 0 && <button type="button" className="btn btn-ghost btn-sm" style={{ padding: '4px 8px', minHeight: 36 }} onClick={() => makeCover(u)}>★</button>}
                  <button type="button" className="btn btn-danger btn-sm" style={{ padding: '4px 8px', minHeight: 36 }} aria-label="Retirer la photo" onClick={() => removeImg(u)}>✕</button>
                </div>
              </div>
            ))}
          </div>
          {edit.images.length < 5 && (
            <label className="btn btn-ghost btn-sm" style={{ marginTop: 8, cursor: 'pointer' }}>
              {uploading ? 'Compression…' : '+ Ajouter des photos'}
              <input type="file" accept="image/*" multiple hidden disabled={uploading} onChange={upload} />
            </label>
          )}
          <p className="muted" style={{ fontSize: '.8rem' }}>Les photos sont réduites automatiquement (WebP, 900 px max) pour économiser l'espace.</p>
        </div>
        <label>Variantes — une par ligne : « libellé | prix DT »<textarea className="input" required rows={4} value={edit.variants} onChange={f('variants')} placeholder={'30 pièces | 65\n50 pièces | 100'} /></label>
        <label>Tags (séparés par des virgules : nouveau, eid, best-seller)<input className="input" value={edit.tags} onChange={f('tags')} /></label>
        <label>Délai de préparation (heures)<input className="input" type="number" min="0" value={edit.lead_time_hours} onChange={f('lead_time_hours')} /></label>
        <div className="row"><button className="btn btn-primary">Enregistrer</button><button type="button" className="btn btn-ghost" onClick={() => setEdit(null)}>Annuler</button></div>
        {toastNode}
      </form>
    );

  return (
    <div className="stack">
      <div className="row between"><h1 style={{ fontSize: '2rem' }}>Produits</h1><button className="btn btn-primary btn-sm" onClick={() => open(null)}>+ Ajouter</button></div>
      <div className="card">
        {rows.map((p) => (
          <div className="order-row" key={p.id} style={{ opacity: p.is_active ? 1 : 0.55 }}>
            <div className="row between"><span className="row">{p.images?.[0] && <img src={p.images[0]} alt="" width="40" height="50" style={{ objectFit: 'cover', borderRadius: 8 }} />}<strong>{p.name_fr}</strong></span><span className="muted">{p.category_name}</span></div>
            <div className="muted">{p.variants.filter((v) => v.is_active).map((v) => `${v.label} ${dt(v.price)}`).join(' · ')}</div>
            <div className="row">
              <button className="btn btn-ghost btn-sm" onClick={() => open(p)}>Modifier</button>
              <button className="btn btn-ghost btn-sm" onClick={() => toggle(p)}>{p.is_active ? 'Masquer' : 'Afficher'}</button>
              <button className="btn btn-danger btn-sm" onClick={() => del(p)}>Supprimer</button>
            </div>
          </div>
        ))}
      </div>
      {toastNode}
    </div>
  );
}
