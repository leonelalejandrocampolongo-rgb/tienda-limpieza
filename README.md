# AcáNomás (prototipo PWA)

Plataforma de comercios de un barrio con publicidad zonal. Antes era la tienda "Limpito" (hoy DistRe), que ahora es uno de los comercios.

- **Vecinos:** buscan comercios y promos, escriben por WhatsApp y, en los comercios con plan Completo, arman un pedido que se envía por WhatsApp.
- **Comercios:** plan Publicidad (ficha + promos) o plan Completo (además tienda online, abono + 6 % de las ventas).
- **Paneles:** `#/panel` (cada comercio ve solo lo suyo) y `#/admin` (solo la administración). Se entra por `#/ingresar` con usuario y contraseña.
- **Administración desde la app:** en `#/admin` hay pestañas para crear y editar comercios y sus productos, pausarlos, cargar anuncios (con lugares libres) y crear usuarios de comercios. Crear usuarios usa la función `supabase/functions/crear-usuario`.
- **Modo demo:** mientras `SUPABASE` esté vacío en `index.html`, todo funciona con datos de ejemplo guardados en el dispositivo y los paneles se abren sin usuario.
- **Base de datos:** la carpeta `supabase/` tiene las tablas, los permisos y el paso a paso (`supabase/LEEME.md`).

## Cómo cambiar datos
Todo está al principio del `<script>` de `index.html`: `PLATAFORMA` (barrio, comisión, precios) y `COMERCIOS` (cada comercio, su plan, WhatsApp, horarios, promos, anuncios y productos).

## Publicar cambios
Cambiá `VERSION` en `sw.js` (por ejemplo `acanomas-v7`) en cada cambio, así los celulares con la app instalada reciben la versión nueva.

## Pendiente
Cobro online con Mercado Pago.
