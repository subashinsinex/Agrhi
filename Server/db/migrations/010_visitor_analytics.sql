BEGIN;

CREATE TABLE public.visitor_activity (
  activity_date date NOT NULL,
  source text NOT NULL CHECK (source IN ('web', 'app')),
  visitor_digest bytea NOT NULL,
  activity_count bigint NOT NULL DEFAULT 1,
  PRIMARY KEY (activity_date, source, visitor_digest)
);

ALTER TABLE public.visitor_activity ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.visitor_activity FROM PUBLIC;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.visitor_activity TO agrhi_app_user;
CREATE POLICY visitor_activity_api ON public.visitor_activity
  TO agrhi_app_user USING (true) WITH CHECK (true);

COMMIT;
