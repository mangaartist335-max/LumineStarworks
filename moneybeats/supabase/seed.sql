-- Local development only. `supabase start` / `supabase db reset` run this;
-- `supabase db push` (hosted projects) never does.
--
-- Marks this database as a development deployment, which allows clearly
-- labelled sandbox organizations and test campaigns. Hosted staging
-- projects set 'staging' during setup; production keeps the default.
update private.deployment_settings set environment = 'development', updated_at = now();
