-- Run once in Supabase > SQL Editor
create table public.students(
  phone text primary key check (phone ~ '^01[3-9][0-9]{8}$'),
  name text not null,
  pin text not null default upper(substr(replace(gen_random_uuid()::text,'-',''),1,8)),
  active boolean not null default true,
  results json not null default '{}',
  fails int not null default 0,
  locked_until timestamptz
);
create table public.items(
  id bigint generated always as identity primary key,
  section text not null default 'mt', title text not null,
  subject text, date text, notice text, solve text, result text, suggestion text
);
create table public.settings(id int primary key default 1 check (id=1), logo text);
create table public.admins(user_id uuid primary key references auth.users on delete cascade);

create function public.is_admin() returns boolean language sql security definer set search_path='' as
$$ select exists(select 1 from public.admins where user_id = auth.uid()) $$;

alter table public.students enable row level security;
alter table public.items enable row level security;
alter table public.settings enable row level security;
alter table public.admins enable row level security;
create policy admin_all on public.students for all to authenticated using (public.is_admin()) with check (public.is_admin());
create policy admin_all on public.items for all to authenticated using (public.is_admin()) with check (public.is_admin());
create policy admin_all on public.settings for all to authenticated using (public.is_admin()) with check (public.is_admin());
revoke all on public.students, public.items, public.settings, public.admins from anon, authenticated;
grant select, insert, update, delete on public.students, public.items, public.settings to authenticated;

create function public.get_logo() returns text language sql security definer set search_path='' as
$$ select logo from public.settings where id=1 $$;

-- student login: 5 wrong PINs lock that number for 15 minutes
create function public.portal(p_phone text, p_pin text) returns json
language plpgsql security definer set search_path='' as $$
declare s public.students;
begin
  select * into s from public.students where phone=p_phone and active for update;
  if not found then return null; end if;
  if s.locked_until > now() then return json_build_object('locked',true); end if;
  if s.pin <> upper(p_pin) then
    update public.students set fails = case when fails>=4 then 0 else fails+1 end,
      locked_until = case when fails>=4 then now() + interval '15 minutes' end where phone=p_phone;
    return null;
  end if;
  update public.students set fails=0, locked_until=null where phone=p_phone;
  return json_build_object('name',s.name,'results',s.results,
    'items',(select coalesce(json_agg(i order by i.id desc),'[]') from public.items i));
end $$;
grant execute on function public.portal(text,text), public.get_logo(), public.is_admin() to anon, authenticated;

-- AFTER creating your admin user in Authentication > Users, run this with your email:
-- insert into public.admins select id from auth.users where email = 'you@example.com';
