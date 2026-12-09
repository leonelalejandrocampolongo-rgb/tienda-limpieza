# Tienda de limpieza (prototipo PWA)

Tienda online de artículos de limpieza: catálogo con categorías y buscador, carrito con descuento mayorista y pedido por WhatsApp. Se instala en el celular como app (PWA) y abre sin conexión.

Nombre, productos, precios, WhatsApp y dirección son de ejemplo.

## Archivos
- `index.html`: la tienda (productos en el array `P`, número de WhatsApp en `WA`).
- `manifest.webmanifest`: nombre, colores e íconos de la app.
- `sw.js`: funcionamiento sin conexión. Subí `VERSION` cada vez que publiques cambios.
- `icons/`: íconos de la app.

## Publicar en GitHub Pages
Settings → Pages → Source: *Deploy from a branch* → rama `main`, carpeta `/ (root)`.
Queda en `https://<usuario>.github.io/tienda-limpieza/`.

## Probar en local
```bash
python3 -m http.server 8000
```
y abrir http://localhost:8000
