create or replace function public.app_database_tabelle_ammesse()
returns table(nome text) language sql stable security definer set search_path = public as $$
  select v.nome from (values
    ('news'), ('eventi'), ('house_of_mentore'),
    ('anni_accademici'), ('risorse_mentoring')
  ) as v(nome)
  where public.utente_owner_organizer(auth.uid());
$$;

revoke all on function public.app_database_tabelle_ammesse() from public, anon;
grant execute on function public.app_database_tabelle_ammesse() to authenticated;
