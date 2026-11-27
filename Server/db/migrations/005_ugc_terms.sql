BEGIN;

CREATE TABLE public.ugc_terms_versions (
  policy_id text NOT NULL CHECK (policy_id = 'ugc_terms'),
  version text NOT NULL CHECK (version ~ '^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$'),
  terms_url text NOT NULL CHECK (terms_url LIKE 'https://%'),
  guidelines_url text NOT NULL CHECK (guidelines_url LIKE 'https://%'),
  approved_at timestamptz NOT NULL,
  PRIMARY KEY (policy_id, version)
);

CREATE TABLE public.user_terms_acceptances (
  user_id uuid NOT NULL REFERENCES public.users_auth(user_id) ON DELETE CASCADE,
  policy_id text NOT NULL,
  version text NOT NULL,
  accepted_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY (user_id, policy_id, version),
  FOREIGN KEY (policy_id, version) REFERENCES public.ugc_terms_versions(policy_id, version)
);

CREATE INDEX user_terms_acceptances_version_idx
  ON public.user_terms_acceptances (policy_id, version);

CREATE TRIGGER account_deletion_guard BEFORE INSERT ON public.user_terms_acceptances
  FOR EACH ROW EXECUTE FUNCTION public.account_deletion_guard('user_id');

REVOKE ALL ON public.ugc_terms_versions, public.user_terms_acceptances FROM PUBLIC;

COMMIT;
