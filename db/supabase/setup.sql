-- ============================================================
-- Arts Cuisine — installation Supabase (à coller dans SQL Editor, une seule fois)
-- = schéma + index + images + sécurité (RLS). Les données de démo sont dans db/02-seed.sql (facultatif).
-- ============================================================
CREATE EXTENSION IF NOT EXISTS pg_trgm;
CREATE EXTENSION IF NOT EXISTS citext;

CREATE TYPE order_status AS ENUM ('new','confirmed','preparing','ready','delivered','cancelled');
CREATE TYPE delivery_mode AS ENUM ('pickup','delivery');
CREATE TYPE admin_role AS ENUM ('owner','assistant');

CREATE OR REPLACE FUNCTION set_updated_at() RETURNS trigger AS $$
BEGIN NEW.updated_at = now(); RETURN NEW; END;
$$ LANGUAGE plpgsql;

CREATE TABLE categories (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  slug text NOT NULL UNIQUE,
  name_fr text NOT NULL,
  name_ar text,
  sort_order int NOT NULL DEFAULT 0,
  is_active boolean NOT NULL DEFAULT true
);

CREATE TABLE products (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  category_id bigint NOT NULL REFERENCES categories(id) ON DELETE RESTRICT,
  slug text NOT NULL UNIQUE,
  name_fr text NOT NULL,
  name_ar text,
  description_fr text,
  description_ar text,
  images text[] NOT NULL DEFAULT '{}',
  tags text[] NOT NULL DEFAULT '{}',
  lead_time_hours int NOT NULL DEFAULT 48 CHECK (lead_time_hours >= 0),
  sort_order int NOT NULL DEFAULT 0,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TRIGGER trg_products_updated BEFORE UPDATE ON products
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE variants (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  product_id bigint NOT NULL REFERENCES products(id) ON DELETE CASCADE,
  label text NOT NULL,
  price numeric(10,3) NOT NULL CHECK (price >= 0),
  unit text,
  is_active boolean NOT NULL DEFAULT true,
  UNIQUE (product_id, label)
);

CREATE SEQUENCE order_ref_seq START 1;

CREATE TABLE orders (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  ref text NOT NULL UNIQUE DEFAULT
    ('AC-' || to_char(now(),'YYYY') || '-' || lpad(nextval('order_ref_seq')::text, 4, '0')),
  status order_status NOT NULL DEFAULT 'new',
  customer_name text NOT NULL,
  phone text NOT NULL,
  whatsapp text,
  email citext,
  occasion text,
  people_count int CHECK (people_count > 0),
  delivery_date date NOT NULL,
  time_slot text NOT NULL,
  mode delivery_mode NOT NULL,
  address text,
  zone text,
  allergies text,
  customer_note text,
  inspiration_url text,
  subtotal numeric(10,3) NOT NULL DEFAULT 0,
  delivery_fee numeric(10,3) NOT NULL DEFAULT 0,
  total numeric(10,3) NOT NULL DEFAULT 0,
  deposit_paid boolean NOT NULL DEFAULT false,
  deposit_amount numeric(10,3) NOT NULL DEFAULT 0,
  internal_note text,
  cancel_reason text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (mode = 'pickup' OR address IS NOT NULL)
);
CREATE TRIGGER trg_orders_updated BEFORE UPDATE ON orders
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE order_items (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  order_id bigint NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
  product_id bigint REFERENCES products(id) ON DELETE SET NULL,
  variant_id bigint REFERENCES variants(id) ON DELETE SET NULL,
  name_snapshot text NOT NULL,
  qty int NOT NULL CHECK (qty > 0),
  unit_price numeric(10,3) NOT NULL CHECK (unit_price >= 0),
  options jsonb NOT NULL DEFAULT '{}'
);

CREATE TABLE admin_users (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  email citext NOT NULL UNIQUE,
  password_hash text NOT NULL,
  role admin_role NOT NULL DEFAULT 'assistant',
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE order_events (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  order_id bigint NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
  admin_id bigint REFERENCES admin_users(id) ON DELETE SET NULL,
  type text NOT NULL,
  payload jsonb NOT NULL DEFAULT '{}',
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE availability (
  day date PRIMARY KEY,
  is_blocked boolean NOT NULL DEFAULT false,
  max_orders int CHECK (max_orders >= 0),
  note text
);

CREATE TABLE reviews (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  product_id bigint REFERENCES products(id) ON DELETE SET NULL,
  author text NOT NULL,
  body text,
  image_url text,
  rating smallint CHECK (rating BETWEEN 1 AND 5),
  is_visible boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE settings (
  key text PRIMARY KEY,
  value jsonb NOT NULL
);

-- ============ INDEX ============
CREATE INDEX idx_products_category   ON products (category_id);
CREATE INDEX idx_variants_product    ON variants (product_id);
CREATE INDEX idx_order_items_order   ON order_items (order_id);
CREATE INDEX idx_order_items_product ON order_items (product_id);
CREATE INDEX idx_order_events_order  ON order_events (order_id, created_at DESC);
CREATE INDEX idx_reviews_product     ON reviews (product_id);
CREATE INDEX idx_products_catalog    ON products (category_id, sort_order) WHERE is_active;
CREATE INDEX idx_products_tags       ON products USING gin (tags);
CREATE INDEX idx_products_name_trgm  ON products USING gin (name_fr gin_trgm_ops);
CREATE INDEX idx_orders_status_date  ON orders (status, delivery_date);
CREATE INDEX idx_orders_active       ON orders (delivery_date, time_slot)
  WHERE status IN ('new','confirmed','preparing','ready');
CREATE INDEX idx_orders_created      ON orders (created_at DESC);
CREATE INDEX idx_orders_phone        ON orders (phone);
CREATE INDEX idx_orders_name_lower   ON orders (lower(customer_name));
CREATE INDEX idx_availability_blocked ON availability (day) WHERE is_blocked;
CREATE INDEX idx_reviews_visible     ON reviews (created_at DESC) WHERE is_visible;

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

-- ============ SÉCURITÉ SUPABASE ============
-- Supabase expose par défaut les tables via une API publique (PostgREST, clé "anon").
-- On active la sécurité par ligne SANS aucune règle : seule notre API (rôle postgres) peut lire/écrire.
ALTER TABLE categories   ENABLE ROW LEVEL SECURITY;
ALTER TABLE products     ENABLE ROW LEVEL SECURITY;
ALTER TABLE variants     ENABLE ROW LEVEL SECURITY;
ALTER TABLE orders       ENABLE ROW LEVEL SECURITY;
ALTER TABLE order_items  ENABLE ROW LEVEL SECURITY;
ALTER TABLE order_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE admin_users  ENABLE ROW LEVEL SECURITY;
ALTER TABLE availability ENABLE ROW LEVEL SECURITY;
ALTER TABLE reviews      ENABLE ROW LEVEL SECURITY;
ALTER TABLE settings     ENABLE ROW LEVEL SECURITY;
ALTER TABLE images       ENABLE ROW LEVEL SECURITY;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    REVOKE ALL ON ALL TABLES    IN SCHEMA public FROM anon, authenticated;
    REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM anon, authenticated;
    REVOKE ALL ON ALL FUNCTIONS IN SCHEMA public FROM anon, authenticated;
  END IF;
END $$;
