-- Access hardening: membership can't be self-granted, profiles are private
-- to wardmates, notes are stamped and only their author edits them, a
-- ward outlives its creator's account, and the activity feed is admin-only.
\set ON_ERROR_STOP 1
grant all on all tables in schema public to authenticated;
insert into auth.users (id, email, raw_user_meta_data) values
 ('aaaaaaaa-0000-0000-0000-000000000001','a@x.com','{"name":"Dr A"}'),
 ('bbbbbbbb-0000-0000-0000-000000000002','b@x.com','{"name":"Nurse B","role":"nurse"}'),
 ('eeeeeeee-0000-0000-0000-000000000005','e@x.com','{"name":"Dr E"}'),
 ('dddddddd-0000-0000-0000-000000000004','d@x.com','{"name":"Outsider D","ward_id":"11111"}');

do $$ begin
  if (select ward_ids from public.profiles where id = 'dddddddd-0000-0000-0000-000000000004') <> '{}'
    then raise exception 'SIGN-UP METADATA GRANTED A WARD'; end if;
  raise notice 'sign-up metadata never grants a ward';
end $$;

set role authenticated; set request.jwt.claim.sub = 'aaaaaaaa-0000-0000-0000-000000000001';
insert into public.wards (id, name, creator_id) values ('11111','NICU','aaaaaaaa-0000-0000-0000-000000000001');
select public.join_ward('11111');
insert into public.patients (id, name, ward_id) values ('cccccccc-0000-0000-0000-000000000001','Baby of Priya','11111');
select public.bump_metric('patient', 'Admitted Baby of Priya');
insert into public.notes (id, patient_id, ward_id, content) values
 ('22222222-0000-0000-0000-000000000001','cccccccc-0000-0000-0000-000000000001','11111','Give 10 mg');
insert into public.note_comments (id, note_id, text) values
 ('33333333-0000-0000-0000-000000000001','22222222-0000-0000-0000-000000000001','Dose checked');
set request.jwt.claim.sub = 'bbbbbbbb-0000-0000-0000-000000000002'; select public.join_ward('11111');
set request.jwt.claim.sub = 'eeeeeeee-0000-0000-0000-000000000005'; select public.join_ward('11111');

-- 1. Membership and profiles
set request.jwt.claim.sub = 'dddddddd-0000-0000-0000-000000000004';
do $$ begin
  if (select count(*) from public.profiles) <> 1 then raise exception 'OUTSIDER READS OTHER PROFILES'; end if;
  update public.profiles set name = 'Dr D' where id = auth.uid();
  if (select name from public.profiles where id = auth.uid()) <> 'Dr D' then raise exception 'NAME EDIT BLOCKED'; end if;
  raise notice 'outsiders see only their own profile and can still edit their name';
end $$;
do $$ begin update public.profiles set ward_ids = array['11111'] where id = auth.uid();
  raise exception 'SELF-GRANTED MEMBERSHIP';
exception when insufficient_privilege then raise notice 'ward_ids not editable through the API'; end $$;
do $$ begin update public.profiles set ward_id = '11111' where id = auth.uid();
  raise exception 'SELF-SET CURRENT WARD';
exception when insufficient_privilege then raise notice 'ward_id not editable through the API'; end $$;
do $$ begin
  delete from public.profiles where id = auth.uid();
  if (select count(*) from public.profiles where id = auth.uid()) <> 1 then raise exception 'PROFILE DELETED DIRECTLY'; end if;
  if (select count(*) from public.patients) <> 0 then raise exception 'OUTSIDER SEES PATIENTS'; end if;
  raise notice 'no direct profile delete; outsider still sees no patients';
end $$;

set request.jwt.claim.sub = 'bbbbbbbb-0000-0000-0000-000000000002';
do $$ begin
  if (select count(*) from public.profiles) <> 3 then raise exception 'WARDMATES NOT VISIBLE'; end if;
  if (select count(*) from public.recent_activity) <> 0 then raise exception 'ACTIVITY FEED NOT ADMIN-ONLY'; end if;
  raise notice 'wardmates see each other; the activity feed is hidden';
end $$;

-- 2. Notes
do $$ begin update public.notes set content = 'Give 100 mg' where id = '22222222-0000-0000-0000-000000000001';
  raise exception 'EDITED SOMEONE ELSE''S NOTE';
exception when insufficient_privilege then raise notice 'only the author edits a note'; end $$;
do $$ begin update public.notes set author_name = 'Dr E' where id = '22222222-0000-0000-0000-000000000001';
  raise exception 'CHANGED THE AUTHOR';
