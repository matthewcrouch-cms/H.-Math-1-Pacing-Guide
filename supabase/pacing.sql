-- =====================================================================
-- Honors Math 1 Pacing Guide · Supabase add-on
-- Uses the Math 1 EOC Review project's teacher logins (teachers, teacher_sessions,
-- _teacher, _err), so run it in THAT project, after schema.sql.
-- Supabase → SQL Editor → New query → paste this whole file → Run.
-- Safe to re-run. It adds one table and a few functions and changes nothing else.
-- =====================================================================

-- Every save is kept as its own row, so any earlier version can be restored.
create table if not exists pace_versions (
  id bigserial primary key,
  plan jsonb not null,
  saved_by int references teachers(id) on delete set null,
  saved_by_name text not null default '',
  note text not null default '',
  saved_at timestamptz not null default now()
);
alter table pace_versions enable row level security;
revoke all on pace_versions from anon, authenticated;

-- ---------------- HELPERS ----------------
create or replace function _pace_check(p_plan jsonb) returns void language plpgsql immutable as $$
begin
  if p_plan is null or jsonb_typeof(p_plan) <> 'object'
     or jsonb_typeof(p_plan->'lessons') is distinct from 'array'
     or jsonb_typeof(p_plan->'units') is distinct from 'array'
     or coalesce(p_plan->>'start', '') !~ '^\d{4}-\d{2}-\d{2}$'
     or coalesce(p_plan->>'lastDay', '') !~ '^\d{4}-\d{2}-\d{2}$' then
    perform _err('That plan is missing required parts, so it was not saved.');
  end if;
  if octet_length(p_plan::text) > 300000 then perform _err('That plan is too large to save.'); end if;
end $$;

create or replace function _pace_latest() returns bigint language sql stable security definer set search_path = public as $$
  select max(id) from pace_versions $$;

-- ---------------- PUBLIC (students, anyone) ----------------
-- The current plan plus the department no-school days from the EOC Review admin tab.
create or replace function pace_plan() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v pace_versions;
begin
  select * into v from pace_versions order by id desc limit 1;
  return jsonb_build_object(
    'version', v.id, 'plan', v.plan, 'saved_at', v.saved_at, 'saved_by', v.saved_by_name,
    'no_school', (select coalesce(jsonb_agg(jsonb_build_object('day', day, 'note', note) order by day), '[]') from no_school));
end $$;

-- ---------------- TEACHERS (any active teacher login) ----------------
create or replace function pace_me(p_token text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare t teachers := _teacher(p_token);
begin
  return jsonb_build_object('id', t.id, 'name', t.name, 'is_admin', t.is_admin);
end $$;

-- Saves a new version. p_base is the version the teacher started from; if someone
-- saved in the meantime, the save is refused so nobody's changes are silently lost.
create or replace function pace_save(p_token text, p_plan jsonb, p_base bigint, p_note text) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare t teachers := _teacher(p_token); cur bigint; nid bigint;
begin
  perform _pace_check(p_plan);
  lock table pace_versions in share row exclusive mode;
  cur := _pace_latest();
  if cur is not null and p_base is distinct from cur then perform _err('NEWER_VERSION'); end if;
  insert into pace_versions (plan, saved_by, saved_by_name, note)
    values (p_plan, t.id, t.name, left(coalesce(trim(p_note), ''), 200)) returning id into nid;
  return jsonb_build_object('version', nid, 'saved_at', now(), 'saved_by', t.name);
end $$;

create or replace function pace_history(p_token text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare t teachers := _teacher(p_token);
begin
  return (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'saved_at', saved_at, 'saved_by', saved_by_name, 'note', note,
            'lessons', jsonb_array_length(plan->'lessons')) order by id desc), '[]')
          from (select * from pace_versions order by id desc limit 100) x);
end $$;

-- Puts an earlier version back by saving a copy of it as the newest version.
create or replace function pace_restore(p_token text, p_version bigint, p_base bigint) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare t teachers := _teacher(p_token); old pace_versions; cur bigint; nid bigint;
begin
  select * into old from pace_versions where id = p_version;
  if old.id is null then perform _err('That version no longer exists.'); end if;
  lock table pace_versions in share row exclusive mode;
  cur := _pace_latest();
  if p_base is distinct from cur then perform _err('NEWER_VERSION'); end if;
  insert into pace_versions (plan, saved_by, saved_by_name, note)
    values (old.plan, t.id, t.name, 'Restored version ' || old.id) returning id into nid;
  return jsonb_build_object('version', nid);
end $$;

-- ---------------- PERMISSIONS ----------------
do $$ declare f text; begin
  foreach f in array array['_pace_check(jsonb)', '_pace_latest()'] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
  foreach f in array array['pace_plan()', 'pace_me(text)', 'pace_save(text,jsonb,bigint,text)',
                           'pace_history(text)', 'pace_restore(text,bigint,bigint)'] loop
    execute format('revoke all on function %s from public', f);
    execute format('grant execute on function %s to anon, authenticated', f);
  end loop;
end $$;

