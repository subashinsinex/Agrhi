-- Approved maintenance role only. Configure agrhi.moderation_retention_days
-- in the executing session before including this file. No automatic default.
BEGIN;
DO $$
DECLARE days integer := nullif(current_setting('agrhi.moderation_retention_days', true), '')::integer;
BEGIN
  IF days IS NULL OR days NOT BETWEEN 1 AND 3650 THEN
    RAISE EXCEPTION 'Set an approved moderation retention in whole days (1 to 3650)';
  END IF;
END $$;

WITH expired AS (
  SELECT id FROM public.user_moderation_actions
  WHERE created_at < now() - make_interval(days => current_setting('agrhi.moderation_retention_days')::integer)
  ORDER BY created_at, id LIMIT 1000 FOR UPDATE SKIP LOCKED
), removed AS (
  DELETE FROM public.user_moderation_actions a USING expired WHERE a.id=expired.id RETURNING 1
)
SELECT count(*) AS actions_removed FROM removed;

WITH expired AS (
  SELECT id FROM public.user_reports
  WHERE description IS NOT NULL
    AND created_at < now() - make_interval(days => current_setting('agrhi.moderation_retention_days')::integer)
  ORDER BY created_at, id LIMIT 1000 FOR UPDATE SKIP LOCKED
), cleared AS (
  UPDATE public.user_reports r SET description=NULL FROM expired WHERE r.id=expired.id RETURNING 1
)
SELECT count(*) AS descriptions_cleared FROM cleared;
COMMIT;
