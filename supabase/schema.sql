-- =====================================================================
-- AcáNomás: base de datos para Supabase
-- Pegá todo este archivo en Supabase → SQL Editor → New query → Run.
-- Se puede correr más de una vez: no borra datos que ya existan.
-- =====================================================================

-- ---------- Tablas ----------
create table if not exists public.comercios (
  id          text primary key,                       -- ej. 'limpito' (solo letras minúsculas y números)
  nombre      text not null,
  rubro       text not null,
  plan        text not null check (plan in ('publicidad','completo')),
  color       text not null default '#0F766E',
  dist        text not null default '',
  destacado   boolean not null default false,
  descripcion text not null default '',
  whatsapp    text not null default '',               -- 549 + área sin 0 + número sin 15
  direccion   text not null default '',
  horas       jsonb not null default '{"lv":[],"sab":[],"dom":[]}',
  envio       jsonb,                                  -- {"costo":1500,"gratisDesde":30000,"demora":"1 a 3 h"}
  promos      jsonb not null default '[]',
  banner      jsonb,                                  -- {"titulo":"...","sub":"..."}
  stats       jsonb not null default '{"vistas":0,"wa":0,"llegar":0,"llamadas":0}',
  activo      boolean not null default true,
  orden       int not null default 100,
  creado      timestamptz not null default now()
);

create table if not exists public.productos (
  comercio_id text not null references public.comercios(id) on delete cascade,
  id          text not null,
  n           text not null,            -- nombre
  s           text not null default '', -- presentación
  c           text not null default '', -- categoría
  p           numeric(12,2) not null check (p >= 0),
  f           text not null default 'caja',
  col         text not null default '#E2E8F0',
  min         int,                      -- desde cuántas unidades hay descuento
  "off"       numeric(4,3),             -- descuento (0.10 = 10 %)
  activo      boolean not null default true,
  orden       int not null default 100,
  primary key (comercio_id, id)
);

create table if not exists public.anuncios (
  id          bigint generated always as identity primary key,
  comercio_id text not null references public.comercios(id) on delete cascade,
  titulo      text not null,
  espacio     text not null check (espacio in ('banner','destacado','promo')),
  mes         text not null default to_char(now(), 'YYYY-MM'),
  hasta       text,
  dias        int not null default 0,
  vistas      int not null default 0,
  clics       int not null default 0
);

create sequence if not exists public.pedido_seq start 1041;

create table if not exists public.pedidos (
  id          text primary key default ('AN-' || nextval('public.pedido_seq')),
  comercio_id text not null references public.comercios(id),
  fecha       timestamptz not null default now(),
  cliente     text not null,
  telefono    text not null,
  direccion   text,
  entrega     text not null check (entrega in ('envio','retiro')),
  pago        text not null,
  canal       text not null default 'wa' check (canal in ('wa','mp')),
  nota        text,
  items       jsonb not null,          -- [{id,n,s,q,p,linea}]
  subtotal    numeric(12,2) not null,
  descuento   numeric(12,2) not null,
  envio       numeric(12,2) not null,
  total       numeric(12,2) not null,
  estado      text not null default 'pendiente' check (estado in ('pendiente','en camino','entregado','cancelado'))
);
create index if not exists pedidos_comercio_fecha on public.pedidos (comercio_id, fecha desc);

-- Historial de cambios de estado: nadie lo puede editar, sirve para que todo sea transparente.
create table if not exists public.pedido_eventos (
  id         bigint generated always as identity primary key,
  pedido_id  text not null references public.pedidos(id) on delete cascade,
  fecha      timestamptz not null default now(),
  usuario    uuid,
  de         text,
  a          text not null
);

create table if not exists public.cobros (
  comercio_id text not null references public.comercios(id) on delete cascade,
  mes         text not null,           -- 'YYYY-MM'
  cobrado     boolean not null default false,
  fecha       timestamptz not null default now(),
  primary key (comercio_id, mes)
);

-- Quién es quién: cada usuario es 'admin' (vos) o 'comercio' (con su comercio asignado).
create table if not exists public.perfiles (
  id          uuid primary key references auth.users(id) on delete cascade,
  email       text,
  rol         text not null default 'comercio' check (rol in ('admin','comercio')),
  comercio_id text references public.comercios(id) on delete set null
);


-- Métricas de los anuncios (vistas de la ficha y clics), por mes. Las suma la app sola.
create table if not exists public.metricas (
  comercio_id text not null references public.comercios(id) on delete cascade,
  mes         text not null,
  tipo        text not null check (tipo in ('vistas','wa','llegar','llamadas')),
  n           int not null default 0,
  primary key (comercio_id, mes, tipo)
);

