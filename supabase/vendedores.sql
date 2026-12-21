-- =====================================================================
-- AcáNomás: vendedores (área comercial) y sus comisiones
-- Pegá todo este archivo en Supabase → SQL Editor → New query → Run.
-- Se puede correr más de una vez.
-- =====================================================================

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
