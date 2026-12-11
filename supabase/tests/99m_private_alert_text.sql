-- Push alerts carry no patient names and no note text.
\set ON_ERROR_STOP 1
grant all on all tables in schema public to authenticated;
insert into auth.users (id, email, raw_user_meta_data) values
 ('aaaaaaaa-0000-0000-0000-000000000001','a@x.com','{"name":"Dr A"}'),
 ('bbbbbbbb-0000-0000-0000-000000000002','b@x.com','{"name":"Nurse B"}');
set role authenticated; set request.jwt.claim.sub = 'aaaaaaaa-0000-0000-0000-000000000001';
insert into public.wards (id, name, creator_id) values ('11111','NICU','aaaaaaaa-0000-0000-0000-000000000001');
select public.join_ward('11111');
set request.jwt.claim.sub = 'bbbbbbbb-0000-0000-0000-000000000002';
select public.join_ward('11111');
set request.jwt.claim.sub = 'aaaaaaaa-0000-0000-0000-000000000001';
reset role;
insert into public.patients (id, ward_id, name, bed_number) values
 ('cccccccc-0000-0000-0000-000000000001','11111','Baby Anaya','4'),
 ('cccccccc-0000-0000-0000-000000000002','11111','Baby Riya','');
set role authenticated; set request.jwt.claim.sub = 'aaaaaaaa-0000-0000-0000-000000000001';
insert into public.notes (patient_id, ward_id, content, priority) values
 ('cccccccc-0000-0000-0000-000000000001','11111','Sats dropping to 85, start CPAP','Urgent'),
 ('cccccccc-0000-0000-0000-000000000002','11111','Feeds tolerated','Routine');
insert into public.ward_jobs (patient_id, ward_id, title, assigned_to) values
 ('cccccccc-0000-0000-0000-000000000001','11111','Repeat gas','bbbbbbbb-0000-0000-0000-000000000002');
insert into public.patient_reminders (patient_id, ward_id, patient_name, title, due_at, kind) values
 ('cccccccc-0000-0000-0000-000000000001','11111','Baby Anaya','Send TSH', now() - interval '1 minute', 'newborn_send');
reset role;
select public.enqueue_due_reminders();
do $$
declare r record; n int := 0;
begin
  for r in select title, body, channel from public.push_outbox order by id loop
    raise notice '% | %', r.title, r.body;
    if r.title || r.body ~ '(Anaya|Riya|CPAP|Sats|tolerated)' then
      raise exception 'PATIENT DETAIL IN ALERT: % | %', r.title, r.body;
    end if;
    n := n + 1;
  end loop;
  if n <> 4 then raise exception 'EXPECTED 4 ALERTS, GOT %', n; end if;
  if not exists (select 1 from public.push_outbox where title = 'Urgent note · Bed 4'
                   and body = 'From Dr A on NICU. Open FolioMed to read it.') then
    raise exception 'NOTE ALERT TEXT WRONG';
  end if;
  if not exists (select 1 from public.push_outbox where title = 'New note · A patient') then
    raise exception 'NO-BED ALERT TEXT WRONG';
  end if;
end $$;
