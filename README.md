# Cerquita (prototipo PWA)

Plataforma de comercios de un barrio con publicidad zonal. Antes era la tienda "Limpito", que ahora es uno de los comercios.

- **Vecinos:** buscan comercios y promos, escriben por WhatsApp y, en los comercios con plan Completo, arman un pedido que se envía por WhatsApp.
- **Comercios:** plan Publicidad (ficha + promos) o plan Completo (además tienda online, abono + 8 % de las ventas).
- **Paneles (demo):** `#/panel` (panel del comercio) y `#/admin` (panel de la plataforma). Los datos son de ejemplo y se guardan solo en el dispositivo.

## Cómo cambiar datos
Todo está al principio del `<script>` de `index.html`: `PLATAFORMA` (barrio, comisión, precios) y `COMERCIOS` (cada comercio, su plan, WhatsApp, horarios, promos, anuncios y productos).

## Publicar cambios
Cambiá `VERSION` en `sw.js` (por ejemplo `cerquita-v2`) en cada cambio, así los celulares con la app instalada reciben la versión nueva.

## Pendiente para la versión real
Base de datos compartida (por ejemplo Supabase) para que pedidos, cobros y paneles se vean desde cualquier dispositivo, inicio de sesión para comercios y administración, y cobro con Mercado Pago.
