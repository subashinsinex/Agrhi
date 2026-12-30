BEGIN;
SET LOCAL lock_timeout = '5s';
DROP INDEX IF EXISTS public.farmer_products_farmer_idx;
COMMIT;
