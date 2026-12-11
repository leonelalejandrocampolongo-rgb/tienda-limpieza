// Función de Supabase "crear-usuario": la usa el panel de administración de Cerquita
// para crear el usuario de un comercio y para cambiarle la contraseña.
// Solo funciona si quien la llama es administrador. La clave service_role la pone Supabase
// automáticamente en el servidor: nunca está en la página.
import { createClient } from 'npm:@supabase/supabase-js@2';

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, 'Content-Type': 'application/json' } });

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  try {
    const url = Deno.env.get('SUPABASE_URL')!;
    const anon = Deno.env.get('SUPABASE_ANON_KEY')!;
    const service = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
    const comoUsuario = createClient(url, anon, { global: { headers: { Authorization: req.headers.get('Authorization') ?? '' } } });
    const { data: esAdmin, error: e0 } = await comoUsuario.rpc('es_admin');
    if (e0 || esAdmin !== true) return json({ error: 'Solo la administración puede hacer esto' }, 403);

    const { accion, email, password, comercio_id, id } = await req.json();
    if (!password || String(password).length < 8) return json({ error: 'La contraseña tiene que tener al menos 8 caracteres' }, 400);
    const admin = createClient(url, service, { auth: { persistSession: false } });

    if (accion === 'crear') {
      if (!email) return json({ error: 'Falta el email' }, 400);
      const { data, error } = await admin.auth.admin.createUser({ email: String(email).trim(), password, email_confirm: true });
      if (error) return json({ error: /already/i.test(error.message) ? 'Ya existe un usuario con ese email' : error.message }, 400);
      await admin.from('perfiles').upsert({ id: data.user.id, email: data.user.email, rol: 'comercio', comercio_id: comercio_id || null });
      return json({ id: data.user.id });
    }
    if (accion === 'clave') {
      const { data: p } = await admin.from('perfiles').select('rol').eq('id', id).maybeSingle();
      if (!p || p.rol === 'admin') return json({ error: 'Solo se puede cambiar la contraseña de un comercio' }, 400);
      const { error } = await admin.auth.admin.updateUserById(id, { password });
      if (error) return json({ error: error.message }, 400);
      return json({ ok: true });
    }
    return json({ error: 'Acción desconocida' }, 400);
  } catch (e) {
    return json({ error: String(e) }, 500);
  }
});
