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
-- Forma de pago del plan: 'promo' / 'mensual' / 'trimestral' (Completo) o 'mensual' (Publicidad), y desde qué mes ('AAAA-MM').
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


-- =====================================================================
-- Servicios y turnos (lo mismo que supabase/turnos.sql)
-- =====================================================================
-- Tipo de ficha: 'comercio' (vende productos) o 'servicio' (toma turnos).
alter table public.comercios add column if not exists tipo text not null default 'comercio';
alter table public.comercios drop constraint if exists comercios_tipo_check;
alter table public.comercios add constraint comercios_tipo_check check (tipo in ('comercio','servicio'));
-- Lista de servicios: [{"id":"corte","n":"Corte","dur":45,"precio":9000,"desde":false,"mod":"local","activo":true}]
-- mod: 'local' (en el lugar), 'domicilio' o 'online'.
alter table public.comercios add column if not exists servicios jsonb not null default '[]';
-- Agenda: {"paso":30,"anticipacion":2,"dias":30,"confirmar":false,"horas":{"0":[],"1":[[9,13],[16,20]],...}}
-- paso: minutos entre turnos · anticipacion: horas mínimas para reservar · dias: cuántos días hacia adelante
-- confirmar: true = los turnos quedan confirmados solos · horas: por día de la semana (0 = domingo)
alter table public.comercios add column if not exists agenda jsonb not null default '{}';

create sequence if not exists public.turno_seq start 101;

create table if not exists public.turnos (
  id          text primary key default ('T-' || nextval('public.turno_seq')),
  comercio_id text not null references public.comercios(id),
  servicio_id text not null,
  servicio    text not null,
  fecha       date not null,
  inicio      int not null check (inicio between 0 and 1439),   -- minutos desde las 00:00
  dur         int not null check (dur between 5 and 600),       -- duración en minutos
  precio      numeric(12,2),
  cliente     text not null,
  telefono    text not null,
  direccion   text,
  nota        text,
  modalidad   text,
  estado      text not null default 'pendiente' check (estado in ('pendiente','confirmado','realizado','ausente','cancelado')),
  origen      text not null default 'app' check (origen in ('app','manual')),
  token       uuid not null default gen_random_uuid(),           -- solo lo tiene el vecino, para cancelar su turno
  creado      timestamptz not null default now()
);
create index if not exists turnos_comercio_fecha on public.turnos (comercio_id, fecha, inicio);
-- Quién canceló el turno (cliente, comercio o administración) y si la administración le anuló el cargo.
alter table public.turnos add column if not exists cancelado_por text check (cancelado_por in ('cliente','comercio','admin'));
alter table public.turnos add column if not exists sin_cargo boolean not null default false;

-- Horarios bloqueados por el profesional (vacaciones, un trámite, etc.)
create table if not exists public.bloqueos (
  id          bigint generated always as identity primary key,
  comercio_id text not null references public.comercios(id) on delete cascade,
  fecha       date not null,
  inicio      int not null default 0,
  fin         int not null default 1440,
  motivo      text,
  check (inicio >= 0 and fin <= 1440 and inicio < fin)
);
create index if not exists bloqueos_comercio_fecha on public.bloqueos (comercio_id, fecha);

-- Nunca dos turnos activos a la misma hora, y un turno cancelado no se reactiva (salvo la administración).
create or replace function public.turno_sin_choque() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' and old.estado = 'cancelado' and new.estado <> 'cancelado' and not es_admin() then
    raise exception 'Un turno cancelado no se puede volver a activar';
  end if;
  if tg_op = 'UPDATE' and new.estado = 'cancelado' and old.estado <> 'cancelado' and new.cancelado_por is null then
    new.cancelado_por := case when es_admin() then 'admin' else 'comercio' end;
  elsif tg_op = 'UPDATE' and new.estado <> 'cancelado' then
    new.cancelado_por := null;
  end if;
  if new.estado in ('pendiente','confirmado') then
    perform pg_advisory_xact_lock(hashtext('turnos:' || new.comercio_id));
    if exists (select 1 from turnos t where t.comercio_id = new.comercio_id and t.fecha = new.fecha and t.id <> new.id
               and t.estado in ('pendiente','confirmado') and t.inicio < new.inicio + new.dur and new.inicio < t.inicio + t.dur) then
      raise exception 'Ese horario ya está ocupado';
    end if;
  end if;
  return new;
end $$;
drop trigger if exists turno_sin_choque on public.turnos;
create trigger turno_sin_choque before insert or update of fecha, inicio, dur, estado on public.turnos
  for each row execute function public.turno_sin_choque();

