-- A project represents one team. Personal files belong only to their uploader.
create table public.cz_accounts (id uuid primary key references auth.users on delete cascade, email text unique not null);
create table public.cz_uploaders (email text primary key);
alter table public.cz_uploaders enable row level security;
revoke all on public.cz_uploaders from public, anon, authenticated;
grant all on public.cz_uploaders to service_role;
create table public.cz_members (email text primary key, owner boolean not null default false);
create table public.cz_files (
 id uuid primary key, uploader uuid not null references auth.users, name text not null,
 bytes bigint not null check(bytes between 1 and 25000000), team boolean not null,
 ready boolean not null default false, created timestamptz not null default now(), expires timestamptz
);
create table public.cz_links (
 id uuid primary key default gen_random_uuid(), file uuid not null references public.cz_files on delete cascade,
 expires timestamptz not null, email text
);
alter table public.cz_accounts enable row level security;
alter table public.cz_members enable row level security;
alter table public.cz_files enable row level security;
alter table public.cz_links enable row level security;
revoke all on public.cz_accounts, public.cz_members, public.cz_files, public.cz_links from public, anon, authenticated;
grant all on public.cz_accounts, public.cz_members, public.cz_files, public.cz_links to service_role;
create function public.cz_limit() returns trigger language plpgsql set search_path = '' as $$
begin
 perform pg_advisory_xact_lock(75432831);
 if (select coalesce(sum(bytes),0) from public.cz_files) + new.bytes > 900000000 then
   raise exception 'Sharing storage quota reached';
 end if;
 return new;
end $$;
create trigger cz_quota before insert on public.cz_files for each row execute function public.cz_limit();
insert into storage.buckets(id,name,public,file_size_limit) values ('cz-files','cz-files',false,25000000);
