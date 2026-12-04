BEGIN;

CREATE TABLE public.community_follows (
  follower_id uuid NOT NULL REFERENCES public.users_auth(user_id) ON DELETE CASCADE,
  followed_id uuid NOT NULL REFERENCES public.users_auth(user_id) ON DELETE CASCADE,
  PRIMARY KEY (follower_id, followed_id),
  CHECK (follower_id <> followed_id)
);
CREATE INDEX community_follows_followed_idx ON public.community_follows (followed_id);

ALTER TABLE public.community_follows ENABLE ROW LEVEL SECURITY;
CREATE POLICY community_follows_admin ON public.community_follows
  TO agrhi_admin USING (true) WITH CHECK (true);
GRANT SELECT, INSERT, DELETE ON public.community_follows TO agrhi_admin;

CREATE FUNCTION public.remove_follows_on_block()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog, public AS $$
BEGIN
  PERFORM pg_advisory_xact_lock(hashtext('agrhi-user-pair'), hashtext(
    LEAST(NEW.blocker_id::text, NEW.blocked_id::text) || ':' ||
    GREATEST(NEW.blocker_id::text, NEW.blocked_id::text)
  ));
  DELETE FROM public.community_follows
  WHERE (follower_id, followed_id) IN (
    (NEW.blocker_id, NEW.blocked_id), (NEW.blocked_id, NEW.blocker_id)
  );
  RETURN NEW;
END
$$;
REVOKE ALL ON FUNCTION public.remove_follows_on_block() FROM PUBLIC;
CREATE TRIGGER community_follows_remove_on_block AFTER INSERT ON public.user_blocks
  FOR EACH ROW EXECUTE FUNCTION public.remove_follows_on_block();

COMMIT;
