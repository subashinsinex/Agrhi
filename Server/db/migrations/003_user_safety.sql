BEGIN;

CREATE TABLE public.user_blocks (
  blocker_id uuid REFERENCES public.users_auth(user_id) ON DELETE CASCADE,
  blocked_id uuid REFERENCES public.users_auth(user_id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (blocker_id, blocked_id),
  CHECK (blocker_id <> blocked_id)
);
CREATE INDEX user_blocks_reverse_idx ON public.user_blocks (blocked_id, blocker_id);
CREATE INDEX user_blocks_page_idx ON public.user_blocks (blocker_id, created_at DESC, blocked_id DESC);

CREATE TABLE public.user_moderation_cases (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  subject_id uuid NOT NULL UNIQUE REFERENCES public.users_auth(user_id) ON DELETE CASCADE,
  review_state text NOT NULL DEFAULT 'pending' CHECK (review_state IN ('pending', 'reviewed', 'dismissed')),
  community_restricted boolean NOT NULL DEFAULT false,
  marketplace_restricted boolean NOT NULL DEFAULT false,
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX user_cases_queue_idx ON public.user_moderation_cases (review_state, updated_at DESC, id DESC);
CREATE INDEX user_cases_page_idx ON public.user_moderation_cases (updated_at DESC, id DESC);

CREATE TABLE public.user_reports (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  reporter_id uuid NOT NULL REFERENCES public.users_auth(user_id) ON DELETE CASCADE,
  subject_id uuid NOT NULL REFERENCES public.user_moderation_cases(subject_id) ON DELETE CASCADE,
  reason text NOT NULL CHECK (reason IN ('harassment', 'impersonation', 'spam', 'fraud', 'inappropriate', 'other')),
  description text CHECK (length(description) <= 1000),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (reporter_id, subject_id),
  CHECK (reporter_id <> subject_id)
);
CREATE INDEX user_reports_subject_idx ON public.user_reports (subject_id, created_at DESC, id DESC);

CREATE TABLE public.user_moderation_actions (
  id uuid PRIMARY KEY,
  case_id uuid NOT NULL REFERENCES public.user_moderation_cases(id) ON DELETE CASCADE,
  admin_id uuid REFERENCES public.users_auth(user_id) ON DELETE SET NULL,
  action text NOT NULL CHECK (action IN ('review', 'dismiss', 'warn', 'restrict', 'restore')),
  reason text NOT NULL CHECK (length(reason) BETWEEN 1 AND 1000),
  previous_state jsonb NOT NULL,
  new_state jsonb NOT NULL,
  member_message text CHECK (length(member_message) BETWEEN 1 AND 1000),
  read_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX user_actions_history_idx ON public.user_moderation_actions (case_id, created_at DESC, id DESC);
CREATE INDEX user_actions_retention_idx ON public.user_moderation_actions (created_at);

ALTER TABLE public.user_blocks ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_moderation_cases ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_reports ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_moderation_actions ENABLE ROW LEVEL SECURITY;

CREATE POLICY user_blocks_own ON public.user_blocks
  TO agrhi_consumer, agrhi_expert, agrhi_farmer, agrhi_retailer, agrhi_app_user
  USING (blocker_id = nullif(current_setting('app.current_user_id', true), '')::uuid)
  WITH CHECK (blocker_id = nullif(current_setting('app.current_user_id', true), '')::uuid);
CREATE POLICY user_blocks_admin ON public.user_blocks TO agrhi_admin USING (true) WITH CHECK (true);
CREATE POLICY user_cases_admin ON public.user_moderation_cases TO agrhi_admin USING (true) WITH CHECK (true);
CREATE POLICY user_reports_admin ON public.user_reports TO agrhi_admin USING (true) WITH CHECK (true);
CREATE POLICY user_actions_admin ON public.user_moderation_actions TO agrhi_admin USING (true) WITH CHECK (true);
GRANT SELECT, INSERT, DELETE ON public.user_blocks TO agrhi_consumer, agrhi_expert, agrhi_farmer, agrhi_retailer, agrhi_app_user;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.user_blocks, public.user_moderation_cases,
  public.user_reports, public.user_moderation_actions TO agrhi_admin;

CREATE FUNCTION public.user_pair_blocked(viewer uuid, subject uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public AS $$
  SELECT COALESCE(
    (current_setting('role', true) = 'agrhi_admin'
      OR viewer = nullif(current_setting('app.current_user_id', true), '')::uuid)
    AND (
      EXISTS (SELECT 1 FROM public.user_blocks WHERE blocker_id = viewer AND blocked_id = subject)
      OR EXISTS (SELECT 1 FROM public.user_blocks WHERE blocker_id = subject AND blocked_id = viewer)
    ), false)
$$;

CREATE FUNCTION public.user_safety_restricted(subject uuid, scope text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.user_moderation_cases
    WHERE subject_id = subject AND CASE scope
      WHEN 'community' THEN community_restricted
      WHEN 'marketplace' THEN marketplace_restricted
      ELSE false END
  )
$$;

REVOKE ALL ON FUNCTION public.user_pair_blocked(uuid, uuid), public.user_safety_restricted(uuid, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.user_pair_blocked(uuid, uuid), public.user_safety_restricted(uuid, text)
  TO agrhi_consumer, agrhi_expert, agrhi_farmer, agrhi_retailer, agrhi_app_user, agrhi_admin;

CREATE FUNCTION public.marketplace_seller_visible(subject uuid)
RETURNS boolean LANGUAGE sql STABLE SET search_path = pg_catalog, public AS $$
  SELECT subject IS NOT NULL
    AND nullif(current_setting('app.current_user_id', true), '') IS NOT NULL
    AND NOT public.user_safety_restricted(subject, 'marketplace')
    AND NOT public.user_pair_blocked(nullif(current_setting('app.current_user_id', true), '')::uuid, subject)
$$;
REVOKE ALL ON FUNCTION public.marketplace_seller_visible(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.marketplace_seller_visible(uuid)
  TO agrhi_consumer, agrhi_expert, agrhi_farmer, agrhi_retailer, agrhi_app_user, agrhi_admin;

CREATE FUNCTION public.marketplace_inventory_visible(subject uuid)
RETURNS boolean LANGUAGE sql STABLE SET search_path = pg_catalog, public AS $$
  SELECT current_user = 'agrhi_admin'
    OR subject = nullif(current_setting('app.current_user_id', true), '')::uuid
    OR public.marketplace_seller_visible(subject)
$$;
REVOKE ALL ON FUNCTION public.marketplace_inventory_visible(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.marketplace_inventory_visible(uuid)
  TO agrhi_consumer, agrhi_expert, agrhi_farmer, agrhi_retailer, agrhi_app_user, agrhi_admin;

-- The owner of the relevant listing is checked even when an administrator edits it.
CREATE FUNCTION public.enforce_marketplace_publication()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public AS $$
DECLARE owner_id uuid;
BEGIN
  IF TG_TABLE_NAME = 'farmer_products' THEN
    IF NOT NEW.is_available THEN RETURN NEW; END IF;
    IF TG_OP = 'UPDATE' THEN
      IF OLD.is_available AND OLD.farmer_id = NEW.farmer_id THEN RETURN NEW; END IF;
    END IF;
    owner_id := NEW.farmer_id;
  ELSE
    IF NOT NEW.is_active THEN RETURN NEW; END IF;
    IF TG_OP = 'UPDATE' THEN
      IF OLD.is_active AND OLD.retailer_id = NEW.retailer_id THEN RETURN NEW; END IF;
    END IF;
    SELECT user_id INTO owner_id FROM public.retailers WHERE retailer_id = NEW.retailer_id;
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext('agrhi-user-safety'), hashtext(owner_id::text));
  IF public.user_safety_restricted(owner_id, 'marketplace') THEN
    RAISE EXCEPTION USING ERRCODE = 'P4403', MESSAGE = 'Marketplace publication is restricted. Contact AGRHI support.';
  END IF;
  RETURN NEW;
END
$$;

REVOKE ALL ON FUNCTION public.enforce_marketplace_publication() FROM PUBLIC;
CREATE TRIGGER user_safety_farm_publication BEFORE INSERT OR UPDATE OF is_available, farmer_id
  ON public.farmer_products FOR EACH ROW EXECUTE FUNCTION public.enforce_marketplace_publication();
CREATE TRIGGER user_safety_retail_publication BEFORE INSERT OR UPDATE OF is_active, retailer_id
  ON public.retailer_products FOR EACH ROW EXECUTE FUNCTION public.enforce_marketplace_publication();

COMMIT;
