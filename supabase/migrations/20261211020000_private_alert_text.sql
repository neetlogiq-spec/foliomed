-- Keep patient names and note text out of push alerts.
--
-- Alerts show on phones that may be unlocked and in other people's view, so
-- they now name only the bed (or "A patient"), the ward and who sent it. The
-- note, job or reminder itself is one tap away in the app.

-- "Bed 4" when the patient has a bed number, otherwise "A patient".
create or replace function public._alert_place(p_patient_id uuid)
returns text
language sql stable security definer set search_path = public
as $$
  select coalesce(
    (select 'Bed ' || nullif(trim(bed_number), '') from public.patients
      where id = p_patient_id),
    'A patient');
$$;
revoke execute on function public._alert_place(uuid) from public, anon, authenticated;

create or replace function public._alert_ward(p_ward_id text)
returns text
language sql stable security definer set search_path = public
as $$
  select coalesce(nullif((select name from public.wards where id = p_ward_id), ''), 'your ward');
$$;
revoke execute on function public._alert_ward(text) from public, anon, authenticated;

create or replace function public.enqueue_note_push()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
  if new.is_acknowledged then return new; end if;
  insert into public.push_outbox (ward_id, exclude_user, title, body, data,
                                  high_priority, channel)
  values (
    new.ward_id, new.author_id,
    case when new.priority = 'Urgent' then 'Urgent note · ' else 'New note · ' end ||
      case when new.patient_id is null then public._alert_ward(new.ward_id)
           else public._alert_place(new.patient_id) end,
    coalesce('From ' || nullif(new.author_name, '') || ' on ', 'On ') ||
      public._alert_ward(new.ward_id) || '. Open FolioMed to read it.',
    jsonb_build_object('type', 'note', 'note_id', new.id::text,
                       'patient_id', coalesce(new.patient_id::text, '')),
    new.priority = 'Urgent', 'ward_notes');
  perform public._kick_push_dispatch();
  return new;
end;
$$;

create or replace function public.enqueue_due_reminders()
returns integer
language plpgsql security definer set search_path = public
as $$
declare
  r record;
  v_alert timestamptz;
  v_count integer := 0;
begin
  for r in
    select * from public.patient_reminders
     where done_at is null
       and greatest(due_at, coalesce(snoozed_until, due_at)) <= now()
       and (pushed_for is null
            or pushed_for < greatest(due_at, coalesce(snoozed_until, due_at)))
     for update skip locked
  loop
    v_alert := greatest(r.due_at, coalesce(r.snoozed_until, r.due_at));
    insert into public.push_outbox (ward_id, title, body, data, high_priority, channel)
    values (
      r.ward_id, r.title,
      public._alert_place(r.patient_id) || ' — ' ||
        case r.kind
          when 'newborn_prep' then 'get ready: CBC, TSH, blood grouping, TSB, RFT and OAE.'
          when 'newborn_send' then 'have the investigations been sent?'
          when 'newborn_results' then 'are the investigation results back?'
          else 'has this been done?'
        end,
      jsonb_build_object('type', 'reminder', 'reminder_id', r.id::text,
                         'patient_id', r.patient_id::text),
      true, 'patient_reminders');
    update public.patient_reminders set pushed_for = v_alert where id = r.id;
    v_count := v_count + 1;
  end loop;
  if v_count > 0 then perform public._kick_push_dispatch(); end if;
  return v_count;
end;
$$;

create or replace function public.enqueue_job_push()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
  if new.assigned_to is null or new.done_at is not null
     or new.assigned_to = auth.uid()
     or (tg_op = 'UPDATE' and new.assigned_to is not distinct from old.assigned_to) then
    return new;
  end if;
  insert into public.push_outbox (ward_id, only_user, title, body, data,
                                  high_priority, channel)
  values (
    new.ward_id, new.assigned_to,
    case when new.urgent then 'Urgent job · ' else 'New job · ' end ||
      public._alert_place(new.patient_id),
    coalesce(nullif(new.created_by_name, '') || ': ', '') || left(new.title, 160),
    jsonb_build_object('type', 'job', 'job_id', new.id::text,
                       'patient_id', new.patient_id::text),
    new.urgent, 'ward_notes');
  perform public._kick_push_dispatch();
  return new;
end;
$$;
