// Import en masse : npm run import-images -- <dossier>
// Nommer les fichiers d'après le slug du produit : plateau-sale-mixte.jpg, plateau-sale-mixte-2.jpg …
// (le fichier sans suffixe ou "-1" devient la couverture). Remplace les images existantes du produit.
import fs from 'node:fs';
import path from 'node:path';
import { pool, q } from '../src/db.js';
import { ensureImagesTable, saveImage, deleteUnused } from '../src/images.js';

const dir = process.argv[2];
if (!dir || !fs.existsSync(dir)) { console.error('Usage: npm run import-images -- <dossier>'); process.exit(1); }

await ensureImagesTable();
const files = fs.readdirSync(dir).filter((f) => /\.(jpe?g|png|webp|heic|avif|gif)$/i.test(f)).sort();
const bySlug = new Map();
for (const f of files) {
  const base = path.parse(f).name.toLowerCase();
  const slug = base.replace(/-\d+$/, '');
  bySlug.set(slug, [...(bySlug.get(slug) || []), f]);
}

let total = 0;
for (const [slug, list] of bySlug) {
  // couverture d'abord : "slug.jpg" ou "slug-1.jpg", puis -2, -3…
  const rank = (f) => Number(path.parse(f).name.match(/-(\d+)$/)?.[1] ?? 1);
  list.sort((a, b) => rank(a) - rank(b));
  const { rows: [p] } = await q('SELECT id, images FROM products WHERE slug = $1', [slug]);
  if (!p) { console.warn(`- ignoré (aucun produit "${slug}") : ${list.join(', ')}`); continue; }
  const urls = [];
  for (const f of list.slice(0, 5)) {
    try {
      const r = await saveImage(fs.readFileSync(path.join(dir, f)));
      urls.push(r.url); total += r.bytes;
      console.log(`✓ ${f} → ${r.url} (${Math.round(r.bytes / 1024)} Ko, ${r.width}×${r.height})`);
    } catch (e) { console.warn(`✗ ${f} : ${e.message}`); }
  }
  if (urls.length) {
    await q('UPDATE products SET images = $2 WHERE id = $1', [p.id, urls]);
    await deleteUnused(p.images);
  }
}
console.log(`Terminé : ${Math.round(total / 1024)} Ko stockés au total.`);
await pool.end();
