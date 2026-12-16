# Arts Cuisine — site de commande (React · Node.js · PostgreSQL)

Catalogue FR/AR, panier, formulaire en 3 étapes, envoi de la commande pré-remplie sur WhatsApp, et espace admin (`/admin`).

```
arts-cuisine/
├── docker-compose.yml     PostgreSQL 16 (exécute db/*.sql au 1er démarrage)
├── db/01-schema.sql       tables, contraintes, index
├── db/02-seed.sql         catégories, produits, variantes, paramètres de démo
├── api/                   Node.js + Express (pg, zod, JWT cookie httpOnly)
└── web/                   React + Vite (site client + admin)
```

## Démarrage (3 terminaux)

```bash
# 1) Base de données
docker compose up -d

# 2) API  → http://localhost:4000
cd api && cp .env.example .env && npm install
npm run create-admin -- ameni@exemple.tn "MotDePasseSolide123" owner
npm run dev

# 3) Site  → http://localhost:5173   (admin : /admin)
cd web && npm install && npm run dev
```

Puis : **Admin → Paramètres** et mettre le vrai numéro WhatsApp (`216XXXXXXXX`).

## Photos des produits (stockées en base, compressées)
- **Admin → Produits → Modifier → « + Ajouter des photos »** : jusqu'à 5 par produit, la 1re est la couverture (★ pour changer).
- Chaque photo est réduite automatiquement côté serveur : **WebP, 900×1125 px max, qualité 72, EXIF/GPS supprimés** → en général 30 à 90 Ko au lieu de plusieurs Mo.
- Import en masse (dossier de photos nommées d'après le produit) :
  ```bash
  cd api
  npm run import-images -- ../mes-photos     # ex. plateau-sale-mixte.jpg, plateau-sale-mixte-2.jpg
  ```
- Les photos retirées d'un produit sont supprimées de la base. Taille utilisée : `select pg_size_pretty(sum(bytes)) from images;`

## Remise à zéro de la base
```bash
docker compose down -v && docker compose up -d
```

## Production
- `cd web && npm run build` → servir `web/dist` (Vercel/Netlify) avec proxy `/api` vers l'API, ou même domaine.
- API : définir `JWT_SECRET` (long, aléatoire), `DATABASE_URL`, `CORS_ORIGIN`, `NODE_ENV=production` ; HTTPS obligatoire (cookie `secure`).
- Changer `POSTGRES_PASSWORD` dans `docker-compose.yml` et dans `DATABASE_URL`.

## Rôles admin
- `owner` : tout. `assistant` : tableau de bord + commandes uniquement (`npm run create-admin -- email mdp assistant`).
