BEGIN;

-- 001 grants table privileges but RLS still denies SET LOCAL ROLE agrhi_admin
-- for a non-owner. Only allow the operations used by the moderation services.
CREATE POLICY moderation_post_read ON public.community_posts
  FOR SELECT TO agrhi_admin USING (CURRENT_USER = 'agrhi_admin');
CREATE POLICY moderation_comment_read ON public.post_comments
  FOR SELECT TO agrhi_admin USING (CURRENT_USER = 'agrhi_admin');
CREATE POLICY moderation_report_read ON public.content_reports
  FOR SELECT TO agrhi_admin USING (CURRENT_USER = 'agrhi_admin');
CREATE POLICY moderation_report_insert ON public.content_reports
  FOR INSERT TO agrhi_admin WITH CHECK (CURRENT_USER = 'agrhi_admin');
CREATE POLICY moderation_case_read ON public.content_moderation
  FOR SELECT TO agrhi_admin USING (CURRENT_USER = 'agrhi_admin');
CREATE POLICY moderation_case_insert ON public.content_moderation
  FOR INSERT TO agrhi_admin WITH CHECK (CURRENT_USER = 'agrhi_admin');
CREATE POLICY moderation_case_update ON public.content_moderation
  FOR UPDATE TO agrhi_admin USING (CURRENT_USER = 'agrhi_admin') WITH CHECK (CURRENT_USER = 'agrhi_admin');
CREATE POLICY moderation_action_read ON public.moderation_actions
  FOR SELECT TO agrhi_admin USING (CURRENT_USER = 'agrhi_admin');
CREATE POLICY moderation_action_insert ON public.moderation_actions
  FOR INSERT TO agrhi_admin WITH CHECK (CURRENT_USER = 'agrhi_admin');
CREATE POLICY moderation_settings_read ON public.moderation_settings
  FOR SELECT TO agrhi_admin USING (CURRENT_USER = 'agrhi_admin');
CREATE POLICY moderation_settings_update ON public.moderation_settings
  FOR UPDATE TO agrhi_admin USING (CURRENT_USER = 'agrhi_admin') WITH CHECK (CURRENT_USER = 'agrhi_admin');

COMMIT;
