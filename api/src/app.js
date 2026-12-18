import express from 'express';
import helmet from 'helmet';
import cors from 'cors';
import cookieParser from 'cookie-parser';
import { pool } from './db.js';
import publicRoutes from './routes/public.js';
import adminRoutes from './routes/admin.js';
import { ensureImagesTable } from './images.js';

const app = express();
app.set('trust proxy', 1);
app.use(helmet());
app.use(cors({ origin: process.env.CORS_ORIGIN?.split(',') || true, credentials: true }));
app.use(express.json({ limit: '200kb' }));
app.use(cookieParser());

// Initialisation unique (au démarrage local ou au "cold start" serverless) :
// table des images si absente + nettoyage des images orphelines de plus d'un jour.
let ready = null;
const init = async () => {
  await ensureImagesTable();
  await pool.query(`DELETE FROM images i WHERE created_at < now() - interval '1 day'
    AND NOT EXISTS (SELECT 1 FROM products p WHERE ('/api/images/' || i.id) = ANY(p.images))`);
};
app.use((_req, _res, next) => {
  ready ??= init().catch((e) => { ready = null; throw e; });
  ready.then(() => next(), next);
});

app.get('/api/health', async (_req, res) => {
  await pool.query('SELECT 1');
  res.json({ ok: true });
});
app.use('/api', publicRoutes);
app.use('/api/admin', adminRoutes);

app.use((err, _req, res, _next) => {
  const known = ['DATE_UNAVAILABLE', 'INVALID_ITEM', 'ORDERS_CLOSED', 'TOO_SOON'];
  if (known.includes(err.message)) return res.status(409).json({ error: err.message });
  console.error(err);
  res.status(500).json({ error: 'SERVER_ERROR' });
});

export default app;
