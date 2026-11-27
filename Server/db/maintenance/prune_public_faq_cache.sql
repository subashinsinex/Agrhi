-- Run only from an approved maintenance job. Repeat bounded batches as needed.
WITH expired AS (
  SELECT cache_key FROM public.ai_public_faq_cache
  WHERE expires_at <= now()
  ORDER BY expires_at, cache_key LIMIT 1000 FOR UPDATE SKIP LOCKED
), removed AS (
  DELETE FROM public.ai_public_faq_cache c USING expired
  WHERE c.cache_key = expired.cache_key RETURNING 1
)
SELECT count(*) AS removed FROM removed;
