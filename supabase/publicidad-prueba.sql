-- Publicidad de prueba para ver cómo queda la app con más anuncios.
-- Usa los comercios de ejemplo (datos-ejemplo.sql): si alguno no existe, lo saltea.
-- Se puede correr más de una vez. Para sacarla: publicidad-prueba-quitar.sql

-- 1) Banners del inicio (3 lugares: La Espiga ya tiene uno)
update public.comercios set banner = '{"titulo":"Lavandina 5 L a $3.900","sub":"Solo esta semana · envío gratis desde $30.000"}'::jsonb where id = 'limpito';
update public.comercios set banner = '{"titulo":"Yerba 1 kg + azúcar a $6.500","sub":"Combo del almacén · hasta el sábado"}'::jsonb where id = 'rosita';

-- 2) Destacados en su rubro (aparecen primeros en la lista)
update public.comercios set destacado = true where id in ('espiga','tornillo','tito','patitas','estilo');

-- 3) Promos del barrio
update public.comercios set promos = '[{"badge":"Combo","titulo":"Yerba 1 kg + azúcar a $6.500","cuando":"Hasta el sábado"},{"badge":"-10%","titulo":"Fiambres por kilo","cuando":"Martes y jueves"}]'::jsonb where id = 'rosita';
update public.comercios set promos = '[{"badge":"-15%","titulo":"Pinturas látex 4 L","cuando":"Todo diciembre"},{"badge":"Gratis","titulo":"Copia de llaves con tu compra","cuando":"Compras desde $20.000"}]'::jsonb where id = 'tornillo';
update public.comercios set promos = '[{"badge":"$1.200","titulo":"Kilo de tomate","cuando":"Hoy"},{"badge":"3x2","titulo":"Bananas por kilo","cuando":"Fines de semana"}]'::jsonb where id = 'tito';
update public.comercios set promos = '[{"badge":"-20%","titulo":"Alimento balanceado 15 kg","cuando":"Hasta fin de mes"},{"badge":"Turno","titulo":"Vacunación a domicilio","cuando":"Consultá por WhatsApp"}]'::jsonb where id = 'patitas';
update public.comercios set promos = '[{"badge":"$8.000","titulo":"Baño de crema + corte","cuando":"Martes a jueves"},{"badge":"-25%","titulo":"Color + brushing","cuando":"Con turno previo"}]'::jsonb where id = 'estilo';

-- 4) Anuncios del mes (para la facturación y las estadísticas de cada comercio)
insert into public.anuncios (comercio_id, titulo, espacio, hasta, dias, vistas, clics)
select v.cid, v.titulo, v.espacio, v.hasta, v.dias, v.vistas, v.clics
from (values
  ('limpito',  'Lavandina 5 L a $3.900',          'banner',    '20/12', 0, 1340, 88),
  ('rosita',   'Yerba 1 kg + azúcar a $6.500',    'banner',    '20/12', 0,  980, 57),
  ('tornillo', 'Destacado en Ferretería',         'destacado', '31/12', 0,  610, 33),
  ('tito',     'Destacado en Verdulería',         'destacado', '31/12', 0,  720, 41),
  ('patitas',  'Destacado en Mascotas',           'destacado', '31/12', 0,  430, 22),
  ('estilo',   'Destacado en Belleza',            'destacado', '31/12', 0,  390, 18),
  ('tornillo', 'Pinturas látex 4 L −15 %',        'promo',     null,    4,  350, 21),
  ('patitas',  'Alimento balanceado 15 kg −20 %', 'promo',     null,    3,  280, 17)
) as v(cid, titulo, espacio, hasta, dias, vistas, clics)
where exists (select 1 from public.comercios c where c.id = v.cid)
  and not exists (select 1 from public.anuncios a where a.comercio_id = v.cid and a.titulo = v.titulo and a.mes = to_char(now(), 'YYYY-MM'));

-- Fin del archivo. Si copiaste hasta acá, está completo.
