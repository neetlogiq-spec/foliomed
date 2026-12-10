-- Access hardening.
--
-- Closes four gaps found in review (2026-12-10):
--
-- 1. Ward membership. A signed-in user could edit their own profile's
--    ward_ids (or pass ward_id in sign-up metadata) and so become a member
--    of any ward, and every signed-in user could read everyone's profile,
--    ward codes, email and push tokens included.
--    * Membership, email, push tokens and the role flag are no longer
--      editable through the API; join_ward() / leave_ward() and the other
--      database functions still change them.
--    * handle_new_user() ignores ward_id in sign-up metadata.
--    * Profiles are readable by yourself, people who share a ward with you
--      and admins only. Profiles can't be deleted directly
--      (delete_my_account() does that).
--
-- 2. Notes. Any ward member could rewrite or delete anyone's note, or post
--    a note under someone else's name.
--    * New notes and replies are stamped with the signed-in author; a note
--      must belong to its patient's ward and carries the patient's name.
--    * Only the author can change a note's text, category or priority;
--      confirming stamps who confirmed and when; nothing else can change.
--    * A note or reply can be deleted by its author, the ward owner or an
--      admin. Replies can't be edited.
--
-- 3. Ward owner leaving. Deleting the account of the person who created a
--    ward cascaded to the ward and every patient and note in it. Ownership
--    now passes to another member (doctors first, then longest-standing);
--    a ward with no other member is still removed.
--
-- 4. Activity feed. recent_activity summaries carried patient names and
--    were readable by every signed-in user. The feed is now admin-only,
--    the app no longer writes names into it, and existing patient
--    summaries are replaced with a generic line.
--
-- Changes made by database functions (SECURITY DEFINER, so current_user is
-- the function owner) are trusted, the same way guard_profile_role() trusts
-- the SQL editor; the guards below only apply to calls made through the API
-- as the anon / authenticated roles.

-- ─────────────────────────────────────────────────────────── helpers

-- Invoker function: inside a SECURITY DEFINER function current_user is the
-- function's owner, so this is false for changes made by database functions.
create or replace function public.is_api_caller()
returns boolean
language sql stable set search_path = public
as $$ select current_user in ('authenticated', 'anon') $$;

-- Does the signed-in user share at least one of these wards?
create or replace function public.shares_ward(p_wards text[])
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (select 1 from unnest(coalesce(p_wards, '{}')) w
                  where public.is_ward_member(w));
$$;
revoke execute on function public.shares_ward(text[]) from public, anon;
grant execute on function public.shares_ward(text[]) to authenticated;

-- ─────────────────────────────────────────────── 1. ward membership

create or replace function public.handle_new_user()
returns trigger
language plpgsql security definer set search_path = public
as $$
declare
  meta     jsonb := coalesce(new.raw_user_meta_data, '{}');
  v_role   text  := coalesce(meta ->> 'role', 'doctor');
  v_name   text  := coalesce(
                      nullif(meta ->> 'name', ''),
                      nullif(meta ->> 'full_name', ''),
                      split_part(coalesce(new.email, 'User'), '@', 1));
begin
  if v_role not in ('doctor', 'nurse') then
    v_role := 'doctor';
  end if;
  -- Sign-up metadata is written by the client, so it never grants a ward:
  -- wards are joined with join_ward().
  insert into public.profiles (id, name, email, role, ward_id, ward_ids, avatar_url)
  values (
    new.id, v_name, coalesce(new.email, ''), v_role, '', '{}'::text[],
    coalesce(meta ->> 'avatar_url', meta ->> 'picture')
  )
  on conflict (id) do nothing;
  perform public.bump_metric('user', 'New account');
  return new;
end;
$$;

create or replace function public.guard_profile_self_edit()
returns trigger
language plpgsql set search_path = public
as $$
begin
  if not public.is_api_caller() then
    return new;
  end if;
  if new.id is distinct from old.id
     or new.ward_ids is distinct from old.ward_ids
     or new.ward_id is distinct from old.ward_id
     or new.email is distinct from old.email
     or new.push_tokens is distinct from old.push_tokens
     or new.role_confirmed is distinct from old.role_confirmed
     or new.created_at is distinct from old.created_at then
    raise exception 'Only your name, photo and specialty can be changed here'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

drop trigger if exists profiles_guard_self_edit on public.profiles;
create trigger profiles_guard_self_edit
  before update on public.profiles
  for each row execute function public.guard_profile_self_edit();

drop policy if exists profiles_select on public.profiles;
create policy profiles_select on public.profiles
  for select to authenticated
  using (id = auth.uid() or public.is_admin() or public.shares_ward(ward_ids));

-- delete_my_account() deletes the auth user, which cascades here.
drop policy if exists profiles_delete_own on public.profiles;

-- ───────────────────────────────────────────────────────── 2. notes

create or replace function public.stamp_note_insert()
returns trigger
language plpgsql set search_path = public
as $$
declare
  v_name text;
  v_role text;
