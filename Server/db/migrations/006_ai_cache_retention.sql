BEGIN;

CREATE TABLE public.ai_public_faq_cache (
  cache_key text PRIMARY KEY CHECK (cache_key ~ '^[0-9a-f]{64}$'),
  answer text NOT NULL CHECK (char_length(answer) BETWEEN 1 AND 2000),
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL,
  CHECK (expires_at > created_at AND expires_at <= created_at + interval '30 days')
);
CREATE INDEX ai_public_faq_expiry_idx ON public.ai_public_faq_cache (expires_at, cache_key);
CREATE INDEX user_reports_description_expiry_idx
  ON public.user_reports (created_at, id) WHERE description IS NOT NULL;
REVOKE ALL ON public.ai_public_faq_cache FROM PUBLIC;

COMMIT;
