-- Saca la barbería de prueba y todos sus turnos. Pegalo en Supabase → SQL Editor → Run.
delete from public.turnos where comercio_id = 'barberia';
delete from public.bloqueos where comercio_id = 'barberia';
update public.perfiles set comercio_id = null where comercio_id = 'barberia';
delete from public.metricas where comercio_id = 'barberia';
delete from public.anuncios where comercio_id = 'barberia';
delete from public.cobros where comercio_id = 'barberia';
delete from public.comercios where id = 'barberia';

-- Fin del archivo. Si copiaste hasta acá, está completo.
