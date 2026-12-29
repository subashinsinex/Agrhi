BEGIN;

-- Independent build sequence. Disabled until both build and URL are set.
CREATE TABLE public.ios_app_config (
  id integer PRIMARY KEY CHECK (id = 1),
  latest_build_number integer CHECK (latest_build_number > 0),
  latest_version varchar(64),
  update_message varchar(1000),
  url varchar(1024),
  updated_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP
);
INSERT INTO public.ios_app_config (id) VALUES (1);

ALTER TABLE public.ios_app_config ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.ios_app_config FROM PUBLIC;
GRANT SELECT, UPDATE ON public.ios_app_config TO agrhi_app_user;
CREATE POLICY ios_app_config_api ON public.ios_app_config
  TO agrhi_app_user USING (true) WITH CHECK (true);

COMMIT;
