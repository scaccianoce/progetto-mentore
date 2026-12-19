-- Autorizzazioni Storage. Upload, sostituzione e cancellazione restano
-- consentiti soltanto a owner/organizer; la lettura passa da URL firmati.

drop policy if exists app_schede_sintesi_select on storage.objects;
create policy app_schede_sintesi_select on storage.objects for select to authenticated
  using (bucket_id = 'schede-sintesi' and (public.utente_owner_organizer() or (storage.foldername(name))[1] = auth.uid()::text));

drop policy if exists app_schede_sintesi_insert on storage.objects;
create policy app_schede_sintesi_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'schede-sintesi' and public.utente_owner_organizer());

drop policy if exists app_schede_sintesi_update on storage.objects;
create policy app_schede_sintesi_update on storage.objects for update to authenticated
  using (bucket_id = 'schede-sintesi' and public.utente_owner_organizer())
  with check (bucket_id = 'schede-sintesi' and public.utente_owner_organizer());

drop policy if exists app_schede_sintesi_delete on storage.objects;
create policy app_schede_sintesi_delete on storage.objects for delete to authenticated
  using (bucket_id = 'schede-sintesi' and public.utente_owner_organizer());
