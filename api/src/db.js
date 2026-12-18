import pg from 'pg';

// bigint (int8) -> Number : les ids restent des nombres dans le JSON (sûr à cette échelle)
pg.types.setTypeParser(20, (v) => Number(v));

const serverless = !!process.env.VERCEL;

export const pool = new pg.Pool({
  connectionString: process.env.DATABASE_URL,
  // Supabase impose SSL : DATABASE_SSL=true (ne pas ajouter ?sslmode= dans l'URL)
  ssl: process.env.DATABASE_SSL === 'true' ? { rejectUnauthorized: false } : undefined,
  // serverless : peu de connexions par instance (le pooler Supabase répartit le reste)
  max: serverless ? 3 : 10,
  idleTimeoutMillis: serverless ? 10_000 : 30_000,
  connectionTimeoutMillis: 10_000,
});

export const q = (text, params) => pool.query(text, params);

export async function getSettings() {
  const { rows } = await q('SELECT key, value FROM settings');
  return Object.fromEntries(rows.map((r) => [r.key, r.value]));
}
