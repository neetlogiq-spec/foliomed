-- Ward board additions: stay details, specialty consults and a watch list
-- that lasts a week after discharge.
--
-- * patients.admission_type (emergency / elective / referred, null = not
--   set) is written with the rest of the patient (toRow).
-- * patients.operated_on (date of surgery, for the post-op day) and
--   patients.expected_discharge_on (planned discharge date, for the
--   "Discharges due" count) are set from the patient page by any ward member.
-- * patient_consults: a referral to another specialty and the opinion they
--   gave. Ward members read; doctors and the ward owner write, only through
--   RPCs that stamp who and when and write a Consult note on the timeline.
--   One open referral per specialty per patient. Rows follow transfer.
-- * patient_follows.until: a follow no longer ends at discharge; it stays
--   for 7 days (until = discharge + 7 days) and comes back to normal on
--   readmission. Transfer still drops followers who aren't in the new ward.

-- ── Stay details ─────────────────────────────────────────────────────
alter table public.patients
  add column if not exists admission_type text,
  add column if not exists operated_on date,
  add column if not exists expected_discharge_on date;

do $$ begin
  alter table public.patients add constraint patients_admission_type_check
    check (admission_type is null or admission_type in ('emergency', 'elective', 'referred'));
exception when duplicate_object then null; end $$;

-- ── Consults ─────────────────────────────────────────────────────────
create table if not exists public.patient_consults (
  id                 uuid primary key default gen_random_uuid(),
  patient_id         uuid not null references public.patients (id) on delete cascade,
  ward_id            text not null references public.wards (id) on delete cascade,
  specialty          text not null check (length(specialty) between 1 and 60),
  reason             text check (reason is null or length(reason) <= 500),
  urgent             boolean not null default false,
  status             text not null default 'requested' check (status in ('requested', 'seen', 'closed')),
  requested_at       timestamptz not null default now(),
  requested_by       uuid references public.profiles (id) on delete set null,
  requested_by_name  text,
  seen_at            timestamptz,
  seen_by            text check (seen_by is null or length(seen_by) <= 80),
  opinion            text check (opinion is null or length(opinion) <= 2000),
  recorded_by_name   text,
  closed_at          timestamptz,
  closed_by_name     text
);
create index if not exists patient_consults_patient_idx on public.patient_consults (patient_id, requested_at);
create index if not exists patient_consults_ward_idx on public.patient_consults (ward_id, status);
create unique index if not exists patient_consults_one_open
  on public.patient_consults (patient_id, lower(specialty)) where status <> 'closed';

alter table public.patient_consults enable row level security;
drop policy if exists patient_consults_read on public.patient_consults;
create policy patient_consults_read on public.patient_consults for select to authenticated
  using (public.is_ward_member(ward_id));
revoke insert, update, delete on public.patient_consults from authenticated, anon;
grant select on public.patient_consults to authenticated;

do $$ begin
  alter publication supabase_realtime add table public.patient_consults;
exception when duplicate_object then null; end $$;

-- The patient's ward after checking the caller is a doctor of that ward
-- (or its owner) and the patient is still admitted.
create or replace function public._consult_ward(p_patient uuid)
returns text
language plpgsql security definer set search_path = public
as $$
declare
  v_ward text;
  v_active boolean;
  v_role text;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  select ward_id, is_active into v_ward, v_active from public.patients where id = p_patient;
  if v_ward is null then raise exception 'no such patient' using errcode = 'P0002'; end if;
  if not public.is_ward_member(v_ward) then
    raise exception 'not a member of this ward' using errcode = '42501';
  end if;
  if not v_active then raise exception 'patient is discharged' using errcode = '22023'; end if;
  select role into v_role from public.profiles where id = auth.uid();
  if v_role is distinct from 'doctor' and not public._is_ward_owner(v_ward) then
    raise exception 'only doctors can record consults' using errcode = '42501';
  end if;
  return v_ward;
end;
$$;
revoke execute on function public._consult_ward(uuid) from public, anon, authenticated;

create or replace function public.request_consult(
  p_patient uuid, p_specialty text, p_reason text default null, p_urgent boolean default false)
returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  v_ward text := public._consult_ward(p_patient);
  v_specialty text := trim(coalesce(p_specialty, ''));
  v_reason text := nullif(trim(coalesce(p_reason, '')), '');
  v_id uuid;
begin
  if v_specialty = '' then raise exception 'choose a specialty' using errcode = '22023'; end if;
  if exists (select 1 from public.patient_consults
              where patient_id = p_patient and lower(specialty) = lower(v_specialty) and status <> 'closed') then
    raise exception '% is already involved — record their opinion or close that referral first', v_specialty
      using errcode = '23505';
  end if;
  insert into public.patient_consults (patient_id, ward_id, specialty, reason, urgent, requested_by, requested_by_name)
  values (p_patient, v_ward, v_specialty, v_reason, coalesce(p_urgent, false), auth.uid(), public._my_name())
  returning id into v_id;
  perform public._patient_event_note(p_patient, v_ward, 'Consult',
    'Referred to ' || v_specialty || case when p_urgent then ' (urgent)' else '' end
      || coalesce(': ' || v_reason, '') || '.');
  return v_id;
end;
$$;
revoke execute on function public.request_consult(uuid, text, text, boolean) from public, anon;
grant execute on function public.request_consult(uuid, text, text, boolean) to authenticated;

