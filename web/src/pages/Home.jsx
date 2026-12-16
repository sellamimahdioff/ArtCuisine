import { useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { api } from '../api';
import { useI18n } from '../i18n';
import ProductCard from '../components/ProductCard';

export default function Home() {
  const { t, pick } = useI18n();
  const [cats, setCats] = useState([]);
  const [favs, setFavs] = useState([]);
  const [reviews, setReviews] = useState([]);

  useEffect(() => {
    api.get('/categories').then(setCats).catch(() => {});
    api.get('/products?tag=best-seller').then((r) => setFavs(r.slice(0, 4))).catch(() => {});
    api.get('/reviews').then(setReviews).catch(() => {});
  }, []);

  return (
    <>
      <section className="hero">
        <div className="container hero-in">
          <div className="stack">
            <h1>{t('hero_title')}</h1>
            <p className="muted" style={{ fontSize: '1.1rem' }}>{t('hero_sub')}</p>
            <div className="row">
              <Link to="/commander" className="btn btn-primary">{t('cta_order')}</Link>
              <Link to="/catalogue" className="btn btn-ghost">{t('cta_catalogue')}</Link>
            </div>
            <p className="muted">{t('homemade')}</p>
          </div>
          <div className="hero-art" role="img" aria-label="Arts Cuisine"><span>Arts<br />Cuisine</span></div>
        </div>
      </section>

      <section className="section container">
        <h2>{t('categories')}</h2>
        <div className="grid" style={{ marginTop: 16 }}>
          {cats.map((c) => (
            <Link key={c.id} to={`/catalogue?cat=${c.slug}`} className="card cat-card">{pick(c, 'name')}</Link>
          ))}
        </div>
      </section>

      {favs.length > 0 && (
        <section className="section container">
          <h2>{t('favorites')}</h2>
          <div className="grid" style={{ marginTop: 16 }}>{favs.map((p) => <ProductCard key={p.id} p={p} />)}</div>
        </section>
      )}

      <section className="section container">
        <h2>{t('how')}</h2>
        <div className="steps" style={{ marginTop: 16 }}>
          {['how1', 'how2', 'how3'].map((k, i) => (
            <div key={k} className="card step"><b>{i + 1}</b><p>{t(k)}</p></div>
          ))}
        </div>
      </section>

      {reviews.length > 0 && (
        <section className="section container" id="avis">
          <h2>{t('reviews')}</h2>
          <div className="grid" style={{ marginTop: 16 }}>
            {reviews.slice(0, 4).map((r) => (
              <figure key={r.id} className="card review" style={{ margin: 0 }}>
                <div className="stars" aria-label={`${r.rating}/5`}>{'★'.repeat(r.rating || 5)}</div>
                <blockquote style={{ margin: '8px 0' }}>{r.body}</blockquote>
                <figcaption className="muted">— {r.author}</figcaption>
              </figure>
            ))}
          </div>
        </section>
      )}
    </>
  );
}
