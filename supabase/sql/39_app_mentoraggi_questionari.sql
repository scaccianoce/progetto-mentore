-- Controlli e riepiloghi dei mentoraggi/questionari centralizzati nel DB.

create or replace function public.app_mentoraggio_controlli(p_mentoraggio_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_actor uuid := auth.uid(); v_m public.mentoraggi; v_assoc boolean;
begin
  if v_actor is null then raise exception 'Utente non autenticato'; end if;
  select * into v_m from public.mentoraggi where id = p_mentoraggio_id;
  if not found then raise exception 'Mentoraggio non trovato'; end if;
  v_assoc := public.mentoraggio_utente_associato(p_mentoraggio_id, v_actor);
  if not v_assoc and not public.utente_owner_organizer(v_actor) then raise exception 'Operazione non autorizzata'; end if;
  return jsonb_build_object(
    'mentoraggio_id', p_mentoraggio_id,
    'associato', v_assoc,
    'anno_corrente', public.mentoraggio_anno_corrente(p_mentoraggio_id),
    'puo_modificare', public.mentoraggio_anno_corrente(p_mentoraggio_id),
    'visite', jsonb_array_length(coalesce(v_m.data_visita, '[]'::jsonb)),
    'focus_group_presente', v_m.data_focus_group is not null,
    'incontro_finale_presente', v_m.data_incontro_finale is not null,
    'scheda_sintesi_presente', nullif(v_m.scheda_sintesi_pdf_url, '') is not null
  );
end; $$;

create or replace function public.app_questionario_riepilogo(p_mentoraggio_id uuid)
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', q.id, 'titolo', q.titolo, 'tipo', s.tipo, 'stato', s.stato,
    'opzioni', (select count(*) from public.sondaggi_mentoraggio_opzioni o where o.sondaggio_id = s.id),
    'risposte', (select count(*) from public.sondaggi_mentoraggio_risposte r
      join public.sondaggi_mentoraggio_opzioni o on o.id = r.opzione_id where o.sondaggio_id = s.id)
  )), '[]'::jsonb)
  from public.sondaggi_mentoraggio s
  left join public.questionari q on q.mentoraggio_id = s.mentoraggio_id
  where s.mentoraggio_id = p_mentoraggio_id
    and (public.mentoraggio_utente_associato(p_mentoraggio_id, auth.uid())
      or public.utente_owner_organizer(auth.uid()));
$$;

grant execute on function public.app_mentoraggio_controlli(uuid), public.app_questionario_riepilogo(uuid) to authenticated;
