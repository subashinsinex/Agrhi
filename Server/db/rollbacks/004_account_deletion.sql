-- Stop all dependent Server versions/workers first. This cannot restore deleted data or files.
BEGIN;
DO $$
DECLARE tbl text;
BEGIN
  IF EXISTS (SELECT 1 FROM public.account_deletion_requests WHERE state IN ('processing','cleanup')) THEN
    RAISE EXCEPTION 'Resolve claimed deletion requests before rolling back';
  END IF;
  IF EXISTS (SELECT 1 FROM public.community_posts WHERE user_id IS NULL)
    OR EXISTS (SELECT 1 FROM public.moderation_actions WHERE admin_id IS NULL) THEN
    RAISE EXCEPTION 'Existing anonymous records require an approved compatibility migration before rollback';
  END IF;
  FOREACH tbl IN ARRAY ARRAY['user_details','community_posts','post_comments','post_likes','farms','user_crops',
    'disease_analysis_results','farmer_products','farmer_shop_place','retailers','retailer_products',
    'feedback','chat_sessions','password_reset_tokens','email_otp_verifications'] LOOP
    EXECUTE format('DROP TRIGGER account_deletion_guard ON public.%I',tbl);
  END LOOP;
END $$;
DROP TRIGGER reset_changed_email_verification ON public.users_auth;
DROP FUNCTION public.reset_changed_email_verification();
DROP FUNCTION public.account_deletion_guard();
DROP TABLE public.account_deletion_media,public.account_deletion_requests,
  public.account_deletion_rates,public.account_deletion_challenges;
ALTER TABLE public.moderation_actions DROP CONSTRAINT moderation_actions_admin_id_fkey;
ALTER TABLE public.moderation_actions ALTER COLUMN admin_id SET NOT NULL;
ALTER TABLE public.moderation_actions ADD CONSTRAINT moderation_actions_admin_id_fkey
  FOREIGN KEY (admin_id) REFERENCES public.users_auth(user_id) ON DELETE RESTRICT;
ALTER TABLE public.community_posts ALTER COLUMN user_id SET NOT NULL;
ALTER TABLE public.users_auth DROP COLUMN deletion_started_at;
COMMIT;
