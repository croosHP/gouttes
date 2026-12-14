-- Gouttes Admin: configuración de Supabase.
-- Pégalo completo en SQL Editor → New query y toca Run. Antes cambia el correo de abajo por el tuyo.

-- 1) Quién es administrador (solo estos correos pueden ver y cambiar los datos)
create table if not exists public.admins (email text primary key);
alter table public.admins enable row level security;   -- nadie la lee desde la app
insert into public.admins (email) values ('TU-CORREO@ejemplo.com') on conflict do nothing;

create or replace function public.es_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.admins where lower(email) = lower(auth.jwt() ->> 'email'));
$$;
revoke all on function public.es_admin() from public;
grant execute on function public.es_admin() to anon, authenticated;

-- 2) Los datos: fila "inventario" (la lee el sitio) y fila "datos" (privada)
create table if not exists public.docs (
  id text primary key,
  data jsonb not null,
  version integer not null default 1,
  updated_at timestamptz not null default now()
);
alter table public.docs enable row level security;
grant select on public.docs to anon;
grant select, insert, update on public.docs to authenticated;

drop policy if exists "sitio lee inventario" on public.docs;
create policy "sitio lee inventario" on public.docs for select to anon, authenticated using (id = 'inventario');
drop policy if exists "admin lee" on public.docs;
create policy "admin lee" on public.docs for select to authenticated using (public.es_admin());
drop policy if exists "admin crea" on public.docs;
create policy "admin crea" on public.docs for insert to authenticated with check (public.es_admin());
drop policy if exists "admin cambia" on public.docs;
create policy "admin cambia" on public.docs for update to authenticated using (public.es_admin()) with check (public.es_admin());

-- 3) Fotos: "fotos" es pública (las ve el sitio); "evidencias" es privada (fotos de compras)
insert into storage.buckets (id, name, public) values ('fotos', 'fotos', true) on conflict (id) do update set public = true;
insert into storage.buckets (id, name, public) values ('evidencias', 'evidencias', false) on conflict (id) do update set public = false;

drop policy if exists "admin sube fotos" on storage.objects;
create policy "admin sube fotos" on storage.objects for insert to authenticated
  with check (bucket_id in ('fotos', 'evidencias') and public.es_admin());
drop policy if exists "admin reemplaza fotos" on storage.objects;
create policy "admin reemplaza fotos" on storage.objects for update to authenticated
  using (bucket_id in ('fotos', 'evidencias') and public.es_admin());
drop policy if exists "admin ve fotos" on storage.objects;
create policy "admin ve fotos" on storage.objects for select to authenticated
  using (bucket_id in ('fotos', 'evidencias') and public.es_admin());

-- 4) Contador de visitas del sitio: está en supabase/visitas.sql
