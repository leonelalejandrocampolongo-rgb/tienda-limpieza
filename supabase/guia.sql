-- =====================================================================
-- AcáNomás: avisos de la Guía del barrio
-- Pegá todo este archivo en Supabase → SQL Editor → New query → Run.
-- Se puede correr más de una vez.
-- =====================================================================

-- Aviso de cada comercio en la guía: {"img": "url de la imagen", "tam": "completa|media|cuarto|octavo"}
alter table public.comercios add column if not exists guia jsonb;

-- Carpeta pública donde se guardan las imágenes de los avisos.
insert into storage.buckets (id, name, public)
values ('guia', 'guia', true)
on conflict (id) do update set public = true;

-- Solo la administración sube, cambia o borra avisos. Todos los pueden ver.
drop policy if exists "guia admin sube" on storage.objects;
create policy "guia admin sube" on storage.objects for insert to authenticated
  with check (bucket_id = 'guia' and public.es_admin());
drop policy if exists "guia admin cambia" on storage.objects;
create policy "guia admin cambia" on storage.objects for update to authenticated
  using (bucket_id = 'guia' and public.es_admin()) with check (bucket_id = 'guia' and public.es_admin());
drop policy if exists "guia admin borra" on storage.objects;
create policy "guia admin borra" on storage.objects for delete to authenticated
  using (bucket_id = 'guia' and public.es_admin());
drop policy if exists "guia admin lista" on storage.objects;
create policy "guia admin lista" on storage.objects for select to authenticated
  using (bucket_id = 'guia' and public.es_admin());

-- Fin del archivo. Si copiaste hasta acá, está completo.
