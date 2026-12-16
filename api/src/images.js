import sharp from 'sharp';
import { q } from './db.js';

// Réglages : petit fichier = peu de stockage (≈ 30-70 Ko par photo)
export const MAX_W = 900;
export const MAX_H = 1125; // ratio 4:5
export const QUALITY = 72;
export const URL_RE = /^\/api\/images\/\d+$/;

export async function ensureImagesTable() {
  await q(`CREATE TABLE IF NOT EXISTS images (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    data bytea NOT NULL,
    mime text NOT NULL DEFAULT 'image/webp',
    width int, height int, bytes int NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now())`);
}

/** Redimensionne + compresse en WebP, retire les métadonnées (EXIF/GPS), corrige l'orientation. */
export async function compress(input) {
  const { data, info } = await sharp(input, { limitInputPixels: 60_000_000 })
    .rotate()
    .resize({ width: MAX_W, height: MAX_H, fit: 'inside', withoutEnlargement: true })
    .webp({ quality: QUALITY, effort: 5 })
    .toBuffer({ resolveWithObject: true });
  return { data, width: info.width, height: info.height, bytes: data.length };
}

export async function saveImage(input) {
  const img = await compress(input);
  const { rows: [r] } = await q(
    'INSERT INTO images (data, mime, width, height, bytes) VALUES ($1,$2,$3,$4,$5) RETURNING id',
    [img.data, 'image/webp', img.width, img.height, img.bytes]);
  return { id: r.id, url: `/api/images/${r.id}`, bytes: img.bytes, width: img.width, height: img.height };
}

/** Supprime les images retirées d'un produit si plus aucun produit ne les utilise. */
export async function deleteUnused(urls) {
  for (const u of urls) {
    if (!URL_RE.test(u)) continue;
    const id = Number(u.split('/').pop());
    await q('DELETE FROM images WHERE id = $1 AND NOT EXISTS (SELECT 1 FROM products WHERE $2 = ANY(images))', [id, u]);
  }
}