begin
  if not public.is_api_caller() then
    return new;
  end if;
  if auth.uid() is null then
    raise exception 'not signed in' using errcode = '42501';
  end if;
  select name, role into v_name, v_role from public.profiles where id = auth.uid();
  new.author_id   := auth.uid();
  new.author_name := coalesce(v_name, '');
  new.author_role := coalesce(v_role, '');
  new.created_at  := now();
  if tg_table_name = 'notes' then
    if new.ward_id is distinct from public.patient_ward(new.patient_id) then
      raise exception 'note must be on the patient''s ward' using errcode = '42501';
    end if;
    select name into new.patient_name from public.patients where id = new.patient_id;
    new.patient_name := coalesce(new.patient_name, '');
    if new.is_acknowledged then
      new.acknowledged_by := coalesce(v_name, '');
      new.acknowledged_at := now();
    else
      new.acknowledged_by := null;
      new.acknowledged_at := null;
    end if;
  end if;
  return new;
end;
$$;

create or replace function public.guard_note_update()
returns trigger
language plpgsql set search_path = public
as $$
begin
  if not public.is_api_caller() then
    return new;
  end if;
  if new.id          is distinct from old.id
     or new.patient_id   is distinct from old.patient_id
     or new.patient_name is distinct from old.patient_name
     or new.ward_id      is distinct from old.ward_id
     or new.author_id    is distinct from old.author_id
     or new.author_name  is distinct from old.author_name
     or new.author_role  is distinct from old.author_role
     or new.created_at   is distinct from old.created_at then
    raise exception 'This part of a note can''t be changed' using errcode = '42501';
  end if;
  if (new.content  is distinct from old.content
      or new.category is distinct from old.category
      or new.priority is distinct from old.priority)
     and old.author_id is distinct from auth.uid() then
    raise exception 'Only the author can edit a note' using errcode = '42501';
  end if;
  if new.is_acknowledged then
    if not old.is_acknowledged
       or new.acknowledged_by is distinct from old.acknowledged_by
       or new.acknowledged_at is distinct from old.acknowledged_at then
      new.acknowledged_by := coalesce((select name from public.profiles where id = auth.uid()), '');
      new.acknowledged_at := now();
    end if;
  else
    new.acknowledged_by := null;
    new.acknowledged_at := null;
  end if;
  return new;
end;
$$;

drop trigger if exists notes_stamp_author on public.notes;
create trigger notes_stamp_author
  before insert on public.notes
  for each row execute function public.stamp_note_insert();

drop trigger if exists notes_guard_update on public.notes;
create trigger notes_guard_update
  before update on public.notes
  for each row execute function public.guard_note_update();

drop trigger if exists note_comments_stamp_author on public.note_comments;
create trigger note_comments_stamp_author
  before insert on public.note_comments
  for each row execute function public.stamp_note_insert();

revoke execute on function public.stamp_note_insert() from public, anon, authenticated;
revoke execute on function public.guard_note_update() from public, anon, authenticated;

drop policy if exists notes_all on public.notes;
drop policy if exists notes_select on public.notes;
drop policy if exists notes_insert on public.notes;
drop policy if exists notes_update on public.notes;
drop policy if exists notes_delete on public.notes;
create policy notes_select on public.notes
  for select to authenticated using (public.is_ward_member(ward_id));
create policy notes_insert on public.notes
  for insert to authenticated with check (public.is_ward_member(ward_id));
create policy notes_update on public.notes
  for update to authenticated
  using (public.is_ward_member(ward_id))
  with check (public.is_ward_member(ward_id));
create policy notes_delete on public.notes
  for delete to authenticated
  using (public.is_ward_member(ward_id)
         and (author_id = auth.uid() or public.is_ward_owner(ward_id) or public.is_admin()));

drop policy if exists note_comments_all on public.note_comments;
drop policy if exists note_comments_select on public.note_comments;
drop policy if exists note_comments_insert on public.note_comments;
drop policy if exists note_comments_delete on public.note_comments;
create policy note_comments_select on public.note_comments
  for select to authenticated using (public.is_ward_member(public.note_ward(note_id)));
create policy note_comments_insert on public.note_comments
  for insert to authenticated with check (public.is_ward_member(public.note_ward(note_id)));
create policy note_comments_delete on public.note_comments
  for delete to authenticated
  using (public.is_ward_member(public.note_ward(note_id))
         and (author_id = auth.uid()
              or public.is_ward_owner(public.note_ward(note_id))
              or public.is_admin()));

-- ──────────────────────────────────────── 3. ward owner leaving

create or replace function public.handle_profile_deleted()
returns trigger
language plpgsql security definer set search_path = public
as $$
declare
  w     record;
  v_new uuid;
begin
  -- Hand each ward this person created to another member, so deleting one
  -- account doesn't cascade to the whole ward. A ward nobody else is in is
  -- left to cascade as before.
  for w in select id from public.wards where creator_id = old.id loop
    select p.id into v_new
      from public.profiles p
     where p.id <> old.id
       and w.id = any (p.ward_ids)
     order by (p.role = 'doctor') desc, p.created_at, p.id
     limit 1;
    if v_new is not null then
      update public.wards
         set creator_id    = v_new,
             creator_email = coalesce((select email from public.profiles where id = v_new), '')
       where id = w.id;
    end if;
  end loop;

  update public.wards
     set member_ids = array_remove(member_ids, old.id)
   where old.id = any (member_ids);
  return old;
end;
$$;

-- ─────────────────────────────────────────────── 4. activity feed

drop policy if exists recent_activity_read on public.recent_activity;
create policy recent_activity_read on public.recent_activity
  for select to authenticated using (public.is_admin());

update public.recent_activity
   set summary = 'A patient was admitted'
 where type = 'patient' and summary <> 'A patient was admitted';
