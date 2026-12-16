-- Images de produits stockées en base (WebP compressé côté API, ≈ 30-70 Ko par photo)
CREATE TABLE IF NOT EXISTS images (
  id         bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  data       bytea NOT NULL,
  mime       text NOT NULL DEFAULT 'image/webp',
  width      int,
  height     int,
  bytes      int NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
