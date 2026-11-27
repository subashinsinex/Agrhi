-- Destructive and irreversible after commit. Keep disabled until separately
-- approved with a verified database identity, writer cutover and backup plan.
-- Set agrhi.legacy_ai_cache_retirement to the exact target database name only
-- in the approved maintenance session. Repeat bounded batches after review.
BEGIN;
DO $$
BEGIN
  IF current_setting('agrhi.legacy_ai_cache_retirement', true)
      IS DISTINCT FROM current_database()::text THEN
    RAISE EXCEPTION 'Legacy cache retirement requires explicit confirmation for this database';
  END IF;
END $$;

WITH batch AS (
  SELECT ctid FROM public.qa_cache LIMIT 1000 FOR UPDATE SKIP LOCKED
), removed AS (
  DELETE FROM public.qa_cache q USING batch WHERE q.ctid=batch.ctid RETURNING 1
)
SELECT count(*) AS removed FROM removed;
COMMIT;