exception when insufficient_privilege then raise notice 'author can''t be changed'; end $$;
update public.notes set is_acknowledged = true, acknowledged_by = 'Dr E'
 where id = '22222222-0000-0000-0000-000000000001';
insert into public.notes (patient_id, ward_id, author_id, author_name, content) values
 ('cccccccc-0000-0000-0000-000000000001','11111','aaaaaaaa-0000-0000-0000-000000000001','Dr A','Forged order');
insert into public.note_comments (note_id, text, author_id, author_name) values
 ('22222222-0000-0000-0000-000000000001','Forged reply','aaaaaaaa-0000-0000-0000-000000000001','Dr A');
do $$ begin
  if (select acknowledged_by from public.notes where id = '22222222-0000-0000-0000-000000000001') <> 'Nurse B'
    then raise exception 'CONFIRMER NOT STAMPED'; end if;
  if (select author_name || '/' || author_id from public.notes where content = 'Forged order')
     <> 'Nurse B/bbbbbbbb-0000-0000-0000-000000000002' then raise exception 'NOTE AUTHOR NOT STAMPED'; end if;
  if (select patient_name from public.notes where content = 'Forged order') <> 'Baby of Priya'
    then raise exception 'PATIENT NAME NOT STAMPED'; end if;
  if (select author_name from public.note_comments where text = 'Forged reply') <> 'Nurse B'
    then raise exception 'REPLY AUTHOR NOT STAMPED'; end if;
  delete from public.notes where id = '22222222-0000-0000-0000-000000000001';
  delete from public.note_comments where id = '33333333-0000-0000-0000-000000000001';
  if (select count(*) from public.notes where id = '22222222-0000-0000-0000-000000000001') <> 1
    then raise exception 'DELETED SOMEONE ELSE''S NOTE'; end if;
  if (select count(*) from public.note_comments where id = '33333333-0000-0000-0000-000000000001') <> 1
    then raise exception 'DELETED SOMEONE ELSE''S REPLY'; end if;
  update public.notes set content = 'My order (corrected)' where content = 'Forged order';
  update public.notes set is_acknowledged = false where id = '22222222-0000-0000-0000-000000000001';
  if (select acknowledged_by from public.notes where id = '22222222-0000-0000-0000-000000000001') is not null
    then raise exception 'UNDO LEFT THE CONFIRMER'; end if;
  raise notice 'notes and replies stamped; confirmer stamped; author edits own; others can''t delete';
end $$;
do $$ begin
  insert into public.wards (id, name, creator_id) values ('22222','Other','bbbbbbbb-0000-0000-0000-000000000002');
  perform public.join_ward('22222');
  insert into public.notes (patient_id, ward_id, content) values ('cccccccc-0000-0000-0000-000000000001','22222','Wrong ward');
  raise exception 'NOTE ON ANOTHER WARD';
exception when insufficient_privilege then raise notice 'a note must be on its patient''s ward'; end $$;

-- The ward owner can remove a note in error.
set request.jwt.claim.sub = 'aaaaaaaa-0000-0000-0000-000000000001';
do $$ begin
  delete from public.notes where content = 'My order (corrected)';
  if exists (select 1 from public.notes where content = 'My order (corrected)') then raise exception 'OWNER CAN''T DELETE'; end if;
  raise notice 'ward owner can delete a note';
end $$;

-- 3. The creator deletes their account; the ward stays with Dr E.
select public.delete_my_account();
set request.jwt.claim.sub = 'eeeeeeee-0000-0000-0000-000000000005';
do $$ begin
  if (select creator_id from public.wards where id = '11111') <> 'eeeeeeee-0000-0000-0000-000000000005'
    then raise exception 'OWNERSHIP NOT PASSED ON'; end if;
  if (select creator_email from public.wards where id = '11111') <> 'e@x.com' then raise exception 'OWNER EMAIL'; end if;
  if (select count(*) from public.patients) <> 1 or (select count(*) from public.notes) <> 1
    then raise exception 'WARD DATA LOST'; end if;
  if (select author_id from public.notes) is not null then raise exception 'AUTHOR LINK KEPT'; end if;
  raise notice 'ward, patient and notes survive the creator''s account; a doctor becomes owner';
end $$;

-- A ward with no other member still goes with its creator.
set request.jwt.claim.sub = 'dddddddd-0000-0000-0000-000000000004';
insert into public.wards (id, name, creator_id) values ('33333','Solo','dddddddd-0000-0000-0000-000000000004');
select public.join_ward('33333');
select public.delete_my_account();
reset role;
do $$ begin
  if exists (select 1 from public.wards where id = '33333') then raise exception 'EMPTY WARD KEPT'; end if;
  raise notice 'a ward with nobody left is removed';
end $$;
