BEGIN;
DROP INDEX public.user_reports_description_expiry_idx;
DROP TABLE public.ai_public_faq_cache;
COMMIT;