create or replace function public.contar(p_comercio text, p_tipo text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_tipo not in ('vistas','wa','llegar','llamadas') then return; end if;
  if not exists (select 1 from comercios where id = p_comercio and activo) then return; end if;
  insert into metricas values (p_comercio, to_char(now() at time zone 'America/Argentina/Buenos_Aires', 'YYYY-MM'), p_tipo, 1)
  on conflict (comercio_id, mes, tipo) do update set n = metricas.n + 1;
end $$;

-- ---------- Funciones de ayuda ----------
create or replace function public.es_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from perfiles where id = auth.uid() and rol = 'admin');
$$;

create or replace function public.mi_comercio() returns text
language sql stable security definer set search_path = public as $$
  select comercio_id from perfiles where id = auth.uid() and rol = 'comercio';
$$;

-- Al crear un usuario en Supabase se le crea su perfil (sin comercio hasta que lo asignes).
create or replace function public.nuevo_usuario() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into perfiles (id, email) values (new.id, new.email) on conflict (id) do nothing;
  return new;
end $$;
drop trigger if exists al_crear_usuario on auth.users;
create trigger al_crear_usuario after insert on auth.users for each row execute function public.nuevo_usuario();
insert into public.perfiles (id, email) select id, email from auth.users on conflict (id) do nothing;

-- Registrar cambios de estado
create or replace function public.registrar_estado() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.estado is distinct from old.estado then
    if old.estado in ('entregado','cancelado') and not es_admin() then
      raise exception 'Un pedido entregado o cancelado solo lo puede cambiar el administrador';
    end if;
    insert into pedido_eventos (pedido_id, usuario, de, a) values (new.id, auth.uid(), old.estado, new.estado);
  end if;
  return new;
end $$;
drop trigger if exists al_cambiar_estado on public.pedidos;
create trigger al_cambiar_estado after update on public.pedidos for each row execute function public.registrar_estado();
-- (el chequeo de arriba corre "after", así que un error cancela el cambio)

-- Crear un pedido: lo usan los vecinos sin usuario. Los precios y el total se calculan acá,
-- con los precios guardados, así nadie puede mandar un total inventado.
create or replace function public.crear_pedido(
  p_comercio text, p_items jsonb, p_entrega text, p_cliente text, p_telefono text,
  p_direccion text, p_pago text, p_nota text default null
) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  c comercios; it jsonb; pr productos; q int;
  v_items jsonb := '[]'; v_sub numeric := 0; v_desc numeric := 0; v_env numeric := 0; v_id text; linea numeric;
begin
  select * into c from comercios where id = p_comercio and activo and plan = 'completo';
  if not found then raise exception 'Este comercio no recibe pedidos por la app'; end if;
  if p_entrega not in ('envio','retiro') then raise exception 'Entrega inválida'; end if;
  if coalesce(length(trim(p_cliente)),0) < 2 or coalesce(length(trim(p_telefono)),0) < 6 then raise exception 'Faltan nombre o teléfono'; end if;
  if p_entrega = 'envio' and coalesce(length(trim(p_direccion)),0) < 3 then raise exception 'Falta la dirección'; end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 or jsonb_array_length(p_items) > 60 then raise exception 'Pedido vacío'; end if;
  for it in select * from jsonb_array_elements(p_items) loop
    q := (it->>'q')::int;
    if q is null or q < 1 or q > 99 then raise exception 'Cantidad inválida'; end if;
    select * into pr from productos where comercio_id = p_comercio and id = it->>'id' and activo;
    if not found then raise exception 'Un producto ya no está disponible'; end if;
    linea := pr.p * q;
    v_sub := v_sub + linea;
    if pr.min is not null and pr."off" is not null and q >= pr.min then v_desc := v_desc + round(linea * pr."off", 2); end if;
    v_items := v_items || jsonb_build_object('id', pr.id, 'n', pr.n, 's', pr.s, 'q', q, 'p', pr.p, 'linea', linea);
  end loop;
  if p_entrega = 'envio' then
    v_env := case when (v_sub - v_desc) >= coalesce((c.envio->>'gratisDesde')::numeric, 0) and (c.envio->>'gratisDesde') is not null
                  then 0 else coalesce((c.envio->>'costo')::numeric, 0) end;
  end if;
  insert into pedidos (comercio_id, cliente, telefono, direccion, entrega, pago, nota, items, subtotal, descuento, envio, total)
  values (p_comercio, left(trim(p_cliente),80), left(trim(p_telefono),30), left(p_direccion,160), p_entrega, left(p_pago,30), left(p_nota,300),
          v_items, v_sub, v_desc, v_env, v_sub - v_desc + v_env)
  returning id into v_id;
  return jsonb_build_object('id', v_id, 'items', v_items, 'subtotal', v_sub, 'descuento', v_desc, 'envio', v_env, 'total', v_sub - v_desc + v_env);
