-- Centralizzazione ultime scritture pubbliche di Eventi e Partecipanti.

create or replace function public.app_evento_locandina(p_id uuid, p_url text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.utente_owner_organizer() then raise exception 'Operazione non autorizzata'; end if;
  update public.eventi set locandina_url = nullif(trim(p_url), '') where id = p_id;
end; $$;

create or replace function public.app_questionario_evento_salva(
  p_id uuid, p_evento_id uuid, p_template_id uuid, p_titolo text
) returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not public.utente_owner_organizer() then raise exception 'Operazione non autorizzata'; end if;
  if p_id is null then
    insert into public.questionari(template_id, titolo, provider, evento_id, aperto, created_by)
    values (p_template_id, trim(p_titolo), 'interno'::public.questionario_provider, p_evento_id, true, auth.uid()) returning id into v_id;
  else
    update public.questionari set template_id = p_template_id, titolo = trim(p_titolo) where id = p_id returning id into v_id;
  end if;
  return v_id;
end; $$;

create or replace function public.app_partecipante_anagrafica(p_user_id uuid, p_valori jsonb)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.utente_owner_organizer() then raise exception 'Operazione non autorizzata'; end if;
  update public.anagrafica set nome = case when p_valori ? 'nome' then p_valori->>'nome' else nome end,
    cognome = case when p_valori ? 'cognome' then p_valori->>'cognome' else cognome end,
    cellulare = case when p_valori ? 'cellulare' then p_valori->>'cellulare' else cellulare end,
    cod_ssd = case when p_valori ? 'cod_ssd' then p_valori->>'cod_ssd' else cod_ssd end
    where user_id = p_user_id;
end; $$;

create or replace function public.app_partecipante_riservati(p_user_id uuid, p_attivo boolean, p_note text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.utente_owner_organizer() then raise exception 'Operazione non autorizzata'; end if;
  insert into public.anagrafica_riservata(user_id, attivo, note_storiche)
  values (p_user_id, p_attivo, p_note)
  on conflict (user_id) do update set attivo = excluded.attivo, note_storiche = excluded.note_storiche;
end; $$;

grant execute on function public.app_evento_locandina(uuid,text), public.app_questionario_evento_salva(uuid,uuid,uuid,text),
  public.app_partecipante_anagrafica(uuid,jsonb), public.app_partecipante_riservati(uuid,boolean,text) to authenticated;