-- Records (or updates, after a follow-up visit) the specialty's opinion.
-- Earlier opinions stay on the timeline.
create or replace function public.record_consult_opinion(p_id uuid, p_seen_by text, p_opinion text)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  v_row public.patient_consults;
  v_ward text;
  v_by text := nullif(trim(coalesce(p_seen_by, '')), '');
  v_opinion text := trim(coalesce(p_opinion, ''));
begin
  select * into v_row from public.patient_consults where id = p_id for update;
  if v_row.id is null then raise exception 'no such consult' using errcode = 'P0002'; end if;
  v_ward := public._consult_ward(v_row.patient_id);
  if v_row.status = 'closed' then raise exception 'this referral is closed' using errcode = '22023'; end if;
  if v_opinion = '' then raise exception 'write what they advised' using errcode = '22023'; end if;
  update public.patient_consults
     set status = 'seen', seen_at = now(), seen_by = v_by, opinion = v_opinion,
         recorded_by_name = public._my_name()
   where id = p_id;
  perform public._patient_event_note(v_row.patient_id, v_ward, 'Consult',
    v_row.specialty || ' opinion' || coalesce(' (' || v_by || ')', '') || ': ' || v_opinion);
end;
$$;
revoke execute on function public.record_consult_opinion(uuid, text, text) from public, anon;
grant execute on function public.record_consult_opinion(uuid, text, text) to authenticated;

-- The specialty has signed off, or the referral is no longer needed.
create or replace function public.close_consult(p_id uuid)
returns void
language plpgsql security definer set search_path = public
as $$
declare
  v_row public.patient_consults;
  v_ward text;
begin
  select * into v_row from public.patient_consults where id = p_id for update;
  if v_row.id is null then raise exception 'no such consult' using errcode = 'P0002'; end if;
  v_ward := public._consult_ward(v_row.patient_id);
  if v_row.status = 'closed' then return; end if;
  update public.patient_consults
     set status = 'closed', closed_at = now(), closed_by_name = public._my_name()
   where id = p_id;
  perform public._patient_event_note(v_row.patient_id, v_ward, 'Consult',
    case when v_row.status = 'seen' then v_row.specialty || ' signed off.'
         else 'Referral to ' || v_row.specialty || ' closed before they saw the patient.' end);
end;
$$;
revoke execute on function public.close_consult(uuid) from public, anon;
grant execute on function public.close_consult(uuid) to authenticated;

-- Consults follow the patient on transfer (the full list, as before).
create or replace function public.patients_cascade_ward()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
  if new.ward_id is distinct from old.ward_id then
    update public.bilirubin_readings set ward_id = new.ward_id where patient_id = new.id;
    update public.phototherapy_sessions set ward_id = new.ward_id where patient_id = new.id;
    update public.weights set ward_id = new.ward_id where patient_id = new.id;
    update public.observations set ward_id = new.ward_id where patient_id = new.id;
    update public.patient_contingencies set ward_id = new.ward_id where patient_id = new.id;
    update public.patient_infusions set ward_id = new.ward_id where patient_id = new.id;
    update public.patient_medications set ward_id = new.ward_id where patient_id = new.id;
    update public.patient_medication_events set ward_id = new.ward_id where patient_id = new.id;
    update public.patient_allergies set ward_id = new.ward_id where patient_id = new.id;
    update public.patient_forms set ward_id = new.ward_id where patient_id = new.id;
    update public.lab_results set ward_id = new.ward_id where patient_id = new.id;
    update public.patient_measurements set ward_id = new.ward_id where patient_id = new.id;
    update public.patient_consults set ward_id = new.ward_id where patient_id = new.id;
  end if;
  return new;
end;
$$;
revoke execute on function public.patients_cascade_ward() from public, anon, authenticated;

-- ── Watch list: follows last a week after discharge ──────────────────
alter table public.patient_follows add column if not exists until timestamptz;

create or replace function public.patients_prune_follows()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
  if not new.is_active and old.is_active then
    update public.patient_follows
       set until = coalesce(new.discharged_at, now()) + interval '7 days'
     where patient_id = new.id;
    -- Tidy follows whose week has passed (on any discharge).
    delete from public.patient_follows where until < now();
  elsif new.is_active and not old.is_active then
    update public.patient_follows set until = null where patient_id = new.id;
  end if;
  if new.ward_id is distinct from old.ward_id then
    delete from public.patient_follows f
     where f.patient_id = new.id
       and not exists (select 1 from public.wards w
                        where w.id = new.ward_id and f.user_id = any (w.member_ids));
  end if;
  return new;
end;
$$;
revoke execute on function public.patients_prune_follows() from public, anon, authenticated;

-- The server decides how long a follow lasts: none for admitted patients,
-- a week from discharge for discharged ones.
create or replace function public.stamp_follow_until()
returns trigger
language plpgsql security definer set search_path = public
as $$
declare
  v_active boolean;
  v_discharged timestamptz;
begin
  select is_active, discharged_at into v_active, v_discharged from public.patients where id = new.patient_id;
  new.until := case when coalesce(v_active, true) then null
                    else coalesce(v_discharged, now()) + interval '7 days' end;
  if new.until is not null and new.until < now() then
    raise exception 'discharged more than a week ago' using errcode = '22023';
  end if;
  return new;
end;
$$;
revoke execute on function public.stamp_follow_until() from public, anon, authenticated;

drop trigger if exists patient_follows_until on public.patient_follows;
create trigger patient_follows_until
  before insert or update on public.patient_follows
  for each row execute function public.stamp_follow_until();
