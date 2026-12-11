# Conectar Cerquita a Supabase (paso a paso)

1. **Crear el proyecto:** entrá a supabase.com, creá una cuenta y un proyecto nuevo (región São Paulo, la más cercana). Guardá la contraseña de la base de datos en un lugar seguro.
2. **Crear las tablas:** en el proyecto, abrí **SQL Editor → New query**, pegá todo el archivo `schema.sql` y tocá **Run**.
3. **Cargar los comercios de ejemplo (opcional):** otra query nueva con todo `datos-ejemplo.sql` → **Run**. Después los podés editar o borrar en **Table Editor**.
4. **Crear tu usuario de administrador:** **Authentication → Users → Add user → Create new user**, con tu email y una contraseña larga, y marcá **Auto Confirm User**. Después, en SQL Editor, corré (con tu email):

   ```sql
   update public.perfiles set rol = 'admin' where email = 'TU-EMAIL';
   ```

5. **Pasar los datos de conexión:** en **Project Settings → API** copiá la **Project URL** y la clave **anon public**. Esas dos van en `index.html`, en `const SUPABASE = { url: '', anonKey: '' }`. La clave **service_role** no se comparte ni se pone en la página, nunca.
6. **Dirección de la app:** en **Authentication → URL Configuration**, poné en **Site URL** la dirección de la app (`https://leonelalejandrocampolongo-rgb.github.io/tienda-limpieza/`), así funcionan los emails de "Olvidé mi contraseña".

## Dar de alta un comercio
1. Cargá el comercio en **Table Editor → comercios** (y sus productos en **productos** si tiene plan Completo).
2. Creá su usuario en **Authentication → Users → Add user** (email y contraseña, con "Auto Confirm User").
3. Entrá a la app en `#/ingresar` con tu usuario de administrador y, en **Usuarios**, asignale su comercio.

Cada comercio ve solo sus pedidos, sus anuncios y su factura, y puede cambiar sus precios y pausar productos. Solo el administrador ve el panel de la plataforma y marca los cobros.
