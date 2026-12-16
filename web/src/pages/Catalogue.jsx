import { useEffect, useState } from 'react';
import { useSearchParams } from 'react-router-dom';
import { api } from '../api';
import { useI18n } from '../i18n';
import ProductCard from '../components/ProductCard';

export default function Catalogue() {
  const { t, pick } = useI18n();
  const [params, setParams] = useSearchParams();
  const cat = params.get('cat') || '';
  const [search, setSearch] = useState('');
  const [cats, setCats] = useState([]);
  const [products, setProducts] = useState(null);

  useEffect(() => { api.get('/categories').then(setCats).catch(() => {}); }, []);
  useEffect(() => {
    const id = setTimeout(() => {
      const qs = new URLSearchParams();
      if (cat) qs.set('category', cat);
      if (search.trim()) qs.set('q', search.trim());
      api.get('/products?' + qs).then(setProducts).catch(() => setProducts([]));
    }, 200);
    return () => clearTimeout(id);
  }, [cat, search]);

  return (
    <div className="container section stack">
      <h1 style={{ fontSize: '2.4rem' }}>{t('nav_catalogue')}</h1>
      <input className="input" type="search" placeholder={t('search')} aria-label={t('search')} value={search} onChange={(e) => setSearch(e.target.value)} />
      <div className="chips" role="group" aria-label={t('categories')}>
        <button className="chip" aria-pressed={!cat} onClick={() => setParams({})}>{t('all')}</button>
        {cats.map((c) => (
          <button key={c.id} className="chip" aria-pressed={cat === c.slug} onClick={() => setParams({ cat: c.slug })}>{pick(c, 'name')}</button>
        ))}
      </div>
      {products === null ? <p className="muted">{t('loading')}</p> : products.length === 0 ? <p className="muted">{t('none')}</p> : (
        <div className="grid">{products.map((p) => <ProductCard key={p.id} p={p} />)}</div>
      )}
    </div>
  );
}
