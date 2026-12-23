BEGIN;

ALTER TABLE public.visitor_activity
  ADD COLUMN visit_count bigint NOT NULL DEFAULT 0;

CREATE TABLE public.website_visitor_sessions (
  visitor_digest bytea PRIMARY KEY,
  session_id uuid NOT NULL,
  last_seen_at timestamptz NOT NULL
);

ALTER TABLE public.website_visitor_sessions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.website_visitor_sessions FROM PUBLIC;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.website_visitor_sessions TO agrhi_app_user;
CREATE POLICY website_visitor_sessions_api ON public.website_visitor_sessions
  TO agrhi_app_user USING (true) WITH CHECK (true);

COMMIT;
