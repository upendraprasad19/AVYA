-- OI-782, second part: rebuilds the sets of one tester's 264 collapsed logs from their tombstones, as an estimate.
-- Plan: docs/plans/lost-sets-repair.md. Run once, by hand, after the founder's own go and after the tester has signed
-- out everywhere. ONE statement: it does all of it or nothing. `<uid>` is filled in at run time and is not kept here.
-- `<mode>`: 'dry run' does everything, then raises an error with the counts, so nothing stays; 'run' keeps it.
do $repair$
declare
  v_uid constant uuid := '<uid>';
  v_mode constant text := '<mode>';
  v_n int; v_sets int; v_rest text; v_types text;
begin
  if v_mode not in ('dry run', 'run') then raise exception 'mode?'; end if;
  perform set_config('lock_timeout', '5s', true);
  lock table public.workout_log_exercises, public.workout_log_sets in share row exclusive mode;

  create temp table fix on commit drop as
  with l as (
    select * from public.workout_log_exercises
     where user_id = v_uid and deleted_at is null and set_number = 1
       and completed_at >= '2026-12-12T13:46:00Z' and completed_at < '2026-12-12T13:47:00Z'),
  t as (
    select *, regexp_replace(exercise_id, ' ' || chr(8249) || 'del:[0-9a-f]{8}' || chr(8250) || '$', '') ex
      from public.workout_log_exercises
     where user_id = v_uid and set_number > 1
       and deleted_at >= '2026-12-12T14:12:00Z' and deleted_at < '2026-12-12T15:17:00Z')
  select l.id, l.user_id, l.workout_log_id, l.exercise_id, l.logging_type, t.set_number n,
         coalesce(t.reps, 0) reps, coalesce(t.weight_kg, 0) kg, coalesce(t.duration_seconds, 0) secs,
         coalesce(t.has_warmup_sets, false) warm, t.completed_at
    from l join t on t.workout_log_id = l.workout_log_id and t.ex = l.exercise_id
     and t.logging_type is not distinct from l.logging_type
     and t.reps is not distinct from l.reps and t.weight_kg is not distinct from l.weight_kg;

  select count(*), sum(n), count(*) filter (where logging_type = 'weight_reps') || '/' ||
         count(*) filter (where logging_type = 'bodyweight_reps') || '/' || count(*) filter (where logging_type = 'timed')
    into v_n, v_sets, v_types from fix;
  if v_n <> 264 or v_sets is distinct from 763 or v_types <> '165/39/60'
     or (select count(distinct id) from fix) <> 264 then
    raise exception 'EXPECTED 264 logs, 763 sets, types 165/39/60; found %, %, %', v_n, v_sets, v_types;
  end if;
  -- Everything that is not to change: other accounts, this account's other logs, all tombstones.
  v_rest := (select count(*) || '/' || coalesce(sum(hashtext(e::text)::bigint), 0) from public.workout_log_exercises e
             where e.id not in (select id from fix))
        || ' ' || (select count(*) || '/' || coalesce(sum(hashtext(s::text)::bigint), 0) from public.workout_log_sets s
             where not exists (select 1 from fix f where s.user_id = f.user_id
               and s.workout_log_id::text = f.workout_log_id and s.exercise_id = f.exercise_id));
  -- Each log still holds the one set made of its total: nobody has touched it since.
  if exists (
    select 1 from fix f where (
      select count(*) || '|' || min(s.set_number) || '|' || min(coalesce(s.reps, 0)) || '|' || min(coalesce(s.weight_kg, 0))::float8
        from public.workout_log_sets s
       where s.user_id = f.user_id and s.workout_log_id::text = f.workout_log_id and s.exercise_id = f.exercise_id
    ) is distinct from '1|1|' || f.reps || '|' || f.kg::float8) then
    raise exception 'A log was changed after the loss';
  end if;

  delete from public.workout_log_sets s using fix f
   where s.user_id = f.user_id and s.workout_log_id::text = f.workout_log_id and s.exercise_id = f.exercise_id;
  get diagnostics v_n = row_count;
  if v_n <> 264 then raise exception 'deleted % sets', v_n; end if;
  -- An UPDATE by id: the trigger that deletes sets (migration 155) acts on inserts only.
  update public.workout_log_exercises e
     set set_number = f.n, duration_seconds = f.secs, has_warmup_sets = f.warm, completed_at = f.completed_at
    from fix f where e.id = f.id;
  get diagnostics v_n = row_count;
  if v_n <> 264 then raise exception 'updated % logs', v_n; end if;
  -- As the app writes a set: weight and reps are never null, seconds only for a timed one.
  insert into public.workout_log_sets
    (user_id, workout_log_id, exercise_id, set_number, reps, weight_kg, duration_secs, completed_at)
  select f.user_id, f.workout_log_id::uuid, f.exercise_id, i,
         f.reps / f.n + case when i <= f.reps % f.n then 1 else 0 end, f.kg,
         case when f.logging_type = 'timed' then f.secs / f.n + case when i <= f.secs % f.n then 1 else 0 end end,
         f.completed_at
    from fix f cross join lateral generate_series(1, f.n) i;
  get diagnostics v_n = row_count;
  if v_n <> 763 then raise exception 'inserted % sets', v_n; end if;

  if exists (
    select 1 from fix f join public.workout_log_exercises e on e.id = f.id
      cross join lateral (
        select count(*) c, sum(reps) r, sum(duration_secs) d, min(weight_kg) lo, max(weight_kg) hi,
               bool_and(completed_at = f.completed_at) same_day
          from public.workout_log_sets s
         where s.user_id = f.user_id and s.workout_log_id::text = f.workout_log_id and s.exercise_id = f.exercise_id) x
     where e.deleted_at is not null or e.set_number <> f.n or e.completed_at <> f.completed_at
        or coalesce(e.reps, 0) <> f.reps or coalesce(e.weight_kg, 0) <> f.kg
        or x.c <> f.n or x.r <> f.reps or x.lo <> f.kg or x.hi <> f.kg or not x.same_day
        or (f.logging_type = 'timed') is distinct from (x.d is not null) or coalesce(x.d, f.secs) <> f.secs)
     or v_rest is distinct from (
        (select count(*) || '/' || coalesce(sum(hashtext(e::text)::bigint), 0) from public.workout_log_exercises e
             where e.id not in (select id from fix))
        || ' ' || (select count(*) || '/' || coalesce(sum(hashtext(s::text)::bigint), 0) from public.workout_log_sets s
             where not exists (select 1 from fix f where s.user_id = f.user_id
               and s.workout_log_id::text = f.workout_log_id and s.exercise_id = f.exercise_id))) then
    raise exception 'END STATE is wrong';
  end if;
  if v_mode = 'dry run' then raise exception 'DRY RUN ok: 264 logs, 763 sets; nothing kept'; end if;
end $repair$;
