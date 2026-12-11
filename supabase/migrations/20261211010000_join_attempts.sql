-- Limit wrong ward codes.
--
-- Ward codes are 5 digits, so without a limit someone could try them all
-- through join_ward(). Each wrong code is now recorded, and after 10 wrong
-- codes in 15 minutes join_ward() refuses until the oldest of them ages out.
-- A right code is not counted, and the creator of a new ward can always join it.

create table if not exists public.ward_join_attempts (
  id       bigint generated always as identity primary key,
  user_id  uuid not null references public.profiles (id) on delete cascade,
  at       timestamptz not null default now()
);
create index if not exists ward_join_attempts_user_at_idx
  on public.ward_join_attempts (user_id, at desc);

-- Only join_ward() reads or writes it.
alter table public.ward_join_attempts enable row level security;
revoke all on public.ward_join_attempts from public, anon, authenticated;

create or replace function public.join_ward(p_ward_id text)
returns boolean
language plpgsql security definer set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  if (select count(*) from public.ward_join_attempts
       where user_id = auth.uid() and at > now() - interval '15 minutes') >= 10
     -- Setting up a ward joins it straight away, so its creator is never held back.
     and not exists (select 1 from public.wards
                      where id = p_ward_id and creator_id = auth.uid()) then
    raise exception 'too many wrong ward codes. Wait 15 minutes and try again'
      using errcode = 'P0001';
  end if;
  if not exists (select 1 from public.wards where id = p_ward_id) then
    insert into public.ward_join_attempts (user_id) values (auth.uid());
    delete from public.ward_join_attempts where at < now() - interval '1 day';
    return false;
  end if;
  update public.wards
     set member_ids = array_append(array_remove(member_ids, auth.uid()), auth.uid())
   where id = p_ward_id;
  update public.profiles
     set ward_ids = array_append(array_remove(ward_ids, p_ward_id), p_ward_id),
         ward_id  = case when ward_id = '' then p_ward_id else ward_id end
   where id = auth.uid();
  return true;
end;
$$;
