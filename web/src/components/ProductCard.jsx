import { Link } from 'react-router-dom';
import { dt } from '../api';
import { useI18n } from '../i18n';

export default function ProductCard({ p }) {
  const { t, pick } = useI18n();
  const name = pick(p, 'name');
  const tag = p.tags?.includes('nouveau') ? t('new_tag') : p.tags?.includes('eid') ? t('eid_tag') : p.tags?.includes('best-seller') ? t('best_tag') : null;
  return (
    <Link to={`/produit/${p.slug}`} className="card pcard">
      <div className="pcard-img">
        {p.cover ? <img src={p.cover} alt={name} loading="lazy" /> : <span className="ph" aria-hidden="true">{name.slice(0, 1)}</span>}
        {tag && <span className="tag">{tag}</span>}
      </div>
      <div className="pcard-body">
        <h3>{name}</h3>
        <span className="price">{t('from')} {dt(p.price_from)}</span>
      </div>
    </Link>
  );
}
