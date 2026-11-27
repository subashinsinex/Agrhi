-- Read-only catalog estimates. Analyzed row estimates may be stale.
SELECT n.nspname AS schema_name, c.relname AS relation_name,
       c.reltuples::bigint AS estimated_rows,
       pg_relation_size(c.oid) AS heap_bytes,
       pg_total_relation_size(c.oid) AS total_bytes
FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname='public' AND c.relname='qa_cache';

SELECT column_name, data_type, udt_name, is_nullable
FROM information_schema.columns
WHERE table_schema='public' AND table_name='qa_cache'
ORDER BY ordinal_position;