-- ---------------- STARTING PLAN ----------------
-- Spring 2027 in the fall sequence (copied from the Google Sheet). Only added if there is no plan yet.
insert into pace_versions (plan, saved_by_name, note)
select '{"start":"2027-01-25","lastDay":"2027-06-02","filler":"Flex Day (Cumulative Review)","units":[{"id":"1","name":"One-Variable Statistics","h":210},{"id":"2","name":"Linear Equations & Inequalities","h":25},{"id":"3","name":"Linear Graphs & Systems","h":265},{"id":"4","name":"Two-Variable Statistics","h":160},{"id":"5","name":"Functions","h":335},{"id":"6","name":"Exponential Functions","h":45},{"id":"7","name":"Introduction to Quadratic Functions","h":115},{"id":"8","name":"Quadratic Equations","h":295},{"id":"9","name":"Sequences","h":185}],"off":[{"from":"2027-02-15","to":"2027-02-15","label":"Presidents'' Day"},{"from":"2027-03-25","to":"2027-04-02","label":"Spring Break"},{"from":"2027-05-31","to":"2027-05-31","label":"Memorial Day"}],"events":[{"date":"2027-02-24","label":"Flex Day"},{"date":"2027-02-25","label":"ACT Day"},{"date":"2027-03-22","label":"Flex Day"},{"date":"2027-03-23","label":"Midterm"},{"date":"2027-04-05","label":"Benchmark"},{"date":"2027-04-06","label":"Benchmark"},{"date":"2027-06-03","label":"Semester Exams"}],"notes":[{"date":"2027-02-24","text":"Early release"},{"date":"2027-04-28","text":"Early release"}],"lessons":[{"u":"1","k":"lesson","r":"Lesson 1","t":"Welcome to Math 1!","id":"l01"},{"u":"1","k":"lesson","r":"Lesson 2","t":"Building a Math Community","id":"l02"},{"u":"2","k":"lesson","r":"Lesson 1","t":"Planning a Pizza Party","id":"l03"},{"u":"2","k":"lesson","r":"Lesson 2","t":"Writing Equations","id":"l04"},{"u":"2","k":"lesson","r":"Lesson 3","t":"Equivalent Equations","id":"l05"},{"u":"2","k":"lesson","r":"Lesson 4","t":"Creating and Solving Equations","id":"l06"},{"u":"2","k":"checkpoint","r":"Lesson 5","t":"Checkpoint & Small-Group Instruction","id":"l07"},{"u":"2","k":"lesson","r":"Lesson 6","t":"Which Variable to Solve For?","id":"l08"},{"u":"2","k":"modeling","r":"Lesson 7","t":"Mathematical Modeling (Req''d)","id":"l09"},{"u":"2","k":"lesson","r":"Lesson 8","t":"Creating and Solving Inequalities","id":"l10"},{"u":"2","k":"test","r":"","t":"Unit 2 Test & PT Lesson","id":"l11"},{"u":"3","k":"lesson","r":"Lesson 1","t":"Equations and Their Graphs","id":"l12"},{"u":"3","k":"lesson","r":"Lesson 2","t":"Connecting Equations to Graphs","id":"l13"},{"u":"3","k":"lesson","r":"Lesson 3","t":"Equations of Lines","id":"l14"},{"u":"3","k":"lesson","r":"Lesson 5","t":"Writing and Solving Systems of Equations","id":"l15"},{"u":"3","k":"lesson","r":"Lesson 6","t":"Solving Systems by Elimination","id":"l16"},{"u":"3","k":"lesson","r":"Lesson 7","t":"Systems of Linear Equations","id":"l17"},{"u":"3","k":"checkpoint","r":"Lesson 8","t":"Checkpoint / Midpoint","id":"l18"},{"u":"3","k":"lesson","r":"Lesson 9","t":"Graphing Linear Inequalities","id":"l19"},{"u":"3","k":"lesson","r":"Lesson 10","t":"Inequalities in Two Variables","id":"l20"},{"u":"3","k":"lesson","r":"Lesson 11","t":"Modeling with Systems of Inequalities","id":"l21"},{"u":"3","k":"lesson","r":"Lesson 4","t":"Perimeter and Area in the Coordinate Plane","id":"l22"},{"u":"3","k":"test","r":"","t":"Unit 3 Test & PT Lesson","id":"l23"},{"u":"9","k":"lesson","r":"Lesson 1","t":"Arithmetic Sequences Intro","id":"l24"},{"u":"9","k":"lesson","r":"Lesson 2","t":"Arithmetic Sequences","id":"l25"},{"u":"1","k":"lesson","r":"Lesson 3","t":"A Gallery of Data","id":"l26"},{"u":"1","k":"lesson","r":"Lesson 4","t":"Standard Deviation","id":"l27"},{"u":"1","k":"checkpoint","r":"Lesson 5","t":"Checkpoint & Small-Group Instruction","id":"l28"},{"u":"1","k":"lesson","r":"Lesson 6","t":"Interpreting Data Sets","id":"l29"},{"u":"1","k":"lesson","r":"Lesson 7","t":"Comparing Data Sets","id":"l30"},{"u":"1","k":"test","r":"","t":"Unit 1 Test & PT Lesson","id":"l31"},{"u":"4","k":"lesson","r":"Lesson 1","t":"Describing Scatter Plots","id":"l32"},{"u":"4","k":"lesson","r":"Lesson 2","t":"Linear Models","id":"l33"},{"u":"4","k":"lesson","r":"Lesson 3","t":"Residuals and Causal Relationships","id":"l34"},{"u":"4","k":"modeling","r":"Lesson 4","t":"Mathematical Modeling (Req''d)","id":"l35"},{"u":"4","k":"test","r":"","t":"Unit 4 Test & PT Lesson","id":"l36"},{"u":"5","k":"lesson","r":"Lesson 1","t":"Describing & Graphing Situations","id":"l37"},{"u":"5","k":"lesson","r":"Lesson 2","t":"Interpreting & Using Function Notation","id":"l38"},{"u":"5","k":"lesson","r":"Lesson 3","t":"Features of Graphs & Average Rate of Change","id":"l39"},{"u":"5","k":"checkpoint","r":"Lesson 4","t":"Checkpoint & Small-Group Instruction","id":"l40"},{"u":"5","k":"optional","r":"Lesson 5","t":"Comparing Graphs (Optional)","id":"l41"},{"u":"5","k":"lesson","r":"Lesson 6","t":"Domain and Range","id":"l42"},{"u":"5","k":"test","r":"","t":"Unit 5 Test & PT Lesson","id":"l43"},{"u":"6","k":"lesson","r":"Lesson 1","t":"Properties of Exponents","id":"l44"},{"u":"6","k":"lesson","r":"Lesson 2","t":"Growing and Growing","id":"l45"},{"u":"6","k":"lesson","r":"Lesson 3","t":"Growth and Decay","id":"l46"},{"u":"6","k":"lesson","r":"Lesson 4","t":"Visualizing Decay","id":"l47"},{"u":"6","k":"checkpoint","r":"Lesson 5","t":"Checkpoint & Small-Group Instruction","id":"l48"},{"u":"6","k":"lesson","r":"Lesson 6","t":"Exponential Situations as Functions","id":"l49"},{"u":"6","k":"lesson","r":"Lesson 7","t":"Reasoning about Exponential Graphs","id":"l50"},{"u":"6","k":"lesson","r":"Lesson 8","t":"Interpreting Rates: Percent Change","id":"l51"},{"u":"6","k":"lesson","r":"Lesson 9","t":"Modeling with Exponentials","id":"l52"},{"u":"6","k":"modeling","r":"Lesson 10","t":"Mathematical Modeling (Req''d)","id":"l53"},{"u":"6","k":"test","r":"","t":"Unit 6 Test & PT Lesson","id":"l54"},{"u":"9","k":"lesson","r":"","t":"Geometric Sequences","id":"l55"},{"u":"7","k":"lesson","r":"Lesson 1","t":"A Different Kind of Change","id":"l56"},{"u":"7","k":"lesson","r":"Lesson 2","t":"Comparing Quadratics & Exponentials","id":"l57"},{"u":"7","k":"lesson","r":"Lesson 3","t":"Building Quadratic Functions","id":"l58"},{"u":"7","k":"lesson","r":"Lesson 4","t":"Standard and Factored Form","id":"l59"},{"u":"7","k":"checkpoint","r":"Lesson 5","t":"Checkpoint & Small-Group Instruction","id":"l60"},{"u":"7","k":"lesson","r":"Lesson 6","t":"Graphs of Functions","id":"l61"},{"u":"7","k":"lesson","r":"Lesson 7","t":"Graphing the Standard Form","id":"l62"},{"u":"7","k":"test","r":"","t":"Unit 7 Test & PT Lesson","id":"l63"},{"u":"8","k":"lesson","r":"Lesson 1","t":"Finding Unknown Inputs","id":"l64"},{"u":"8","k":"lesson","r":"Lesson 2","t":"Solving Quadratic Expressions","id":"l65"},{"u":"8","k":"lesson","r":"Lesson 3","t":"Zero Product Property","id":"l66"},{"u":"8","k":"lesson","r":"Lesson 5","t":"Rewriting Quadratic Expressions","id":"l67"},{"u":"8","k":"lesson","r":"Lesson 6","t":"Rewrite and Solve by Factoring","id":"l68"},{"u":"8","k":"checkpoint","r":"","t":"Factoring Checkpoint","id":"l69"},{"u":"8","k":"lesson","r":"Lesson 7","t":"Factor to Find Key Features","id":"l70"},{"u":"8","k":"flex","r":"Lesson 8","t":"Mathematical Modeling (Opt.) / Flex Day","id":"l71"},{"u":"8","k":"test","r":"","t":"Unit 8 Test & PT Lesson","id":"l72"}]}'::jsonb, 'Setup', 'Starting plan from the Google Sheet'
where not exists (select 1 from pace_versions);
