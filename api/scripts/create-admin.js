import bcrypt from 'bcryptjs';
import { pool } from '../src/db.js';

const [email, password, role = 'owner'] = process.argv.slice(2);
if (!email || !password || password.length < 8) {
  console.error('Usage: npm run create-admin -- <email> <mot-de-passe (8+ car.)> [owner|assistant]');
  process.exit(1);
}
const hash = await bcrypt.hash(password, 12);
await pool.query(
  `INSERT INTO admin_users (email, password_hash, role) VALUES ($1,$2,$3)
   ON CONFLICT (email) DO UPDATE SET password_hash = EXCLUDED.password_hash, role = EXCLUDED.role`,
  [email, hash, role]);
console.log(`Admin ${email} (${role}) créé/mis à jour.`);
await pool.end();
