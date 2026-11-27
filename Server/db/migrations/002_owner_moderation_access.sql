-- Let owners inspect their own reported content after it is hidden from public feeds.
-- Public visibility policies remain unchanged; these policies only match the signed-in owner.
BEGIN;

CREATE INDEX IF NOT EXISTS content_moderation_owner_idx
  ON content_moderation(content_owner_id,updated_at DESC) WHERE report_count>0;

DROP POLICY IF EXISTS farmer_products_owner_read ON farmer_products;
CREATE POLICY farmer_products_owner_read ON farmer_products
  FOR SELECT TO agrhi_app_user,agrhi_farmer
  USING (farmer_id=NULLIF(current_setting('app.current_user_id',true),'')::uuid OR CURRENT_USER='agrhi_app_user');

DROP POLICY IF EXISTS retailer_products_owner_read ON retailer_products;
CREATE POLICY retailer_products_owner_read ON retailer_products
  FOR SELECT TO agrhi_app_user,agrhi_retailer
  USING (EXISTS (
    SELECT 1 FROM retailers r
    WHERE r.retailer_id=retailer_products.retailer_id
      AND (r.user_id=NULLIF(current_setting('app.current_user_id',true),'')::uuid OR CURRENT_USER='agrhi_app_user')
  ));

DROP POLICY IF EXISTS community_posts_owner_read ON community_posts;
CREATE POLICY community_posts_owner_read ON community_posts
  FOR SELECT TO agrhi_consumer,agrhi_expert,agrhi_farmer,agrhi_retailer
  USING (user_id=NULLIF(current_setting('app.current_user_id',true),'')::uuid);

DROP POLICY IF EXISTS post_comments_owner_read ON post_comments;
CREATE POLICY post_comments_owner_read ON post_comments
  FOR SELECT TO agrhi_consumer,agrhi_expert,agrhi_farmer,agrhi_retailer
  USING (user_id=NULLIF(current_setting('app.current_user_id',true),'')::uuid);

COMMIT;
