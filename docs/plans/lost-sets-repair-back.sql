-- The way back of lost-sets-repair.sql: the 264 logs as ONE set of their totals again (the wrong state of before).
-- Totals and one set as before; completed_at to the second. All or nothing: it stops when one log was edited since.
-- The tombstones say which they are; the repair never touches them. `<uid>` as there. One statement, all or nothing.
do $back$
declare v_uid constant uuid := '<uid>'; v_n int;
begin
  perform set_config('lock_timeout', '5s', true);
  lock table public.workout_log_exercises, public.workout_log_sets in share row exclusive mode;
  create temp table fix on commit drop as
  select e.id, e.user_id, e.workout_log_id, e.exercise_id, coalesce(e.reps, 0) reps, coalesce(e.weight_kg, 0) kg
    from public.workout_log_exercises e join public.workout_log_exercises t
      on t.user_id = e.user_id and t.workout_log_id = e.workout_log_id and t.set_number = e.set_number
     and t.exercise_id = e.exercise_id || ' ' || chr(8249) || 'del:' || left(t.id::text, 8) || chr(8250)
     and t.completed_at = e.completed_at and t.reps is not distinct from e.reps
     and t.weight_kg is not distinct from e.weight_kg
   where e.user_id = v_uid and e.deleted_at is null and e.set_number > 1
     and t.deleted_at >= '2026-12-12T14:12:00Z' and t.deleted_at < '2026-12-12T15:17:00Z';
  select count(*) into v_n from fix;
  if v_n <> 264 or (select count(distinct id) from fix) <> 264 then raise exception 'EXPECTED 264 repaired logs, found %: one was edited, decide by hand', v_n; end if;
  delete from public.workout_log_sets s using fix f
   where s.user_id = f.user_id and s.workout_log_id::text = f.workout_log_id and s.exercise_id = f.exercise_id;
  get diagnostics v_n = row_count;
  if v_n <> 763 then raise exception 'deleted % sets', v_n; end if;
  update public.workout_log_exercises e set set_number = 1, duration_seconds = 0, completed_at = '2026-12-12T13:46:16Z'
    from fix f where e.id = f.id;
  get diagnostics v_n = row_count;
  if v_n <> 264 then raise exception 'updated % logs', v_n; end if;
  insert into public.workout_log_sets (user_id, workout_log_id, exercise_id, set_number, reps, weight_kg, completed_at)
  select user_id, workout_log_id::uuid, exercise_id, 1, reps, kg, '2026-12-12T13:46:16Z' from fix;
end $back$;
