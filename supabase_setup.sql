-- ديوان العشيرة: انسخ هذا الملف كله والصقه في Supabase > SQL Editor ثم اضغط Run

create table settings(k text primary key, v text);
insert into settings values ('elig_age','18'),('clan_name','ديوان العشيرة');

create table houses(id bigint generated always as identity primary key, name text not null, head text, phone text, notes text);
create table members(id bigint generated always as identity primary key,
  house_id bigint references houses on delete cascade, name text not null,
  father_id bigint references members on delete set null, birth_year int, gender text, phone text);
create table fund(id bigint generated always as identity primary key,
  member_id bigint references members on delete set null, kind text, amount numeric, date text, note text);
create table events(id bigint generated always as identity primary key, title text, kind text, date text, details text);
create table loans(id bigint generated always as identity primary key,
  member_id bigint references members on delete set null, amount numeric, date text, note text);
create table repayments(id bigint generated always as identity primary key,
  loan_id bigint references loans on delete cascade, amount numeric, date text);
create table profiles(user_id uuid primary key references auth.users on delete cascade,
  username text unique, role text check (role in ('admin','house')),
  house_id bigint references houses on delete set null);
create table app_version(id int primary key, version_code int, url text, notes text);
insert into app_version values (1, 0, '', '');

create function is_admin() returns boolean language sql security definer stable set search_path = public as
$$ select exists(select 1 from profiles where user_id = auth.uid() and role = 'admin') $$;
create function is_member() returns boolean language sql security definer stable set search_path = public as
$$ select exists(select 1 from profiles where user_id = auth.uid()) $$;

-- أول حساب يطلب الإدارة يصير الأدمن، وبعدها تنقفل
create function claim_admin() returns boolean language plpgsql security definer set search_path = public as $$
begin
  if exists(select 1 from profiles where role = 'admin') then return false; end if;
  insert into profiles(user_id, username, role)
  values (auth.uid(), split_part((select email from auth.users where id = auth.uid()), '@', 1), 'admin');
  return true;
end $$;

do $$ declare t text; begin
  foreach t in array array['settings','houses','members','fund','events','loans','repayments'] loop
    execute format('alter table %I enable row level security', t);
    execute format('create policy read_%s on %I for select to authenticated using (is_member())', t, t);
    execute format('create policy write_%s on %I for all to authenticated using (is_admin()) with check (is_admin())', t, t);
  end loop;
end $$;

alter table profiles enable row level security;
create policy read_profiles on profiles for select to authenticated using (user_id = auth.uid() or is_admin());
create policy write_profiles on profiles for all to authenticated using (is_admin()) with check (is_admin());

alter table app_version enable row level security;
create policy read_version on app_version for select to anon, authenticated using (true);
