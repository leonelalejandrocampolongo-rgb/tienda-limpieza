-- =====================================================================
-- AcáNomás: cargo de $4.000 por turno según quién canceló
-- Correlo una vez en Supabase (SQL Editor). Se puede volver a correr.
--  - Cliente canceló desde la app: no paga.
--  - Cliente no vino, o el profesional canceló: paga.
--  - La administración puede anular el cargo de un turno.
-- =====================================================================
alter table public.turnos add column if not exists cancelado_por text check (cancelado_por in ('cliente','comercio','admin'));
alter table public.turnos add column if not exists sin_cargo boolean not null default false;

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

create or replace function public.cancelar_turno(p_id text, p_token text) returns boolean
language plpgsql security definer set search_path = public as $$
begin
  update turnos set estado = 'cancelado', cancelado_por = 'cliente'
   where id = p_id and token::text = p_token and estado in ('pendiente','confirmado')
     and fecha >= (now() at time zone 'America/Argentina/Buenos_Aires')::date;
  return found;
end $$;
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
