-- Read-only live verify for migration 211 (OI-184 + OI-78). Run BEFORE (expect rows listed) and AFTER (expect 0 rows).
-- Every row returned is a violation. Uses has_*_privilege plus relacl so a grant from another grantor shows.
with t as (
  select unnest(array['usage_counters','account_deletion_log','admin_metrics_daily','cron_call_log']) as tbl, array[]::text[] as keep_auth
  union all select 'subscriptions', array['SELECT']
  union all select 'promo_code_uses', array['SELECT']
), p as (select unnest(array['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER']) as priv)
select 'table' as kind, 'anon' as role, t.tbl as object, p.priv as privilege
  from t cross join p where has_table_privilege('anon', 'public.'||t.tbl, p.priv)
union all
select 'table','authenticated', t.tbl, p.priv
  from t cross join p
  where has_table_privilege('authenticated', 'public.'||t.tbl, p.priv) and not (p.priv = any(t.keep_auth))
union all
select 'table','service_role', t.tbl, 'MISSING '||p.priv
  from t cross join p where p.priv in ('SELECT','INSERT','UPDATE','DELETE') and not has_table_privilege('service_role','public.'||t.tbl,p.priv)
union all
select 'function', r.rolname, f.fn, 'EXECUTE'
  from (values ('public.get_users_with_message_count(integer)'),
               ('public.match_memories(uuid,extensions.vector,integer,double precision)'),
               ('public.morning_alert_pick_quarter(date,text,boolean,integer,integer)'),
               ('public.cleanup_usage_counters()')) as f(fn)
  cross join (values ('anon'),('authenticated')) as r(rolname)
  where has_function_privilege(r.rolname, f.fn, 'EXECUTE')
union all
select 'function','service_role', f.fn, 'MISSING EXECUTE'
  from (values ('public.get_users_with_message_count(integer)'),
               ('public.match_memories(uuid,extensions.vector,integer,double precision)'),
               ('public.morning_alert_pick_quarter(date,text,boolean,integer,integer)'),
               ('public.cleanup_usage_counters()')) as f(fn)
  where not has_function_privilege('service_role', f.fn, 'EXECUTE')
union all
select 'sequence', r.rolname, q.sq, pr.priv
  from (values ('public.cron_call_log_id_seq'),('public.admin_metrics_daily_id_seq')) as q(sq)
  cross join (values ('anon'),('authenticated')) as r(rolname)
  cross join (values ('USAGE'),('SELECT'),('UPDATE')) as pr(priv)
  where has_sequence_privilege(r.rolname, q.sq, pr.priv)
union all
select 'column-level', r.rolname, c.relname||'.'||a.attname, 'attacl'
  from pg_attribute a join pg_class c on c.oid=a.attrelid join pg_namespace n on n.oid=c.relnamespace
  cross join (values ('anon'),('authenticated')) as r(rolname)
  where n.nspname='public' and a.attacl is not null and a.attnum>0
    and c.relname in ('usage_counters','account_deletion_log','admin_metrics_daily','cron_call_log','subscriptions','promo_code_uses')
    and exists (select 1 from aclexplode(a.attacl) x where x.grantee = (select oid from pg_roles where rolname=r.rolname));
