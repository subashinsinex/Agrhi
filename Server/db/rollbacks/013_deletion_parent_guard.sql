BEGIN;
DO $$
DECLARE tbl text;
BEGIN
  IF EXISTS (SELECT 1 FROM public.account_deletion_requests WHERE state IN ('processing','cleanup')) THEN
    RAISE EXCEPTION 'Resolve claimed deletion requests before rolling back';
  END IF;
  FOREACH tbl IN ARRAY ARRAY['user_crops','farm_irrigation','farms_soil_types','farms_water_src','chat_messages'] LOOP
    EXECUTE format('DROP TRIGGER account_deletion_parent_guard ON public.%I',tbl);
  END LOOP;
END $$;
DROP FUNCTION public.account_deletion_parent_guard();
COMMIT;
