# Conectar AcáNomás a Supabase (paso a paso)

1. **Crear el proyecto:** entrá a supabase.com, creá una cuenta y un proyecto nuevo (región São Paulo, la más cercana). Guardá la contraseña de la base de datos en un lugar seguro.
2. **Crear las tablas:** en el proyecto, abrí **SQL Editor → New query**, pegá todo el archivo `schema.sql` y tocá **Run**.
3. **Cargar los comercios de ejemplo (opcional):** otra query nueva con todo `datos-ejemplo.sql` → **Run**. Después los podés editar o borrar en **Table Editor**.
4. **Crear tu usuario de administrador:** **Authentication → Users → Add user → Create new user**, con tu email y una contraseña larga, y marcá **Auto Confirm User**. Después, en SQL Editor, corré (con tu email):

   ```sql
   update public.perfiles set rol = 'admin' where email = 'TU-EMAIL';
   ```

5. **Pasar los datos de conexión:** en **Project Settings → API** copiá la **Project URL** y la clave **anon public**. Esas dos van en `index.html`, en `const SUPABASE = { url: '', anonKey: '' }`. La clave **service_role** no se comparte ni se pone en la página, nunca.
6. **Función para crear usuarios desde tu panel:** en **Edge Functions → Deploy a new function → Via Editor**, poné de nombre `crear-usuario`, borrá el código de ejemplo, pegá todo `functions/crear-usuario/index.ts` y tocá **Deploy**.
7. **Que nadie se registre solo:** en **Authentication → Sign In / Providers**, desactivá **Allow new users to sign up**. Los usuarios los creás vos desde el panel.
8. **Dirección de la app:** en **Authentication → URL Configuration**, poné en **Site URL** la dirección de la app (`https://leonelalejandrocampolongo-rgb.github.io/tienda-limpieza/`), así funcionan los emails de "Olvidé mi contraseña".

## Dar de alta un comercio (todo desde la app)
Entrá a la app en **Comercios → Ingresar a mi panel** con tu usuario de administrador:
1. **Comercios → + Nuevo comercio:** cargás nombre, rubro, plan, WhatsApp, horarios, envío y promos. Si tiene plan Completo, después le cargás los productos.
2. **Anuncios:** cargás los espacios que te compró (banner, destacado, promo del día). Se muestran en la app al momento.
3. **Usuarios → Crear usuario:** email, contraseña inicial y su comercio. Le pasás los datos por WhatsApp.

Para dar de baja un comercio, tocá **Pausar**: deja de verse, pero sus datos quedan.

Cada comercio ve solo sus pedidos, sus anuncios y su factura, y puede cambiar sus precios y pausar productos. Solo el administrador ve el panel de la plataforma y marca los cobros.

## Servicios y turnos

Si tu base de datos ya estaba creada antes de esta función, activala una sola vez:

1. **SQL Editor → New query**, pegá todo `turnos.sql` y tocá **Run**. (Las instalaciones nuevas ya lo traen dentro de `schema.sql`.)
2. **Servicios de ejemplo (opcional):** otra query con `servicios-ejemplo.sql` → **Run**. Pasa la Peluquería Estilo a servicio con turnos y suma un electricista, una psicóloga y un estudio contable.

Para dar de alta un profesional: **Comercios → + Nuevo comercio**, en **Tipo** elegí **Servicio / profesional** y un rubro de la lista "Servicios". Con plan **Completo** los vecinos reservan turno online; con plan **Publicidad** solo ven la lista de servicios y le escriben por WhatsApp.

Cada turno pedido por la app paga el 6 % del precio del servicio (aunque después se cancele). Los que el profesional carga a mano y los servicios "a convenir" no pagan. Se suma a su factura del mes.

El profesional maneja todo desde su panel: confirma, cancela y marca "vino / no vino", carga turnos que le piden por teléfono, bloquea días u horarios, y edita sus servicios (duración, precio, dónde atiende) y sus días y horarios de turnos.

## Vendedores (área comercial)

1. Corré `vendedores.sql` en el SQL Editor.
2. En la app: **Administración → Vendedores → Nuevo vendedor** (nombre y código, por ejemplo `juan`).
3. Para que entre a su panel: **Usuarios → Crear usuario** y en la columna de asignación elegí **Vendedor: Juan**.
4. Su link es `…/tienda-limpieza/?v=juan#/comercios`. Los pedidos de alta que llegan por ese link quedan asignados a él.
5. Las comisiones se cambian en `PLATAFORMA.vendedores` (index.html) y se ganan cuando el comercio paga.
