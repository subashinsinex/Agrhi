BEGIN;

-- The API uses the application connection before assuming a member role.
GRANT SELECT, INSERT, UPDATE ON public.account_deletion_rates TO agrhi_app_user;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.account_deletion_challenges TO agrhi_app_user;
GRANT SELECT, INSERT, UPDATE ON public.account_deletion_requests TO agrhi_app_user;

COMMIT;
