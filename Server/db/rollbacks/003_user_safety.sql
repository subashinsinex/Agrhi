-- Roll back the dependent Server version first. This removes the new feature records.
BEGIN;
DROP TRIGGER user_safety_farm_publication ON public.farmer_products;
DROP TRIGGER user_safety_retail_publication ON public.retailer_products;
DROP FUNCTION public.enforce_marketplace_publication();
DROP FUNCTION public.marketplace_inventory_visible(uuid);
DROP FUNCTION public.marketplace_seller_visible(uuid);
DROP FUNCTION public.user_safety_restricted(uuid, text);
DROP FUNCTION public.user_pair_blocked(uuid, uuid);
DROP TABLE public.user_moderation_actions;
DROP TABLE public.user_reports;
DROP TABLE public.user_moderation_cases;
DROP TABLE public.user_blocks;
COMMIT;
