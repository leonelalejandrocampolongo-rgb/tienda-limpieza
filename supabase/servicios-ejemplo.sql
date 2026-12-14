-- Servicios de ejemplo de AcáNomás (los mismos de la demo). Correlo después de turnos.sql.
-- Pasa la Peluquería Estilo a "servicio" con turnos online y suma tres profesionales.
-- Se puede correr más de una vez.
update public.comercios set tipo = 'servicio', plan = 'completo', pago = 'mensual', rubro = 'Belleza y estética',
  descripcion = 'Cortes, color y peinados. Reservá tu turno online.',
  servicios = '[{"id":"cdama","n":"Corte dama","dur":45,"precio":9000,"mod":"local"},{"id":"ccab","n":"Corte caballero","dur":30,"precio":6000,"mod":"local"},{"id":"color","n":"Color","dur":90,"precio":18000,"desde":true,"mod":"local"},{"id":"bano","n":"Baño de crema + corte","dur":60,"precio":8000,"mod":"local"}]'::jsonb,
  agenda = '{"paso":15,"anticipacion":1,"dias":21,"confirmar":false}'::jsonb
where id = 'estilo';

insert into public.comercios (id,tipo,nombre,rubro,plan,pago,pago_desde,color,dist,descripcion,whatsapp,direccion,horas,servicios,agenda,orden) values
('matias','servicio','Electricista Matías R.','Hogar y reparaciones','completo','promo',to_char(now(),'YYYY-MM'),'#CA8A04','1,2 km',
 'Electricista matriculado. Instalaciones, reparaciones y revisión de tableros en el barrio.','','Atiende a domicilio',
 '{"lv":[[8,18]],"sab":[[9,13]],"dom":[]}'::jsonb,
 '[{"id":"visita","n":"Visita y presupuesto","dur":60,"precio":8000,"mod":"domicilio"},{"id":"toma","n":"Instalar toma o luminaria","dur":60,"precio":12000,"desde":true,"mod":"domicilio"},{"id":"tablero","n":"Revisión de tablero","dur":120,"precio":20000,"mod":"domicilio"}]'::jsonb,
 '{"paso":60,"anticipacion":3,"dias":14,"confirmar":false}'::jsonb, 20),
('paula','servicio','Lic. Paula Gómez · Psicóloga','Salud','completo','semestral',to_char(now(),'YYYY-MM'),'#9333EA','800 m',
 'Psicología clínica para adolescentes y adultos. Atención presencial y online.','','Calle Ejemplo 620, 1.º B',
 '{"lv":[[9,13],[16,20]],"sab":[],"dom":[]}'::jsonb,
 '[{"id":"sesion","n":"Sesión individual","dur":50,"precio":20000,"mod":"local"},{"id":"online","n":"Sesión online (videollamada)","dur":50,"precio":18000,"mod":"online"},{"id":"pareja","n":"Terapia de pareja","dur":60,"precio":26000,"mod":"local"}]'::jsonb,
 '{"paso":60,"anticipacion":24,"dias":30,"confirmar":true,"horas":{"0":[],"1":[[9,13],[16,20]],"2":[],"3":[[16,20]],"4":[[9,13]],"5":[],"6":[]}}'::jsonb, 21),
('ruiz','servicio','Estudio Contable Ruiz','Profesionales','publicidad','trimestral',to_char(now(),'YYYY-MM'),'#1D4ED8','1 km',
 'Monotributo, ganancias y liquidación de sueldos para comercios del barrio.','','Av. Ejemplo 3100',
 '{"lv":[[9,17]],"sab":[],"dom":[]}'::jsonb,
 '[{"id":"mono","n":"Alta o recategorización de monotributo","dur":30,"precio":15000,"mod":"local"},{"id":"gan","n":"Declaración de ganancias","dur":60,"precio":null,"mod":"local"},{"id":"sueldos","n":"Liquidación de sueldos (por mes)","dur":30,"precio":25000,"desde":true,"mod":"online"}]'::jsonb,
 '{}'::jsonb, 22)
on conflict (id) do nothing;

-- Fin del archivo. Si copiaste hasta acá, está completo.
