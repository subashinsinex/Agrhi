-- AGRHI common report and moderation system.
-- Apply once with a database owner account before deploying the server changes.
BEGIN;

CREATE TABLE IF NOT EXISTS community_posts (
  id BIGSERIAL PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES users_auth(user_id) ON DELETE CASCADE,
  content TEXT NOT NULL,
  category VARCHAR(80) NOT NULL DEFAULT 'general',
  media_url TEXT,
  media_type VARCHAR(20) NOT NULL DEFAULT 'none',
  video_thumbnail TEXT,
  video_duration INTEGER,
  is_processing BOOLEAN NOT NULL DEFAULT FALSE,
  likes_count INTEGER NOT NULL DEFAULT 0,
  comments_count INTEGER NOT NULL DEFAULT 0,
  created_at TIMESTAMP NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMP NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS post_comments (
  id BIGSERIAL PRIMARY KEY,
  post_id BIGINT NOT NULL REFERENCES community_posts(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES users_auth(user_id) ON DELETE CASCADE,
  parent_comment_id BIGINT REFERENCES post_comments(id) ON DELETE CASCADE,
  content TEXT NOT NULL,
  created_at TIMESTAMP NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS post_likes (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  post_id BIGINT NOT NULL REFERENCES community_posts(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES users_auth(user_id) ON DELETE CASCADE,
  created_at TIMESTAMP NOT NULL DEFAULT NOW(),
  CONSTRAINT post_likes_post_user_unique UNIQUE(post_id,user_id)
);

ALTER TABLE post_comments ADD COLUMN IF NOT EXISTS parent_comment_id BIGINT REFERENCES post_comments(id) ON DELETE CASCADE;
CREATE INDEX IF NOT EXISTS community_posts_created_idx ON community_posts(created_at DESC);
CREATE INDEX IF NOT EXISTS post_comments_post_created_idx ON post_comments(post_id,created_at);

CREATE TABLE IF NOT EXISTS content_reports (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  reporter_id UUID NOT NULL REFERENCES users_auth(user_id) ON DELETE CASCADE,
  content_type VARCHAR(32) NOT NULL CHECK (content_type IN ('farm_product','retail_product','community_post','community_comment')),
  content_id TEXT NOT NULL,
  reason VARCHAR(64) NOT NULL CHECK (reason IN ('inappropriate','misleading','spam','fraud','harassment','copyright','other')),
  description TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CONSTRAINT content_reports_unique_reporter_target UNIQUE(reporter_id,content_type,content_id)
);

CREATE TABLE IF NOT EXISTS content_moderation (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  content_type VARCHAR(32) NOT NULL CHECK (content_type IN ('farm_product','retail_product','community_post','community_comment')),
  content_id TEXT NOT NULL,
  content_owner_id UUID REFERENCES users_auth(user_id) ON DELETE SET NULL,
  status VARCHAR(20) NOT NULL DEFAULT 'visible' CHECK (status IN ('visible','hidden','suspended','removed')),
  priority VARCHAR(20) NOT NULL DEFAULT 'normal' CHECK (priority IN ('normal','high','critical')),
  report_count INTEGER NOT NULL DEFAULT 0,
  admin_remarks TEXT,
  reviewed_by UUID REFERENCES users_auth(user_id) ON DELETE SET NULL,
  reviewed_at TIMESTAMPTZ,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CONSTRAINT content_moderation_target_unique UNIQUE(content_type,content_id)
);

CREATE TABLE IF NOT EXISTS moderation_actions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  moderation_id UUID NOT NULL REFERENCES content_moderation(id) ON DELETE CASCADE,
  admin_id UUID NOT NULL REFERENCES users_auth(user_id) ON DELETE RESTRICT,
  action VARCHAR(32) NOT NULL CHECK (action IN ('review','hide','restore','suspend','remove','remark','threshold_update')),
  previous_status VARCHAR(20),
  new_status VARCHAR(20),
  remarks TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS moderation_settings (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  setting_key VARCHAR(64) NOT NULL UNIQUE,
  high_priority_threshold INTEGER NOT NULL DEFAULT 10 CHECK (high_priority_threshold > 0),
  auto_hide_threshold INTEGER NOT NULL DEFAULT 25 CHECK (auto_hide_threshold > 0),
  critical_threshold INTEGER NOT NULL DEFAULT 50 CHECK (critical_threshold > 0),
  updated_by UUID REFERENCES users_auth(user_id) ON DELETE SET NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CHECK (high_priority_threshold <= auto_hide_threshold AND auto_hide_threshold <= critical_threshold)
);

INSERT INTO moderation_settings(setting_key) VALUES ('default') ON CONFLICT(setting_key) DO NOTHING;

CREATE OR REPLACE FUNCTION content_is_publicly_visible(target_type TEXT,target_id TEXT)
RETURNS BOOLEAN LANGUAGE SQL STABLE SECURITY DEFINER SET search_path=pg_catalog,public AS $$
  SELECT NOT EXISTS (SELECT 1 FROM public.content_moderation m
    WHERE m.content_type=target_type AND m.content_id=target_id
      AND m.status IN ('hidden','suspended','removed'))
$$;

CREATE INDEX IF NOT EXISTS content_reports_target_idx ON content_reports(content_type,content_id,created_at DESC);
CREATE INDEX IF NOT EXISTS content_moderation_status_idx ON content_moderation(status,priority,updated_at DESC);
CREATE INDEX IF NOT EXISTS moderation_actions_history_idx ON moderation_actions(moderation_id,created_at DESC);

DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='agrhi_admin') THEN RAISE EXCEPTION 'agrhi_admin role is required'; END IF;
END $$;

ALTER TABLE content_reports ENABLE ROW LEVEL SECURITY;
ALTER TABLE content_moderation ENABLE ROW LEVEL SECURITY;
ALTER TABLE moderation_actions ENABLE ROW LEVEL SECURITY;
ALTER TABLE moderation_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE community_posts ENABLE ROW LEVEL SECURITY;
ALTER TABLE post_comments ENABLE ROW LEVEL SECURITY;
ALTER TABLE post_likes ENABLE ROW LEVEL SECURITY;

DO $$ DECLARE role_name TEXT; BEGIN
  FOREACH role_name IN ARRAY ARRAY['agrhi_consumer','agrhi_expert','agrhi_farmer','agrhi_retailer'] LOOP
    EXECUTE format('GRANT SELECT, INSERT ON content_reports TO %I',role_name);
    EXECUTE format('GRANT SELECT ON content_moderation TO %I',role_name);
    EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON community_posts, post_comments, post_likes TO %I',role_name);
    EXECUTE format('GRANT USAGE, SELECT ON SEQUENCE community_posts_id_seq, post_comments_id_seq TO %I',role_name);
  END LOOP;
  GRANT SELECT, INSERT, UPDATE, DELETE ON content_reports, content_moderation, moderation_actions, moderation_settings, community_posts, post_comments, post_likes TO agrhi_admin;
  GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO agrhi_admin;
END $$;

DROP POLICY IF EXISTS content_reports_own_read ON content_reports;
CREATE POLICY content_reports_own_read ON content_reports FOR SELECT TO agrhi_consumer,agrhi_expert,agrhi_farmer,agrhi_retailer USING (reporter_id=NULLIF(current_setting('app.current_user_id',true),'')::uuid);
DROP POLICY IF EXISTS content_reports_own_insert ON content_reports;
CREATE POLICY content_reports_own_insert ON content_reports FOR INSERT TO agrhi_consumer,agrhi_expert,agrhi_farmer,agrhi_retailer WITH CHECK (reporter_id=NULLIF(current_setting('app.current_user_id',true),'')::uuid);
DROP POLICY IF EXISTS content_moderation_public_read ON content_moderation;
CREATE POLICY content_moderation_public_read ON content_moderation FOR SELECT TO agrhi_consumer,agrhi_expert,agrhi_farmer,agrhi_retailer USING (status='visible');
GRANT EXECUTE ON FUNCTION content_is_publicly_visible(TEXT,TEXT) TO agrhi_consumer,agrhi_expert,agrhi_farmer,agrhi_retailer,agrhi_admin;

DROP POLICY IF EXISTS farmer_products_public ON farmer_products;
CREATE POLICY farmer_products_public ON farmer_products FOR SELECT TO agrhi_consumer,agrhi_expert,agrhi_retailer USING (is_available=true AND content_is_publicly_visible('farm_product',product_id::text));
DROP POLICY IF EXISTS farmer_products_own ON farmer_products;
CREATE POLICY farmer_products_own ON farmer_products FOR ALL TO agrhi_app_user,agrhi_farmer USING ((farmer_id=NULLIF(current_setting('app.current_user_id',true),'')::uuid OR CURRENT_USER='agrhi_app_user') AND content_is_publicly_visible('farm_product',product_id::text)) WITH CHECK ((farmer_id=NULLIF(current_setting('app.current_user_id',true),'')::uuid OR CURRENT_USER='agrhi_app_user') AND content_is_publicly_visible('farm_product',product_id::text));
DROP POLICY IF EXISTS retailer_products_public ON retailer_products;
CREATE POLICY retailer_products_public ON retailer_products FOR SELECT TO agrhi_consumer,agrhi_expert,agrhi_farmer USING (is_active=true AND content_is_publicly_visible('retail_product',product_id::text));
DROP POLICY IF EXISTS retailer_products_own ON retailer_products;
CREATE POLICY retailer_products_own ON retailer_products FOR ALL TO agrhi_app_user,agrhi_retailer USING (EXISTS (SELECT 1 FROM retailers r WHERE r.retailer_id=retailer_products.retailer_id AND (r.user_id=NULLIF(current_setting('app.current_user_id',true),'')::uuid OR CURRENT_USER='agrhi_app_user')) AND content_is_publicly_visible('retail_product',product_id::text)) WITH CHECK (EXISTS (SELECT 1 FROM retailers r WHERE r.retailer_id=retailer_products.retailer_id AND (r.user_id=NULLIF(current_setting('app.current_user_id',true),'')::uuid OR CURRENT_USER='agrhi_app_user')) AND content_is_publicly_visible('retail_product',product_id::text));

DROP POLICY IF EXISTS community_posts_public_read ON community_posts;
CREATE POLICY community_posts_public_read ON community_posts FOR SELECT TO agrhi_consumer,agrhi_expert,agrhi_farmer,agrhi_retailer USING (content_is_publicly_visible('community_post',community_posts.id::text));
DROP POLICY IF EXISTS community_posts_owner_insert ON community_posts;
CREATE POLICY community_posts_owner_insert ON community_posts FOR INSERT TO agrhi_consumer,agrhi_expert,agrhi_farmer,agrhi_retailer WITH CHECK (user_id=NULLIF(current_setting('app.current_user_id',true),'')::uuid);
DROP POLICY IF EXISTS community_posts_owner_update ON community_posts;
CREATE POLICY community_posts_owner_update ON community_posts FOR UPDATE TO agrhi_consumer,agrhi_expert,agrhi_farmer,agrhi_retailer USING (user_id=NULLIF(current_setting('app.current_user_id',true),'')::uuid) WITH CHECK (user_id=NULLIF(current_setting('app.current_user_id',true),'')::uuid);
DROP POLICY IF EXISTS community_posts_owner_delete ON community_posts;
CREATE POLICY community_posts_owner_delete ON community_posts FOR DELETE TO agrhi_consumer,agrhi_expert,agrhi_farmer,agrhi_retailer USING (user_id=NULLIF(current_setting('app.current_user_id',true),'')::uuid);
DROP POLICY IF EXISTS post_comments_public_read ON post_comments;
CREATE POLICY post_comments_public_read ON post_comments FOR SELECT TO agrhi_consumer,agrhi_expert,agrhi_farmer,agrhi_retailer USING (content_is_publicly_visible('community_comment',post_comments.id::text));
DROP POLICY IF EXISTS post_comments_owner_insert ON post_comments;
CREATE POLICY post_comments_owner_insert ON post_comments FOR INSERT TO agrhi_consumer,agrhi_expert,agrhi_farmer,agrhi_retailer WITH CHECK (user_id=NULLIF(current_setting('app.current_user_id',true),'')::uuid);
DROP POLICY IF EXISTS post_comments_owner_delete ON post_comments;
CREATE POLICY post_comments_owner_delete ON post_comments FOR DELETE TO agrhi_consumer,agrhi_expert,agrhi_farmer,agrhi_retailer USING (user_id=NULLIF(current_setting('app.current_user_id',true),'')::uuid);
DROP POLICY IF EXISTS post_likes_own ON post_likes;
CREATE POLICY post_likes_own ON post_likes FOR ALL TO agrhi_consumer,agrhi_expert,agrhi_farmer,agrhi_retailer USING (user_id=NULLIF(current_setting('app.current_user_id',true),'')::uuid) WITH CHECK (user_id=NULLIF(current_setting('app.current_user_id',true),'')::uuid);

COMMIT;
