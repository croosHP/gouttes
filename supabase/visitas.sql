-- Gouttes: contador de visitas del sitio (y clics en WhatsApp).
-- Pégalo completo en SQL Editor → New query y toca Run. Se puede correr más de una vez sin problema.
-- No guarda datos personales: solo la hora, un número al azar por navegador (para contar personas distintas),
-- de dónde llegó (Instagram, Google, Facebook…) y si fue desde celular.

create table if not exists public.visitas (
  id bigint generated always as identity primary key,
  creado timestamptz not null default now(),
  tipo text not null default 'visita' check (tipo in ('visita', 'whatsapp', 'pedido')),
  visitante text check (char_length(visitante) <= 40),
  origen text check (char_length(origen) <= 60),
  movil boolean
);
create index if not exists visitas_creado on public.visitas (creado);
alter table public.visitas enable row level security;

-- El sitio solo puede AGREGAR visitas (no leerlas, ni cambiarlas, ni poner la hora).
revoke all on public.visitas from anon, authenticated;
grant insert (tipo, visitante, origen, movil) on public.visitas to anon, authenticated;
drop policy if exists "sitio cuenta visitas" on public.visitas;
create policy "sitio cuenta visitas" on public.visitas for insert to anon, authenticated with check (true);

-- El admin lee un resumen ya contado (hora de Chihuahua).
create or replace function public.resumen_visitas() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  tz constant text := 'America/Chihuahua';
  hoy date := (now() at time zone tz)::date;
  ini_mes date := date_trunc('month', hoy)::date;
  ini_ant date := (date_trunc('month', hoy) - interval '1 month')::date;
  desde date := least(ini_ant, hoy - 29);
  r jsonb;
begin
  if not public.es_admin() then raise exception 'sin permiso' using errcode = '42501'; end if;
  with v as (
    select (creado at time zone tz)::date as d, tipo, visitante, origen
    from public.visitas where creado >= (desde::timestamp at time zone tz)
  ),
  per as (
    select 'hoy' as k, hoy as a, hoy as b union all
    select 'semana', hoy - 6, hoy union all
    select 'mes', ini_mes, hoy union all
    select 'mes_anterior', ini_ant, ini_mes - 1 union all
    select 'mes_anterior_al_dia', ini_ant, least(ini_mes - 1, ini_ant + (hoy - ini_mes))
  )
  select jsonb_build_object(
    'hoy', hoy,
    'periodos', (select jsonb_object_agg(per.k, jsonb_build_object(
        'visitas',  (select count(*) from v where v.tipo = 'visita' and v.d between per.a and per.b),
        'unicos',   (select count(distinct v.visitante) from v where v.tipo = 'visita' and v.d between per.a and per.b),
        'whatsapp', (select count(*) from v where v.tipo = 'whatsapp' and v.d between per.a and per.b),
        'pedidos',  (select count(*) from v where v.tipo = 'pedido' and v.d between per.a and per.b))) from per),
    'por_dia', (select coalesce(jsonb_agg(jsonb_build_object('d', g.d, 'visitas', g.n, 'unicos', g.u) order by g.d), '[]'::jsonb) from (
        select s.d::date as d,
          (select count(*) from v where v.tipo = 'visita' and v.d = s.d::date) as n,
          (select count(distinct visitante) from v where v.tipo = 'visita' and v.d = s.d::date) as u
        from generate_series(hoy - 29, hoy, interval '1 day') s(d)) g),
    'origenes', (select coalesce(jsonb_agg(jsonb_build_object('origen', o.origen, 'visitas', o.n) order by o.n desc), '[]'::jsonb) from (
        select coalesce(nullif(origen, ''), 'directo') as origen, count(*) as n from v
        where v.tipo = 'visita' and v.d > hoy - 30 group by 1 order by 2 desc limit 6) o),
    'total', (select count(*) from public.visitas where tipo = 'visita'),
    'desde', (select min(creado) from public.visitas)
  ) into r;
  return r;
end $$;
revoke all on function public.resumen_visitas() from public;
grant execute on function public.resumen_visitas() to authenticated;
