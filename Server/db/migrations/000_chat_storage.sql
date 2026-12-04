BEGIN;

-- Apply to the application's base schema before migration 004 on new databases.
-- This can also provision chat storage in an existing installation.
CREATE TABLE IF NOT EXISTS public.chat_sessions (
  session_id uuid PRIMARY KEY,
  user_id uuid NOT NULL REFERENCES public.users_auth(user_id) ON DELETE CASCADE,
  title text NOT NULL DEFAULT 'New Chat',
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  is_active boolean NOT NULL DEFAULT true
);

CREATE TABLE IF NOT EXISTS public.chat_messages (
  message_id uuid PRIMARY KEY,
  session_id uuid NOT NULL REFERENCES public.chat_sessions(session_id) ON DELETE CASCADE,
  role text NOT NULL CHECK (role IN ('user', 'assistant')),
  content text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS chat_sessions_owner_updated_idx
  ON public.chat_sessions (user_id, updated_at DESC);
CREATE INDEX IF NOT EXISTS chat_messages_session_created_idx
  ON public.chat_messages (session_id, created_at, role DESC, message_id);

ALTER TABLE public.chat_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.chat_messages ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.chat_sessions, public.chat_messages FROM PUBLIC;
GRANT SELECT, INSERT, UPDATE ON public.chat_sessions
  TO agrhi_consumer, agrhi_expert, agrhi_farmer, agrhi_retailer, agrhi_app_user, agrhi_admin;
GRANT SELECT, INSERT ON public.chat_messages
  TO agrhi_consumer, agrhi_expert, agrhi_farmer, agrhi_retailer, agrhi_app_user, agrhi_admin;

-- Restrictive policies also constrain application roles on installations with
-- legacy permissive policies. The connection owner retains maintenance access.
DROP POLICY IF EXISTS agrhi_chat_sessions_access ON public.chat_sessions;
DROP POLICY IF EXISTS agrhi_chat_sessions_owner ON public.chat_sessions;
CREATE POLICY agrhi_chat_sessions_access ON public.chat_sessions
  TO agrhi_consumer, agrhi_expert, agrhi_farmer, agrhi_retailer, agrhi_app_user, agrhi_admin
  USING (true) WITH CHECK (true);
CREATE POLICY agrhi_chat_sessions_owner ON public.chat_sessions AS RESTRICTIVE
  TO agrhi_consumer, agrhi_expert, agrhi_farmer, agrhi_retailer, agrhi_app_user, agrhi_admin
  USING (user_id = nullif(current_setting('app.current_user_id', true), '')::uuid)
  WITH CHECK (user_id = nullif(current_setting('app.current_user_id', true), '')::uuid);

DROP POLICY IF EXISTS agrhi_chat_messages_access ON public.chat_messages;
DROP POLICY IF EXISTS agrhi_chat_messages_owner ON public.chat_messages;
CREATE POLICY agrhi_chat_messages_access ON public.chat_messages
  TO agrhi_consumer, agrhi_expert, agrhi_farmer, agrhi_retailer, agrhi_app_user, agrhi_admin
  USING (true) WITH CHECK (true);
CREATE POLICY agrhi_chat_messages_owner ON public.chat_messages AS RESTRICTIVE
  TO agrhi_consumer, agrhi_expert, agrhi_farmer, agrhi_retailer, agrhi_app_user, agrhi_admin
  USING (EXISTS (
    SELECT 1 FROM public.chat_sessions s
    WHERE s.session_id = chat_messages.session_id
      AND s.user_id = nullif(current_setting('app.current_user_id', true), '')::uuid
      AND s.is_active
  ))
  WITH CHECK (EXISTS (
    SELECT 1 FROM public.chat_sessions s
    WHERE s.session_id = chat_messages.session_id
      AND s.user_id = nullif(current_setting('app.current_user_id', true), '')::uuid
      AND s.is_active
  ));

-- Migration 004 installs this on the normal upgrade path.
DO $$
BEGIN
  IF to_regprocedure('public.account_deletion_guard()') IS NOT NULL
    AND NOT EXISTS (
      SELECT 1 FROM pg_trigger
      WHERE tgrelid = 'public.chat_sessions'::regclass
        AND tgname = 'account_deletion_guard'
        AND NOT tgisinternal
    ) THEN
    CREATE TRIGGER account_deletion_guard BEFORE INSERT OR UPDATE ON public.chat_sessions
      FOR EACH ROW EXECUTE FUNCTION public.account_deletion_guard('user_id');
  END IF;
END;
$$;

COMMIT;
