-- =====================================================================
-- AcáNomás: ejemplo de alquiler de cancha (fútbol 5) con turnos online
-- Pegalo en Supabase → SQL Editor → Run. Se puede correr más de una vez.
-- Antes tiene que estar corrido turnos.sql (o barberia-prueba.sql).
-- Para sacarlo: cancha-prueba-quitar.sql
-- =====================================================================

insert into public.comercios (id, tipo, nombre, rubro, plan, pago, pago_desde, color, dist, destacado, descripcion, whatsapp, direccion, horas, promos, servicios, agenda, orden)
values ('cancha', 'servicio', 'Cancha El Potrero', 'Deportes y canchas', 'completo', 'mensual', to_char(now(), 'YYYY-MM'), '#16A34A', '700 m', true,
  'Cancha de fútbol 5 con césped sintético, iluminación y vestuarios. Reservá tu turno online y vení con tu equipo.', '', 'Calle Ejemplo 1500',
  '{"lv":[[16,24]],"sab":[[10,24]],"dom":[[10,22]]}'::jsonb,
  '[{"badge":"-15%","titulo":"Cancha de 16 a 18 h","cuando":"De lunes a viernes"}]'::jsonb,
  '[{"id":"f5-60","n":"Cancha fútbol 5 · 1 hora","dur":60,"precio":32000,"mod":"local"},
    {"id":"f5-90","n":"Cancha fútbol 5 · 1 hora y media","dur":90,"precio":45000,"mod":"local"},
    {"id":"cumple","n":"Cumpleaños: cancha 2 horas + quincho","dur":120,"precio":70000,"mod":"local"}]'::jsonb,
  '{"paso":30,"anticipacion":1,"dias":14,"confirmar":false}'::jsonb,
  6)
on conflict (id) do update set tipo = excluded.tipo, nombre = excluded.nombre, rubro = excluded.rubro, plan = excluded.plan, activo = true,
  servicios = excluded.servicios, agenda = excluded.agenda, horas = excluded.horas, promos = excluded.promos;

-- ---------- Turnos de ejemplo: de hace 3 días a dentro de 7 ----------
delete from public.turnos where comercio_id = 'cancha' and telefono like '11 4100-%';
do $$
declare
  hoy date := (now() at time zone 'America/Argentina/Buenos_Aires')::date;
  d date; i int; h int; k int := 0; dow int; s int; v_estado text;
  horas int[] := array[960, 1080, 1200, 1290];       -- 16:00, 18:00, 20:00, 21:30
  servs text[][] := array[['f5-60','Cancha fútbol 5 · 1 hora','60','32000'],['f5-90','Cancha fútbol 5 · 1 hora y media','90','45000'],
                          ['cumple','Cumpleaños: cancha 2 horas + quincho','120','70000']];
  nombres text[] := array['Los Pibes de los jueves','Martín G.','Oficina Sur','Lucas P.','Nico R.','Facu M.','Equipo Madero FC','Santi L.','Diego A.','Cumple de Tomi'];
begin
  for i in -3..7 loop
    d := hoy + i; dow := extract(dow from d);
    for h in 1..4 loop
      continue when (h + i) % 4 = 0;                   -- deja horarios libres
      continue when dow = 0 and h = 4;                 -- el domingo cierra a las 22
      k := k + 1;
      s := case when h = 1 and k % 4 = 0 then 3 else 1 + (k % 2) end;
      v_estado := case when i < 0 then (case when k % 8 = 0 then 'ausente' else 'realizado' end)
                       when i = 0 and horas[h] < extract(hour from now() at time zone 'America/Argentina/Buenos_Aires') * 60 then 'realizado'
                       else (case when k % 3 = 0 then 'pendiente' else 'confirmado' end) end;
      insert into public.turnos (comercio_id, servicio_id, servicio, fecha, inicio, dur, precio, cliente, telefono, modalidad, estado, origen, creado)
      values ('cancha', servs[s][1], servs[s][2], d, horas[h], servs[s][3]::int, servs[s][4]::numeric,
              case when s = 3 then 'Cumple de Tomi' else nombres[1 + (k % 10)] end,
              '11 4100-' || lpad(k::text, 4, '0'), 'local', v_estado, case when k % 5 = 0 then 'manual' else 'app' end,
              greatest(date_trunc('month', now()), (d - 2)::timestamp + interval '12 hours'));
    end loop;
  end loop;
end $$;

-- Fin del archivo. Si copiaste hasta acá, está completo.
