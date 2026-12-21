-- =====================================================================
-- AcáNomás: barbería de prueba con turnos de ejemplo
-- Pegá todo este archivo en Supabase → SQL Editor → New query → Run.
-- Incluye la activación de turnos (turnos.sql), así que alcanza con correr solo este.
-- Se puede correr más de una vez: vuelve a cargar los turnos de ejemplo de esta semana.
-- Para sacarla: barberia-prueba-quitar.sql
-- =====================================================================

-- Pendientes de versiones anteriores (no pasa nada si ya estaban)
alter table public.comercios add column if not exists pago text;
alter table public.comercios add column if not exists pago_desde text;
alter table public.pedidos alter column id set default ('AN-' || nextval('public.pedido_seq'));
update public.comercios set nombre = 'DistRe' where id = 'limpito' and nombre = 'Limpito';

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


-- ---------- La barbería ----------
insert into public.comercios (id, tipo, nombre, rubro, plan, pago, pago_desde, color, dist, destacado, descripcion, whatsapp, direccion, horas, promos, servicios, agenda, orden)
values ('barberia', 'servicio', 'Barbería El Corte', 'Belleza y estética', 'completo', 'promo', to_char(now(), 'YYYY-MM'), '#1F2937', '350 m', true,
  'Cortes clásicos y modernos, barba y afeitado con navaja. Pedí tu turno online y no esperes.', '', 'Av. Ejemplo 1780',
  '{"lv":[[10,20]],"sab":[[9,19]],"dom":[]}'::jsonb,
  '[{"badge":"-20%","titulo":"Corte + barba a $8.000","cuando":"Martes y miércoles"}]'::jsonb,
  '[{"id":"corte","n":"Corte","dur":30,"precio":7000,"mod":"local"},
    {"id":"cortebarba","n":"Corte + barba","dur":45,"precio":10000,"mod":"local"},
    {"id":"barba","n":"Arreglo de barba","dur":20,"precio":4500,"mod":"local"},
    {"id":"nino","n":"Corte niño (hasta 12 años)","dur":30,"precio":5500,"mod":"local"},
    {"id":"navaja","n":"Afeitado clásico con navaja","dur":30,"precio":6000,"mod":"local"},
    {"id":"color","n":"Color o platinado","dur":90,"precio":18000,"desde":true,"mod":"local"}]'::jsonb,
  '{"paso":15,"anticipacion":1,"dias":21,"confirmar":false,
    "horas":{"0":[],"1":[],"2":[[10,20]],"3":[[10,20]],"4":[[10,20]],"5":[[10,21]],"6":[[9,19]]}}'::jsonb,
  5)
on conflict (id) do update set tipo = excluded.tipo, plan = excluded.plan, activo = true, servicios = excluded.servicios, agenda = excluded.agenda, horas = excluded.horas;

-- ---------- Turnos de ejemplo: de hace 4 días a dentro de 7 ----------
delete from public.turnos where comercio_id = 'barberia' and telefono like '11 4000-%';
delete from public.bloqueos where comercio_id = 'barberia' and motivo = 'Capacitación (ejemplo)';
do $$
declare
  hoy date := (now() at time zone 'America/Argentina/Buenos_Aires')::date;
  d date; i int; k int := 0; dow int;
  horas int[] := array[600, 660, 735, 840, 960, 1050, 1125];
  servs text[][] := array[['corte','Corte','30','7000'],['cortebarba','Corte + barba','45','10000'],['barba','Arreglo de barba','20','4500'],
                          ['nino','Corte niño (hasta 12 años)','30','5500'],['navaja','Afeitado clásico con navaja','30','6000'],['corte','Corte','30','7000']];
  nombres text[] := array['Martín G.','Lucas P.','Nico R.','Facu M.','Santi L.','Diego A.','Tomás B.','Pablo S.','Joaquín T.','Raúl F.','Bruno C.','Matías V.'];
  s int; v_estado text;
begin
  for i in -4..7 loop
    d := hoy + i; dow := extract(dow from d);
    continue when dow in (0, 1);                       -- domingo y lunes no atiende
    if i = 5 then                                      -- un día bloqueado de ejemplo
      insert into public.bloqueos (comercio_id, fecha, motivo) values ('barberia', d, 'Capacitación (ejemplo)');
      continue;
    end if;
    for h in 1..array_length(horas, 1) loop
      continue when (h + i) % 3 = 0;                   -- deja horarios libres
      k := k + 1; s := 1 + (k % 6);
      v_estado := case when i < 0 then (case when k % 7 = 0 then 'ausente' when k % 9 = 0 then 'cancelado' else 'realizado' end)
                       when i = 0 and horas[h] < extract(hour from now() at time zone 'America/Argentina/Buenos_Aires') * 60 then 'realizado'
                       else (case when k % 3 = 0 then 'pendiente' else 'confirmado' end) end;
      insert into public.turnos (comercio_id, servicio_id, servicio, fecha, inicio, dur, precio, cliente, telefono, modalidad, estado, origen, creado)
      values ('barberia', servs[s][1], servs[s][2], d, horas[h], servs[s][3]::int, servs[s][4]::numeric, nombres[1 + (k % 12)],
              '11 4000-' || lpad(k::text, 4, '0'), 'local', v_estado, case when k % 5 = 0 then 'manual' else 'app' end,
              greatest(date_trunc('month', now()), (d - 2)::timestamp + interval '12 hours'));
    end loop;
  end loop;
end $$;

-- Fin del archivo. Si copiaste hasta acá, está completo.