-- Horarios ocupados (sin datos de los clientes): lo usa la app para mostrar los turnos libres.
create or replace function public.turnos_ocupados(p_comercio text, p_desde date, p_hasta date)
returns table (fecha date, inicio int, fin int)
language sql stable security definer set search_path = public as $$
  select t.fecha, t.inicio, t.inicio + t.dur from turnos t
   where t.comercio_id = p_comercio and t.fecha between p_desde and least(p_hasta, p_desde + 62) and t.estado in ('pendiente','confirmado')
  union all
  select b.fecha, b.inicio, b.fin from bloqueos b
   where b.comercio_id = p_comercio and b.fecha between p_desde and least(p_hasta, p_desde + 62);
$$;

-- Reservar un turno: lo usan los vecinos sin usuario. Todo se controla acá.
create or replace function public.reservar_turno(
  p_comercio text, p_servicio text, p_fecha date, p_inicio int,
  p_cliente text, p_telefono text, p_direccion text default null, p_nota text default null
) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  c comercios; s jsonb; ag jsonb; r jsonb; v_rangos jsonb;
  v_dur int; v_hoy date; v_ahora int; v_dow int; v_ok boolean := false; v_id text; v_token uuid; v_estado text;
begin
  select * into c from comercios where id = p_comercio and activo and plan = 'completo' and tipo = 'servicio';
  if not found then raise exception 'Este servicio no toma turnos por la app'; end if;
  select e into s from jsonb_array_elements(coalesce(c.servicios, '[]')) e
   where e->>'id' = p_servicio and coalesce((e->>'activo')::boolean, true) limit 1;
  if s is null then raise exception 'Ese servicio ya no está disponible'; end if;
  v_dur := greatest(5, least(600, coalesce((s->>'dur')::int, 30)));
  ag := coalesce(c.agenda, '{}');
  v_hoy := (now() at time zone 'America/Argentina/Buenos_Aires')::date;
  v_ahora := extract(hour from now() at time zone 'America/Argentina/Buenos_Aires')::int * 60
           + extract(minute from now() at time zone 'America/Argentina/Buenos_Aires')::int;
  if p_inicio is null or p_inicio < 0 or p_inicio > 1439 then raise exception 'Horario inválido'; end if;
  if p_fecha < v_hoy or p_fecha > v_hoy + coalesce((ag->>'dias')::int, 30) then raise exception 'Elegí una fecha dentro de los próximos días'; end if;
  if p_fecha = v_hoy and p_inicio < v_ahora + coalesce((ag->>'anticipacion')::numeric, 2) * 60 then raise exception 'Ese horario ya pasó o está muy cerca'; end if;
  v_dow := extract(dow from p_fecha)::int;
  v_rangos := coalesce(ag->'horas'->(v_dow::text), c.horas->(case v_dow when 0 then 'dom' when 6 then 'sab' else 'lv' end), '[]');
  for r in select * from jsonb_array_elements(v_rangos) loop
    if p_inicio >= round((r->>0)::numeric * 60) and p_inicio + v_dur <= round((r->>1)::numeric * 60) then v_ok := true; end if;
  end loop;
  if not v_ok then raise exception 'Ese horario está fuera de la agenda'; end if;
  if exists (select 1 from bloqueos b where b.comercio_id = p_comercio and b.fecha = p_fecha and b.inicio < p_inicio + v_dur and p_inicio < b.fin) then
    raise exception 'Ese horario no está disponible';
  end if;
  if coalesce(length(trim(p_cliente)),0) < 2 or coalesce(length(trim(p_telefono)),0) < 6 then raise exception 'Faltan nombre o teléfono'; end if;
  if s->>'mod' = 'domicilio' and coalesce(length(trim(p_direccion)),0) < 3 then raise exception 'Falta la dirección'; end if;
  if (select count(*) from turnos t where t.comercio_id = p_comercio and t.telefono = left(trim(p_telefono),30)
       and t.estado in ('pendiente','confirmado') and t.fecha >= v_hoy) >= 3 then
    raise exception 'Ya tenés 3 turnos pedidos acá. Cancelá alguno para pedir otro.';
  end if;
  v_estado := case when coalesce((ag->>'confirmar')::boolean, false) then 'confirmado' else 'pendiente' end;
  insert into turnos (comercio_id, servicio_id, servicio, fecha, inicio, dur, precio, cliente, telefono, direccion, nota, modalidad, estado)
  values (p_comercio, s->>'id', s->>'n', p_fecha, p_inicio, v_dur, nullif(s->>'precio','')::numeric, left(trim(p_cliente),80), left(trim(p_telefono),30),
          left(p_direccion,160), left(p_nota,300), coalesce(s->>'mod','local'), v_estado)
  returning id, token into v_id, v_token;
  return jsonb_build_object('id', v_id, 'token', v_token, 'servicio', s->>'n', 'fecha', p_fecha, 'inicio', p_inicio, 'dur', v_dur,
                            'precio', s->'precio', 'estado', v_estado);
