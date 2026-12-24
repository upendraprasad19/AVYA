-- One user with as many rows and bytes as the founder's account (measured on live 2026-12-23), and the size of client_errors.
SET session_replication_role = replica;
SET client_min_messages = warning;
DO $s$
DECLARE f constant uuid := 'ffffffff-0000-4000-8000-00000000000f'; t0 timestamptz := '2026-09-01T06:00:00Z'; tpl uuid[];
BEGIN
  INSERT INTO user_profile (id,user_id,city) VALUES (gen_random_uuid(),f,'Pune');
  INSERT INTO user_progress (id,user_id,plan_json) SELECT gen_random_uuid(),f,(SELECT jsonb_agg(jsonb_build_object('day',n,'name','Barbell bench press','sets',4,'reps','8-10','cue',md5(n::text))) FROM generate_series(1,9500) n);
  INSERT INTO user_preferences (id,user_id) VALUES (gen_random_uuid(),f);
  INSERT INTO workout_templates (id,user_id,name) SELECT gen_random_uuid(),f,'T'||n FROM generate_series(1,5) n;
  SELECT array_agg(id) INTO tpl FROM workout_templates WHERE user_id=f;
  INSERT INTO template_exercises (id,template_id,order_index,exercise_name) SELECT gen_random_uuid(),tpl[1+n%5],n,'Exercise '||n FROM generate_series(1,21) n;
  INSERT INTO user_custom_exercises (id,user_id,name,logging_type) SELECT gen_random_uuid(),f,'C'||n,'reps' FROM generate_series(1,9) n;
  INSERT INTO workout_logs (id,user_id,workout_name,date,created_at) SELECT gen_random_uuid(),f,'W'||n,current_date-(74-n),now()-(74-n)*interval '1 day' FROM generate_series(1,74) n;
  INSERT INTO workout_log_exercises (id,workout_log_id,user_id,exercise_id,exercise_name,set_number,completed_at) SELECT gen_random_uuid(),'l'||n/8,f,'e'||n%8,'Exercise '||n%8,1+n%8,now()-(654-n)*interval '3 hours' FROM generate_series(1,654) n;
  INSERT INTO workout_log_sets (id,user_id,workout_log_id,exercise_id,set_number,completed_at) SELECT gen_random_uuid(),f,md5((n/20)::text)::uuid,'e'||n%5,1+n%20,now()-(443-n)*interval '3 hours' FROM generate_series(1,443) n;
  INSERT INTO workout_schedule_completions (id,user_id,scheduled_date,completed_at) SELECT gen_random_uuid(),f,current_date-(55-n),now()-(55-n)*interval '1 day' FROM generate_series(1,55) n;
  INSERT INTO weight_logs (id,user_id,date,weight_kg) SELECT gen_random_uuid(),f,current_date-(58-n),70 FROM generate_series(1,58) n;
  INSERT INTO daily_steps (id,user_id,date,steps) SELECT gen_random_uuid(),f,current_date-(28-n),7000 FROM generate_series(1,28) n;
  INSERT INTO nutrition_logs (id,user_id,date,meal_type,rev,updated_at,legacy_rev,entries) SELECT md5('n'||n)::uuid,f,current_date-(66-n),'lunch',1,t0,0,(SELECT jsonb_agg(jsonb_build_object('name','Dal chawal','k',md5((n*10+k)::text),'kcal',320)) FROM generate_series(1,4) k) FROM generate_series(1,66) n;
  INSERT INTO nutrition_log_items (id,log_id,item_index,food_name) SELECT gen_random_uuid(),md5('n'||(1+i%66))::uuid,i/66,'Dal chawal' FROM generate_series(0,233) i;
  INSERT INTO water_logs (id,user_id,date,total_ml) SELECT gen_random_uuid(),f,current_date-(56-n),2500 FROM generate_series(1,56) n;
  INSERT INTO streaks (id,user_id,week_start) SELECT gen_random_uuid(),f,date_trunc('week',current_date)::date-7*(16-n) FROM generate_series(1,16) n;
  INSERT INTO scheduled_workouts (id,user_id,template_id,scheduled_date) SELECT gen_random_uuid(),f,tpl[1+n%5],current_date-(170-n) FROM generate_series(1,196) n;
  INSERT INTO ai_coach_interactions (id,user_id,user_message,ai_response,created_at) SELECT gen_random_uuid(),f,'What should I eat?',repeat('Eat well. ',18),now()-(69-n)*interval '1 day' FROM generate_series(1,69) n;
  INSERT INTO user_schedule_weeks (user_id,week_start,days,updated_at) SELECT f,date_trunc('week',current_date)::date+7*(w-26),(SELECT jsonb_object_agg(d,(SELECT jsonb_agg(jsonb_build_object('exercise','Barbell bench press','sets',4,'reps','8-10','id',md5((w*1000+d*100+x)::text),'cue','Keep the shoulder blades back')) FROM generate_series(1,28) x)) FROM generate_series(1,7) d),t0 FROM generate_series(1,30) w;
  INSERT INTO user_workout_plan (user_id,plan,weeks,updated_at) SELECT f,(SELECT jsonb_agg(jsonb_build_object('exercise','Barbell bench press','id',md5(x::text),'sets',4)) FROM generate_series(1,1700) x),'{}',t0;
  INSERT INTO client_errors (id,user_id,error_code,error_message,op_type,client_version,platform,created_at)
    SELECT gen_random_uuid(),CASE WHEN n%3=0 THEN f END,'event','op=something ms='||n||repeat(' x',60),'restore_op_done','1.0.0+53','android',now()-n*interval '3 minutes' FROM generate_series(1,9700) n;
  INSERT INTO scheduled_workouts (id,user_id,scheduled_date) SELECT gen_random_uuid(),md5((n/60)::text)::uuid,'2026-06-01'::date+n%60 FROM generate_series(1,1800) n;
END $s$;
