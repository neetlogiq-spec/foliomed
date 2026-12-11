-- Ward board additions: stay details, consults (who writes, who reads,
-- timeline, transfer) and the week-long watch list after discharge.
\set ON_ERROR_STOP 1
grant all on all tables in schema public to authenticated;
insert into auth.users (id, email, raw_user_meta_data) values
 ('aaaaaaaa-0000-0000-0000-000000000001','a@x.com','{"name":"Dr A"}'),
 ('bbbbbbbb-0000-0000-0000-000000000002','b@x.com','{"name":"Nurse B","role":"nurse"}'),
 ('cccccccc-0000-0000-0000-00000000000c','c@x.com','{"name":"Dr C"}'),
 ('dddddddd-0000-0000-0000-000000000004','d@x.com','{"name":"Outsider D"}');
-- Supabase's default grants, then what the migration takes away again.
revoke insert, update, delete on public.patient_consults from authenticated;

set role authenticated; set request.jwt.claim.sub = 'aaaaaaaa-0000-0000-0000-000000000001';
insert into public.wards (id, name, creator_id) values
 ('11111','Paeds','aaaaaaaa-0000-0000-0000-000000000001'),
 ('22222','PICU','aaaaaaaa-0000-0000-0000-000000000001');
select public.join_ward('11111'); select public.join_ward('22222');
insert into public.patients (id, name, ward_id) values
 ('cccccccc-0000-0000-0000-000000000001','One','11111'),
 ('cccccccc-0000-0000-0000-000000000002','Two','11111'),
 ('cccccccc-0000-0000-0000-000000000003','Three','11111');
set request.jwt.claim.sub = 'bbbbbbbb-0000-0000-0000-000000000002'; select public.join_ward('11111');
set request.jwt.claim.sub = 'cccccccc-0000-0000-0000-00000000000c'; select public.join_ward('11111');

-- 1. Stay details: any member sets them; admission type is a fixed list.
set request.jwt.claim.sub = 'bbbbbbbb-0000-0000-0000-000000000002';
update public.patients set admission_type = 'elective', operated_on = current_date - 2,
  expected_discharge_on = current_date where name = 'One';
do $$ begin
  if (select admission_type || '/' || (current_date - operated_on) from public.patients where name = 'One') <> 'elective/2'
    then raise exception 'STAY DETAILS NOT SAVED'; end if;
  update public.patients set admission_type = 'walk-in' where name = 'One';
  raise exception 'ODD ADMISSION TYPE ACCEPTED';
exception when check_violation then raise notice 'stay details saved; admission type limited'; end $$;

-- 2. Consults: doctors refer and record; nurses read.
do $$ begin
  perform public.request_consult('cccccccc-0000-0000-0000-000000000001', 'Cardiology', 'Murmur');
  raise exception 'NURSE REFERRED';
exception when insufficient_privilege then raise notice 'nurses cannot refer'; end $$;
do $$ begin
  insert into public.patient_consults (patient_id, ward_id, specialty)
  values ('cccccccc-0000-0000-0000-000000000001', '11111', 'Cardiology');
  raise exception 'DIRECT INSERT';
exception when insufficient_privilege then raise notice 'no direct writes'; end $$;

set request.jwt.claim.sub = 'cccccccc-0000-0000-0000-00000000000c';
select public.request_consult('cccccccc-0000-0000-0000-000000000001', ' Cardiology ', ' Murmur, ? VSD ', true);
do $$ begin
  if (select specialty || '/' || status || '/' || requested_by_name || '/' || urgent from public.patient_consults)
     <> 'Cardiology/requested/Dr C/true' then
    raise exception 'CONSULT NOT STAMPED: %', (select row_to_json(c) from public.patient_consults c); end if;
  if not exists (select 1 from public.notes where category = 'Consult'
                 and content = 'Referred to Cardiology (urgent): Murmur, ? VSD.')
    then raise exception 'NO REFERRAL NOTE: %', (select string_agg(content, ' | ') from public.notes); end if;
  perform public.request_consult('cccccccc-0000-0000-0000-000000000001', 'cardiology');
  raise exception 'TWO OPEN REFERRALS';