end $$;

-- El vecino consulta cómo están sus turnos (solo con el código que le dio la app).
create or replace function public.estado_turnos(p jsonb) returns table (id text, estado text)
language sql stable security definer set search_path = public as $$
  select t.id, t.estado from turnos t
    join (select e->>'id' as id, e->>'token' as token from jsonb_array_elements(case when jsonb_typeof(p) = 'array' then p else '[]' end) e limit 50) x
      on x.id = t.id and x.token = t.token::text;
$$;

-- El vecino cancela su turno (solo con su código y si todavía no pasó).
create or replace function public.cancelar_turno(p_id text, p_token text) returns boolean
language plpgsql security definer set search_path = public as $$
begin
  update turnos set estado = 'cancelado', cancelado_por = 'cliente'
   where id = p_id and token::text = p_token and estado in ('pendiente','confirmado')
     and fecha >= (now() at time zone 'America/Argentina/Buenos_Aires')::date;
  return found;
end $$;

-- El profesional guarda sus servicios y su agenda (solo esas dos cosas de su ficha).
create or replace function public.guardar_agenda(p_comercio text, p_servicios jsonb, p_agenda jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not (es_admin() or p_comercio = mi_comercio()) then raise exception 'Sin permiso'; end if;
  if jsonb_typeof(p_servicios) <> 'array' or jsonb_array_length(p_servicios) > 40 then raise exception 'Lista de servicios inválida'; end if;
  if jsonb_typeof(p_agenda) <> 'object' then raise exception 'Agenda inválida'; end if;
  if exists (select 1 from jsonb_array_elements(p_servicios) e where coalesce(length(e->>'id'),0) = 0 or coalesce(length(trim(e->>'n')),0) = 0) then
    raise exception 'Cada servicio necesita un nombre';
  end if;
  update comercios set servicios = p_servicios, agenda = p_agenda where id = p_comercio;
end $$;

-- ---------- Permisos ----------
alter table public.turnos   enable row level security;
alter table public.bloqueos enable row level security;

drop policy if exists "ver turnos" on public.turnos;
create policy "ver turnos" on public.turnos for select using (es_admin() or comercio_id = mi_comercio());
drop policy if exists "cargar turno" on public.turnos;
create policy "cargar turno" on public.turnos for insert with check (es_admin() or comercio_id = mi_comercio());
drop policy if exists "cambiar turno" on public.turnos;
create policy "cambiar turno" on public.turnos for update using (es_admin() or comercio_id = mi_comercio()) with check (es_admin() or comercio_id = mi_comercio());

drop policy if exists "ver bloqueos" on public.bloqueos;
create policy "ver bloqueos" on public.bloqueos for select using (es_admin() or comercio_id = mi_comercio());
drop policy if exists "cargar bloqueo" on public.bloqueos;
create policy "cargar bloqueo" on public.bloqueos for insert with check (es_admin() or comercio_id = mi_comercio());
drop policy if exists "quitar bloqueo" on public.bloqueos;
create policy "quitar bloqueo" on public.bloqueos for delete using (es_admin() or comercio_id = mi_comercio());

revoke all on public.turnos, public.bloqueos from anon, authenticated;
grant select on public.turnos, public.bloqueos to authenticated;
grant insert (comercio_id, servicio_id, servicio, fecha, inicio, dur, precio, cliente, telefono, direccion, nota, modalidad, estado, origen) on public.turnos to authenticated;
grant update (estado) on public.turnos to authenticated;                 -- nadie cambia el horario ni los datos de un turno ya pedido
grant insert (comercio_id, fecha, inicio, fin, motivo) on public.bloqueos to authenticated;
grant delete on public.bloqueos to authenticated;
grant usage, select on sequence public.turno_seq to authenticated;

revoke all on function public.turnos_ocupados(text,date,date) from public;
grant execute on function public.turnos_ocupados(text,date,date) to anon, authenticated;
revoke all on function public.reservar_turno(text,text,date,int,text,text,text,text) from public;
grant execute on function public.reservar_turno(text,text,date,int,text,text,text,text) to anon, authenticated;
revoke all on function public.estado_turnos(jsonb) from public;
grant execute on function public.estado_turnos(jsonb) to anon, authenticated;
revoke all on function public.cancelar_turno(text,text) from public;
grant execute on function public.cancelar_turno(text,text) to anon, authenticated;

-- La administración anula (o vuelve a cobrar) el cargo de un turno.
create or replace function public.cargo_turno(p_id text, p_sin boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not es_admin() then raise exception 'Solo la administración puede anular un cargo'; end if;
  update turnos set sin_cargo = coalesce(p_sin, false) where id = p_id;
  if not found then raise exception 'No existe ese turno'; end if;
end $$;
revoke all on function public.cargo_turno(text,boolean) from public;
grant execute on function public.cargo_turno(text,boolean) to authenticated;
revoke all on function public.guardar_agenda(text,jsonb,jsonb) from public;
grant execute on function public.guardar_agenda(text,jsonb,jsonb) to authenticated;

-- ---------- Guía del barrio ----------
-- Aviso de cada comercio en la guía: {"img": "url de la imagen", "tam": "completa|media|cuarto|octavo"}
alter table public.comercios add column if not exists guia jsonb;

-- Carpeta pública donde se guardan las imágenes de los avisos.
insert into storage.buckets (id, name, public)
values ('guia', 'guia', true)
on conflict (id) do update set public = true;

-- Solo la administración sube, cambia o borra avisos. Todos los pueden ver.
drop policy if exists "guia admin sube" on storage.objects;
create policy "guia admin sube" on storage.objects for insert to authenticated
  with check (bucket_id = 'guia' and public.es_admin());
drop policy if exists "guia admin cambia" on storage.objects;
create policy "guia admin cambia" on storage.objects for update to authenticated
  using (bucket_id = 'guia' and public.es_admin()) with check (bucket_id = 'guia' and public.es_admin());
drop policy if exists "guia admin borra" on storage.objects;
create policy "guia admin borra" on storage.objects for delete to authenticated
  using (bucket_id = 'guia' and public.es_admin());
drop policy if exists "guia admin lista" on storage.objects;
create policy "guia admin lista" on storage.objects for select to authenticated
  using (bucket_id = 'guia' and public.es_admin());


-- ---------- Vendedores ----------
-- Vendedores. El id es su código: va en su link (…/?v=juan).
create table if not exists public.vendedores (
  id        text primary key check (id ~ '^[a-z0-9]{2,20}$'),
  nombre    text not null,
  whatsapp  text,
  activo    boolean not null default true,
  creado    timestamptz not null default now()
);

-- Qué vendedor trajo cada comercio y en qué mes se dio de alta (para la comisión de alta).
alter table public.comercios add column if not exists vendedor_id text references public.vendedores(id) on delete set null;
alter table public.comercios add column if not exists alta_mes text;

-- Los vendedores también tienen usuario (rol 'vendedor').
alter table public.perfiles add column if not exists vendedor_id text references public.vendedores(id) on delete set null;
alter table public.perfiles drop constraint if exists perfiles_rol_check;
alter table public.perfiles add constraint perfiles_rol_check check (rol in ('admin','comercio','vendedor'));
grant update (rol, comercio_id, vendedor_id) on public.perfiles to authenticated;

create or replace function public.mi_vendedor() returns text
language sql stable security definer set search_path = public as $$
  select vendedor_id from public.perfiles where id = auth.uid() and rol = 'vendedor'
$$;

-- Pedidos de alta que llegan desde la app (con el link del vendedor, si vino por uno).
create table if not exists public.solicitudes (
  id          bigint generated always as identity primary key,
  nombre      text not null,
  rubro       text,
  contacto    text,
  whatsapp    text not null,
  plan        text,
  vendedor_id text references public.vendedores(id) on delete set null,
  estado      text not null default 'nueva' check (estado in ('nueva','alta','descartada')),
  creado      timestamptz not null default now()
);

alter table public.solicitudes add column if not exists tipo text check (tipo in ('comercio','servicio'));

-- Pagos de comisiones a cada vendedor, por mes.
create table if not exists public.pagos_vendedor (
  vendedor_id text not null references public.vendedores(id) on delete cascade,
  mes         text not null,
  monto       numeric not null default 0,
  fecha       timestamptz not null default now(),
  primary key (vendedor_id, mes)
);

alter table public.vendedores     enable row level security;
alter table public.solicitudes    enable row level security;
alter table public.pagos_vendedor enable row level security;

drop policy if exists "ver vendedores" on public.vendedores;
create policy "ver vendedores" on public.vendedores for select using (es_admin() or id = mi_vendedor());
drop policy if exists "admin edita vendedores" on public.vendedores;
create policy "admin edita vendedores" on public.vendedores for all using (es_admin()) with check (es_admin());

drop policy if exists "ver solicitudes" on public.solicitudes;
create policy "ver solicitudes" on public.solicitudes for select using (es_admin() or (vendedor_id is not null and vendedor_id = mi_vendedor()));
drop policy if exists "admin edita solicitudes" on public.solicitudes;
create policy "admin edita solicitudes" on public.solicitudes for all using (es_admin()) with check (es_admin());

drop policy if exists "ver pagos vendedor" on public.pagos_vendedor;
create policy "ver pagos vendedor" on public.pagos_vendedor for select using (es_admin() or vendedor_id = mi_vendedor());
drop policy if exists "admin edita pagos vendedor" on public.pagos_vendedor;
create policy "admin edita pagos vendedor" on public.pagos_vendedor for all using (es_admin()) with check (es_admin());

grant select on public.vendedores, public.solicitudes, public.pagos_vendedor to authenticated;
grant insert, update, delete on public.vendedores, public.solicitudes, public.pagos_vendedor to authenticated;

-- Un comercio (o cualquiera) pide el alta desde la app. Si vino con el link de un vendedor, queda asignado solo.
drop function if exists public.solicitar_alta(text,text,text,text,text,text);
create or replace function public.solicitar_alta(p_nombre text, p_rubro text, p_contacto text, p_whatsapp text, p_plan text, p_vendedor text, p_tipo text default null)
returns bigint language plpgsql security definer set search_path = public as $$
declare v_id bigint; v_tel text := regexp_replace(coalesce(p_whatsapp, ''), '\D', '', 'g'); v_vend text;
begin
  if length(trim(coalesce(p_nombre, ''))) < 2 then raise exception 'Falta el nombre del negocio'; end if;
  if length(v_tel) < 8 then raise exception 'Falta un WhatsApp válido'; end if;
  if (select count(*) from solicitudes where whatsapp = v_tel and creado > now() - interval '1 day') >= 3 then
    raise exception 'Ya recibimos tu pedido. Te vamos a escribir pronto.';
  end if;
  select id into v_vend from vendedores where id = lower(trim(p_vendedor)) and activo;
  insert into solicitudes (nombre, tipo, rubro, contacto, whatsapp, plan, vendedor_id)
  values (left(trim(p_nombre), 80), case when p_tipo in ('comercio','servicio') then p_tipo end, left(p_rubro, 40), left(trim(coalesce(p_contacto, '')), 60), v_tel, left(p_plan, 20), v_vend)
  returning id into v_id;
  return v_id;
end $$;
revoke all on function public.solicitar_alta(text,text,text,text,text,text,text) from public;
grant execute on function public.solicitar_alta(text,text,text,text,text,text,text) to anon, authenticated;

-- Datos del mes para calcular las comisiones de un vendedor, sin mostrarle datos de clientes.
create or replace function public.vendedor_mes(p_mes text, p_vendedor text default null)
returns table (id text, nombre text, rubro text, tipo text, plan text, pago text, pago_desde text, alta_mes text, activo boolean, cobrado boolean, ventas numeric, turnos numeric)
language plpgsql stable security definer set search_path = public as $$
declare v text := case when es_admin() then coalesce(p_vendedor, mi_vendedor()) else mi_vendedor() end;
        a timestamptz := (p_mes || '-01')::date; b timestamptz := ((p_mes || '-01')::date + interval '1 month');
begin
  if v is null then return; end if;
  return query
  select c.id, c.nombre, c.rubro, c.tipo, c.plan, c.pago, c.pago_desde, c.alta_mes, c.activo,
         coalesce((select co.cobrado from cobros co where co.comercio_id = c.id and co.mes = p_mes), false),
         coalesce((select sum(p.total) from pedidos p where p.comercio_id = c.id and p.estado in ('en camino','entregado') and p.fecha >= a and p.fecha < b), 0),
         coalesce((select sum(t.precio) from turnos t where t.comercio_id = c.id and t.origen = 'app' and not t.sin_cargo and not (t.estado = 'cancelado' and t.cancelado_por = 'cliente') and t.creado >= a and t.creado < b), 0)
  from comercios c where c.vendedor_id = v order by c.nombre;
end $$;
revoke all on function public.vendedor_mes(text,text) from public;
grant execute on function public.vendedor_mes(text,text) to authenticated;


-- Fin del archivo. Si copiaste hasta acá, está completo.
