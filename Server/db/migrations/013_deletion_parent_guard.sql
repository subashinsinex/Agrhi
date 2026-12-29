BEGIN;

-- Some sync rows carry only their parent ID. Migration 004 cannot infer
-- ownership from a missing user_id. Lock the parent and its owner together.
CREATE FUNCTION public.account_deletion_parent_guard() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public AS $$
BEGIN
  IF TG_TABLE_NAME = 'chat_messages' THEN
    PERFORM 1 FROM public.chat_sessions s JOIN public.users_auth u USING (user_id)
      WHERE s.session_id = NEW.session_id AND u.deletion_started_at IS NULL
      FOR SHARE OF s, u;
  ELSE
    PERFORM 1 FROM public.farms f JOIN public.users_auth u USING (user_id)
      WHERE f.farm_id = NEW.farm_id AND u.deletion_started_at IS NULL
      FOR SHARE OF f, u;
  END IF;
  IF NOT FOUND THEN
    RAISE EXCEPTION USING ERRCODE='P4410', MESSAGE='Account unavailable';
  END IF;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.account_deletion_parent_guard() FROM PUBLIC;

DO $$
DECLARE tbl text;
BEGIN
  FOREACH tbl IN ARRAY ARRAY['user_crops','farm_irrigation','farms_soil_types','farms_water_src','chat_messages'] LOOP
    EXECUTE format('CREATE TRIGGER account_deletion_parent_guard BEFORE INSERT OR UPDATE ON public.%I FOR EACH ROW EXECUTE FUNCTION public.account_deletion_parent_guard()',tbl);
  END LOOP;
END $$;

COMMIT;
