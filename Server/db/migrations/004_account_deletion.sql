BEGIN;

ALTER TABLE public.users_auth ADD COLUMN deletion_started_at timestamptz;
ALTER TABLE public.community_posts ALTER COLUMN user_id DROP NOT NULL;
ALTER TABLE public.moderation_actions ALTER COLUMN admin_id DROP NOT NULL;
ALTER TABLE public.moderation_actions DROP CONSTRAINT moderation_actions_admin_id_fkey;
ALTER TABLE public.moderation_actions ADD CONSTRAINT moderation_actions_admin_id_fkey
  FOREIGN KEY (admin_id) REFERENCES public.users_auth(user_id) ON DELETE SET NULL;

CREATE FUNCTION public.account_deletion_guard() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public AS $$
DECLARE owner uuid;
DECLARE remaining uuid;
BEGIN
  IF TG_OP = 'UPDATE' AND TG_TABLE_NAME = 'community_posts'
    AND (to_jsonb(NEW) - ARRAY['likes_count','comments_count']) =
        (to_jsonb(OLD) - ARRAY['likes_count','comments_count']) THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'UPDATE' AND TG_TABLE_NAME = 'post_comments'
    AND (to_jsonb(NEW) - 'parent_comment_id') = (to_jsonb(OLD) - 'parent_comment_id') THEN
    RETURN NEW;
  END IF;
  owner := (to_jsonb(NEW)->>TG_ARGV[0])::uuid;
  IF owner IS NULL THEN RETURN NEW; END IF;
  IF TG_ARGV[0] = 'retailer_id' THEN
    SELECT user_id INTO owner FROM public.retailers WHERE retailer_id=owner;
  END IF;
  SELECT user_id INTO remaining FROM public.users_auth
    WHERE user_id=owner AND deletion_started_at IS NULL FOR SHARE;
  IF remaining IS NULL THEN
    RAISE EXCEPTION USING ERRCODE='P4410', MESSAGE='Account unavailable';
  END IF;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.account_deletion_guard() FROM PUBLIC;

DO $$
DECLARE item text[];
BEGIN
  FOREACH item SLICE 1 IN ARRAY ARRAY[
    ['user_details','user_id'], ['community_posts','user_id'], ['post_comments','user_id'],
    ['post_likes','user_id'], ['farms','user_id'], ['user_crops','user_id'],
    ['disease_analysis_results','user_id'], ['farmer_products','farmer_id'],
    ['farmer_shop_place','farmer_id'], ['retailers','user_id'], ['retailer_products','retailer_id'],
    ['feedback','user_id'], ['chat_sessions','user_id'],
    ['password_reset_tokens','user_id'], ['email_otp_verifications','user_id']
  ] LOOP
    EXECUTE format('CREATE TRIGGER account_deletion_guard BEFORE INSERT OR UPDATE ON public.%I FOR EACH ROW EXECUTE FUNCTION public.account_deletion_guard(%L)',item[1],item[2]);
  END LOOP;
END $$;

-- The client-facing service alone accesses these tables through its trusted connection.
CREATE TABLE public.account_deletion_challenges (
  user_id uuid PRIMARY KEY REFERENCES public.users_auth(user_id) ON DELETE CASCADE,
  purpose text NOT NULL CHECK (purpose IN ('app','web')),
  email_digest text NOT NULL,
  binding_digest text NOT NULL,
  code_digest text NOT NULL,
  grant_digest text UNIQUE,
  expires_at timestamptz NOT NULL,
  sent_at timestamptz NOT NULL DEFAULT now(),
  attempts integer NOT NULL DEFAULT 0 CHECK (attempts BETWEEN 0 AND 5)
);
CREATE TABLE public.account_deletion_rates (
  bucket text PRIMARY KEY,
  expires_at timestamptz NOT NULL,
  hits integer NOT NULL
);
CREATE INDEX account_deletion_rates_expiry_idx ON public.account_deletion_rates(expires_at);

CREATE TABLE public.account_deletion_requests (
  id uuid PRIMARY KEY,
  user_id uuid REFERENCES public.users_auth(user_id) ON DELETE SET NULL,
  initiated_by uuid REFERENCES public.users_auth(user_id) ON DELETE SET NULL,
  channel text NOT NULL CHECK (channel IN ('app','web','admin')),
  receipt_digest text NOT NULL UNIQUE,
  confirmation_digest text NOT NULL UNIQUE,
  contact_sealed text,
  state text NOT NULL DEFAULT 'queued' CHECK (state IN ('queued','processing','cleanup','completed','canceled')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  next_attempt_at timestamptz NOT NULL DEFAULT now(),
  attempts integer NOT NULL DEFAULT 0,
  last_retry_actor uuid REFERENCES public.users_auth(user_id) ON DELETE SET NULL,
  failure text,
  notice_sent boolean NOT NULL DEFAULT false
);
CREATE UNIQUE INDEX account_deletion_one_active_idx ON public.account_deletion_requests(user_id)
  WHERE state IN ('queued','processing','cleanup');
CREATE INDEX account_deletion_worker_idx ON public.account_deletion_requests(next_attempt_at,created_at)
  WHERE state IN ('queued','processing','cleanup');
CREATE TABLE public.account_deletion_media (
  request_id uuid REFERENCES public.account_deletion_requests(id) ON DELETE CASCADE,
  storage_key text NOT NULL,
  PRIMARY KEY (request_id,storage_key)
);
REVOKE ALL ON public.account_deletion_challenges, public.account_deletion_rates,
  public.account_deletion_requests, public.account_deletion_media FROM PUBLIC;

-- Verification belongs to the exact registered address.
CREATE FUNCTION public.reset_changed_email_verification() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.email IS DISTINCT FROM OLD.email THEN NEW.email_verified := false; END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER reset_changed_email_verification BEFORE UPDATE OF email ON public.users_auth
FOR EACH ROW EXECUTE FUNCTION public.reset_changed_email_verification();

COMMIT;