exception when unique_violation then raise notice 'doctor refers; one open referral per specialty'; end $$;

do $$ begin
  perform public.record_consult_opinion((select id from public.patient_consults), 'Dr Iyer', '  ');
  raise exception 'EMPTY OPINION';
exception when invalid_parameter_value then raise notice 'an opinion needs words'; end $$;
select public.record_consult_opinion((select id from public.patient_consults), 'Dr Iyer', 'Small VSD. Echo in 6 weeks.');
do $$ begin
  if (select status || '/' || seen_by || '/' || recorded_by_name from public.patient_consults) <> 'seen/Dr Iyer/Dr C'
    or (select seen_at from public.patient_consults) is null then raise exception 'OPINION NOT SAVED'; end if;
  if not exists (select 1 from public.notes where content = 'Cardiology opinion (Dr Iyer): Small VSD. Echo in 6 weeks.')
    then raise exception 'NO OPINION NOTE'; end if;
  raise notice 'opinion recorded and on the timeline';
end $$;

-- The ward owner may write too; nurses still read everything.
set request.jwt.claim.sub = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.request_consult('cccccccc-0000-0000-0000-000000000001', 'Surgery');
set request.jwt.claim.sub = 'bbbbbbbb-0000-0000-0000-000000000002';
do $$ begin
  if (select count(*) from public.patient_consults) <> 2 then raise exception 'NURSE CANNOT READ'; end if;
  perform public.record_consult_opinion((select id from public.patient_consults where specialty = 'Surgery'), '', 'x');
  raise exception 'NURSE RECORDED';
exception when insufficient_privilege then raise notice 'owner refers; nurses read only'; end $$;

-- Outsiders see nothing and can't refer.
set request.jwt.claim.sub = 'dddddddd-0000-0000-0000-000000000004';
do $$ begin
  if (select count(*) from public.patient_consults) <> 0 then raise exception 'OUTSIDER READS CONSULTS'; end if;
  perform public.request_consult('cccccccc-0000-0000-0000-000000000001', 'Neurology');
  raise exception 'OUTSIDER REFERRED';
exception when insufficient_privilege then raise notice 'outsiders see and write nothing'; end $$;

-- Close: signed off / never seen; closed ones can't take opinions; a new
-- referral to the same specialty is allowed afterwards.
set request.jwt.claim.sub = 'cccccccc-0000-0000-0000-00000000000c';
select public.close_consult((select id from public.patient_consults where specialty = 'Cardiology'));
select public.close_consult((select id from public.patient_consults where specialty = 'Surgery'));
do $$ begin
  if (select count(*) from public.patient_consults where status = 'closed' and closed_by_name = 'Dr C') <> 2
    then raise exception 'NOT CLOSED'; end if;
  if not exists (select 1 from public.notes where content = 'Cardiology signed off.')
     or not exists (select 1 from public.notes where content = 'Referral to Surgery closed before they saw the patient.')
    then raise exception 'NO CLOSE NOTES'; end if;
  perform public.request_consult('cccccccc-0000-0000-0000-000000000001', 'Cardiology', 'Review before discharge');
  perform public.record_consult_opinion((select id from public.patient_consults where specialty = 'Surgery'), '', 'late');
  raise exception 'OPINION ON CLOSED';
exception when invalid_parameter_value then raise notice 'closing works; closed referrals stay closed'; end $$;

