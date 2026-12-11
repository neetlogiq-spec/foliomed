-- Wrong ward codes are limited: 10 in 15 minutes, then join_ward refuses.
\set ON_ERROR_STOP 1
grant all on all tables in schema public to authenticated;
insert into auth.users (id, email, raw_user_meta_data) values
 ('aaaaaaaa-0000-0000-0000-000000000001','a@x.com','{"name":"Dr A"}'),
 ('dddddddd-0000-0000-0000-000000000004','d@x.com','{"name":"Guesser D"}');
set role authenticated; set request.jwt.claim.sub = 'aaaaaaaa-0000-0000-0000-000000000001';
insert into public.wards (id, name, creator_id) values ('11111','NICU','aaaaaaaa-0000-0000-0000-000000000001');
select public.join_ward('11111');

set request.jwt.claim.sub = 'dddddddd-0000-0000-0000-000000000004';
do $$ begin
  if (select count(*) from public.ward_join_attempts) <> 0 then raise exception 'ATTEMPTS READABLE'; end if;
  for i in 1..10 loop
    if public.join_ward(lpad(i::text, 5, '9')) then raise exception 'WRONG CODE ACCEPTED'; end if;
  end loop;
  raise notice 'ten wrong codes return false';
end $$;
do $$ begin perform public.join_ward('11111');
  raise exception 'ELEVENTH TRY ALLOWED';
exception when raise_exception then
  if sqlerrm not like 'too many wrong ward codes%' then raise; end if;
  raise notice 'after ten wrong codes, even a right one waits';
end $$;
do $$ begin
  insert into public.wards (id, name, creator_id) values ('22222','PICU','dddddddd-0000-0000-0000-000000000004');
  if not public.join_ward('22222') then raise exception 'CREATOR HELD BACK'; end if;
  raise notice 'a new ward''s creator can still join it';
end $$;
reset role;
update public.ward_join_attempts set at = now() - interval '16 minutes';
set role authenticated; set request.jwt.claim.sub = 'dddddddd-0000-0000-0000-000000000004';
do $$ begin
  if not public.join_ward('11111') then raise exception 'RIGHT CODE REFUSED AFTER WAIT'; end if;
  raise notice 'after 15 minutes a right code works again';
end $$;