end $$;

-- ---------- Permisos (Row Level Security) ----------
alter table public.comercios      enable row level security;
alter table public.productos      enable row level security;
alter table public.anuncios       enable row level security;
-- Forma de pago del plan: 'promo' / 'mensual' / 'semestral' (Completo) o 'trimestral' (Publicidad), y desde qué mes ('AAAA-MM').
alter table public.comercios add column if not exists pago text;
alter table public.comercios add column if not exists pago_desde text;
-- Número de pedido con el prefijo de la app (también actualiza bases creadas antes del cambio de nombre).
alter table public.pedidos alter column id set default ('AN-' || nextval('public.pedido_seq'));
alter table public.pedidos        enable row level security;
alter table public.pedido_eventos enable row level security;
alter table public.cobros         enable row level security;
alter table public.perfiles       enable row level security;
alter table public.metricas       enable row level security;

drop policy if exists "ver comercios activos" on public.comercios;
create policy "ver comercios activos" on public.comercios for select using (activo or es_admin() or id = mi_comercio());
drop policy if exists "admin edita comercios" on public.comercios;
create policy "admin edita comercios" on public.comercios for all using (es_admin()) with check (es_admin());

drop policy if exists "ver productos" on public.productos;
create policy "ver productos" on public.productos for select using (activo or es_admin() or comercio_id = mi_comercio());
drop policy if exists "admin edita productos" on public.productos;
create policy "admin edita productos" on public.productos for all using (es_admin()) with check (es_admin());
drop policy if exists "comercio edita sus productos" on public.productos;
create policy "comercio edita sus productos" on public.productos for update using (comercio_id = mi_comercio()) with check (comercio_id = mi_comercio());

drop policy if exists "ver anuncios" on public.anuncios;
create policy "ver anuncios" on public.anuncios for select using (es_admin() or comercio_id = mi_comercio());
drop policy if exists "admin edita anuncios" on public.anuncios;
create policy "admin edita anuncios" on public.anuncios for all using (es_admin()) with check (es_admin());

drop policy if exists "ver pedidos" on public.pedidos;
create policy "ver pedidos" on public.pedidos for select using (es_admin() or comercio_id = mi_comercio());
drop policy if exists "cambiar estado" on public.pedidos;
create policy "cambiar estado" on public.pedidos for update using (es_admin() or comercio_id = mi_comercio()) with check (es_admin() or comercio_id = mi_comercio());

drop policy if exists "ver eventos" on public.pedido_eventos;
create policy "ver eventos" on public.pedido_eventos for select using (es_admin() or exists (select 1 from pedidos p where p.id = pedido_id and p.comercio_id = mi_comercio()));

drop policy if exists "ver cobros" on public.cobros;
create policy "ver cobros" on public.cobros for select using (es_admin() or comercio_id = mi_comercio());
drop policy if exists "admin edita cobros" on public.cobros;
create policy "admin edita cobros" on public.cobros for all using (es_admin()) with check (es_admin());

drop policy if exists "ver metricas" on public.metricas;
create policy "ver metricas" on public.metricas for select using (es_admin() or comercio_id = mi_comercio());

drop policy if exists "ver perfil" on public.perfiles;
create policy "ver perfil" on public.perfiles for select using (id = auth.uid() or es_admin());
drop policy if exists "admin edita perfiles" on public.perfiles;
create policy "admin edita perfiles" on public.perfiles for update using (es_admin()) with check (es_admin());

-- Qué columnas se pueden tocar desde la app (además de las reglas de arriba)
revoke all on public.metricas from anon, authenticated;
grant select on public.metricas to authenticated;
revoke all on public.pedidos, public.pedido_eventos, public.perfiles, public.cobros, public.anuncios, public.productos, public.comercios from anon, authenticated;
grant select on public.comercios, public.productos to anon, authenticated;
grant insert, update, delete on public.comercios, public.anuncios, public.cobros to authenticated;
grant insert, delete on public.productos to authenticated;
grant update (n, s, c, p, f, col, min, "off", activo, orden) on public.productos to authenticated;
grant select on public.anuncios, public.pedidos, public.pedido_eventos, public.cobros, public.perfiles to authenticated;
grant update (estado) on public.pedidos to authenticated;             -- nadie puede cambiar montos de un pedido
grant update (rol, comercio_id) on public.perfiles to authenticated;
revoke all on function public.crear_pedido(text,jsonb,text,text,text,text,text,text) from public;
grant execute on function public.crear_pedido(text,jsonb,text,text,text,text,text,text) to anon, authenticated;
grant execute on function public.es_admin(), public.mi_comercio() to anon, authenticated;
revoke all on function public.contar(text,text) from public;
grant execute on function public.contar(text,text) to anon, authenticated;