-- Transfer: consults move with the patient (B isn't in PICU, so loses them).
set request.jwt.claim.sub = 'aaaaaaaa-0000-0000-0000-000000000001';
select public.transfer_patient('cccccccc-0000-0000-0000-000000000001', '22222', '');
set request.jwt.claim.sub = 'bbbbbbbb-0000-0000-0000-000000000002';
do $$ begin
  if (select count(*) from public.patient_consults) <> 0 then raise exception 'CONSULTS LEFT BEHIND'; end if;
  raise notice 'consults follow transfer';
end $$;
reset role;
do $$ begin
  if exists (select 1 from public.patient_consults where ward_id <> '22222') then raise exception 'WARD NOT MOVED'; end if;
end $$;

-- Discharged patients take no new consults.
set role authenticated; set request.jwt.claim.sub = 'cccccccc-0000-0000-0000-00000000000c';
select public.discharge_patient('cccccccc-0000-0000-0000-000000000003', '');
do $$ begin
  perform public.request_consult('cccccccc-0000-0000-0000-000000000003', 'ENT');
  raise exception 'CONSULT ON DISCHARGED';
exception when invalid_parameter_value then raise notice 'no consults after discharge'; end $$;

-- 3. Watch list: a follow lasts a week after discharge, then goes.
set request.jwt.claim.sub = 'bbbbbbbb-0000-0000-0000-000000000002';
insert into public.patient_follows (user_id, patient_id, until)
values ('bbbbbbbb-0000-0000-0000-000000000002', 'cccccccc-0000-0000-0000-000000000002', now() + interval '1 year');
do $$ begin
  if (select until from public.patient_follows where patient_id = 'cccccccc-0000-0000-0000-000000000002') is not null
    then raise exception 'CLIENT SET THE WEEK'; end if;
  raise notice 'admitted patients are followed without an end date';
end $$;
select public.discharge_patient('cccccccc-0000-0000-0000-000000000002', '');
do $$ begin
  if (select until from public.patient_follows where patient_id = 'cccccccc-0000-0000-0000-000000000002')
     not between now() + interval '7 days' - interval '1 minute' and now() + interval '7 days'
    then raise exception 'NO WEEK AFTER DISCHARGE'; end if;
  raise notice 'discharge starts the week';
end $$;
-- Starring a patient discharged this week also lasts until the week ends.
insert into public.patient_follows (user_id, patient_id)
values ('bbbbbbbb-0000-0000-0000-000000000002', 'cccccccc-0000-0000-0000-000000000003');
do $$ begin
  if (select until from public.patient_follows where patient_id = 'cccccccc-0000-0000-0000-000000000003') is null
    then raise exception 'NO END FOR A DISCHARGED FOLLOW'; end if;
  raise notice 'following after discharge ends with the week';
end $$;
-- Readmission makes it an ordinary follow again.
select public.readmit_patient('cccccccc-0000-0000-0000-000000000002');
do $$ begin
  if (select until from public.patient_follows where patient_id = 'cccccccc-0000-0000-0000-000000000002') is not null
    then raise exception 'READMIT KEPT THE END'; end if;
  raise notice 'readmission clears the end date';
end $$;

-- After the week: no new follow, and old ones are tidied on the next discharge.
reset role;
update public.patients set discharged_at = now() - interval '8 days' where id = 'cccccccc-0000-0000-0000-000000000003';
alter table public.patient_follows disable trigger patient_follows_until;
update public.patient_follows set until = now() - interval '1 day' where patient_id = 'cccccccc-0000-0000-0000-000000000003';
alter table public.patient_follows enable trigger patient_follows_until;
set role authenticated; set request.jwt.claim.sub = 'aaaaaaaa-0000-0000-0000-000000000001';
do $$ begin
  insert into public.patient_follows (user_id, patient_id)
  values ('aaaaaaaa-0000-0000-0000-000000000001', 'cccccccc-0000-0000-0000-000000000003');
  raise exception 'FOLLOWED AFTER THE WEEK';
exception when invalid_parameter_value then raise notice 'no follows more than a week after discharge'; end $$;
select public.discharge_patient('cccccccc-0000-0000-0000-000000000002', '');
reset role;
do $$ begin
  if exists (select 1 from public.patient_follows where patient_id = 'cccccccc-0000-0000-0000-000000000003')
    then raise exception 'EXPIRED FOLLOW KEPT'; end if;
  if not exists (select 1 from public.patient_follows where patient_id = 'cccccccc-0000-0000-0000-000000000002')
    then raise exception 'CURRENT FOLLOW LOST'; end if;
  raise notice 'expired follows are tidied';
end $$;
