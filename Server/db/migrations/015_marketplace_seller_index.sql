BEGIN;
SET LOCAL lock_timeout = '5s';

-- Marketplace searches look up products for each nearby seller. Without this
-- index PostgreSQL scans every farm product once per seller.
CREATE INDEX IF NOT EXISTS farmer_products_farmer_idx
  ON public.farmer_products (farmer_id);

COMMIT;
