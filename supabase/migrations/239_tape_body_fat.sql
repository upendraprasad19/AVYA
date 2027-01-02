-- Intent: a neck site for body measurements, and the column saying where the stored body fat figure came from
--   (tape measurements, body fat step B).
-- Destructive?: no   -- two nullable columns, no default, no existing row touched
-- Rollback strategy: inline   -- drop the two columns (commented below) after reverting the app
-- Linked diagnose-doc: n/a   -- plan docs/plans/body-fat-tape.md

SET lock_timeout = '5s';

ALTER TABLE public.body_measurements ADD COLUMN IF NOT EXISTS neck numeric;
ALTER TABLE public.user_profile ADD COLUMN IF NOT EXISTS body_fat_source text;

RESET lock_timeout;

-- Rollback (commented):
-- ALTER TABLE public.body_measurements DROP COLUMN neck;
-- ALTER TABLE public.user_profile DROP COLUMN body_fat_source;
