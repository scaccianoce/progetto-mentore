-- Permette più visite per lo stesso mentore/senior.
-- Ogni nuova visita riceve un id JSON univoco.

create or replace function public.mentoraggio_visita_aggiungi(
  p_mentoraggio_id uuid, p_data date, p_mentore_id uuid
) returns jsonb language plpgsql security definer set search_path = public as $$
declare v_actor uuid := auth.uid(); v_tipo text; v_visite jsonb;
begin
  if v_actor is null then raise exception 'Utente non autenticato'; end if;
  select lower(coalesce(tipo::text, 'mentor')) into v_tipo
  from public.mentoraggio_mentori where mentoraggio_id = p_mentoraggio_id and mentore_id = p_mentore_id;
  if v_tipo is null then raise exception 'Il mentore indicato non è assegnato al mentoraggio'; end if;
  if v_actor <> p_mentore_id and not public.utente_owner_organizer(v_actor) then
    raise exception 'Operazione non autorizzata';
  end if;
  update public.mentoraggi
  set data_visita = coalesce(data_visita, '[]'::jsonb) || jsonb_build_array(jsonb_build_object(
    'id', gen_random_uuid()::text, 'data', p_data::text, 'tipo', v_tipo, 'user_id', p_mentore_id::text
  ))
  where id = p_mentoraggio_id returning data_visita into v_visite;
  if v_visite is null then raise exception 'Mentoraggio non trovato'; end if;
  return v_visite;
end; $$;

create or replace function public.mentoraggio_visita_elimina_id(
  p_mentoraggio_id uuid, p_visita_id text
) returns jsonb language plpgsql security definer set search_path = public as $$
declare v_actor uuid := auth.uid(); v_visite jsonb; v_user_id uuid;
begin
  if v_actor is null then raise exception 'Utente non autenticato'; end if;
  select (e->>'user_id')::uuid into v_user_id
  from public.mentoraggi m, jsonb_array_elements(coalesce(m.data_visita, '[]'::jsonb)) e
  where m.id = p_mentoraggio_id and e->>'id' = p_visita_id limit 1;
  if v_user_id is null then raise exception 'Visita non trovata'; end if;
  if v_actor <> v_user_id and not public.utente_owner_organizer(v_actor) then raise exception 'Operazione non autorizzata'; end if;
  update public.mentoraggi m set data_visita = (
    select coalesce(jsonb_agg(e order by e->>'data', e->>'tipo', e->>'user_id'), '[]'::jsonb)
    from jsonb_array_elements(coalesce(m.data_visita, '[]'::jsonb)) e where e->>'id' <> p_visita_id
  ) where m.id = p_mentoraggio_id returning data_visita into v_visite;
  return v_visite;
end; $$;

grant execute on function public.mentoraggio_visita_aggiungi(uuid, date, uuid),
  public.mentoraggio_visita_elimina_id(uuid, text) to authenticated;
