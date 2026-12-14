-- Saca la publicidad de prueba de publicidad-prueba.sql y deja los comercios de ejemplo como estaban.
update public.comercios set banner = null where id in ('limpito','rosita');
update public.comercios set destacado = false where id in ('tornillo','tito','patitas','estilo');
update public.comercios set promos = '[]'::jsonb where id in ('tornillo','patitas');
update public.comercios set promos = '[{"badge":"3x2","titulo":"Gaseosas 2,25 L","cuando":"Fines de semana"}]'::jsonb where id = 'rosita';
update public.comercios set promos = '[{"badge":"Hoy","titulo":"Kilo de tomate $1.200","cuando":"Promo del día"}]'::jsonb where id = 'tito';
update public.comercios set promos = '[{"badge":"Nuevo","titulo":"Baño de crema + corte $8.000","cuando":"De lunes a miércoles"}]'::jsonb where id = 'estilo';
delete from public.anuncios where (comercio_id, titulo) in (
  ('limpito','Lavandina 5 L a $3.900'), ('rosita','Yerba 1 kg + azúcar a $6.500'),
  ('tornillo','Destacado en Ferretería'), ('tito','Destacado en Verdulería'),
  ('patitas','Destacado en Mascotas'), ('estilo','Destacado en Belleza'),
  ('tornillo','Pinturas látex 4 L −15 %'), ('patitas','Alimento balanceado 15 kg −20 %'));

-- Fin del archivo. Si copiaste hasta acá, está completo.
