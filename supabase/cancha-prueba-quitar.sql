-- Saca la cancha de prueba y todos sus turnos. Pegalo en Supabase → SQL Editor → Run.
delete from public.turnos where comercio_id = 'cancha';
delete from public.bloqueos where comercio_id = 'cancha';
update public.perfiles set comercio_id = null where comercio_id = 'cancha';
delete from public.metricas where comercio_id = 'cancha';
delete from public.anuncios where comercio_id = 'cancha';
delete from public.cobros where comercio_id = 'cancha';
delete from public.comercios where id = 'cancha';

-- Fin del archivo. Si copiaste hasta acá, está completo.
