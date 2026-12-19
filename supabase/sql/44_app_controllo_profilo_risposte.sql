-- Ultime operazioni applicative centralizzate senza nuova Edge Function.

create or replace function public.app_controllo_insegnamento_modifica(
  p_insegnamento_id uuid, p_valori jsonb
) returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.utente_owner_organizer() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  update public.insegnamenti set semestre = case when p_valori ? 'semestre' then (p_valori->>'semestre')::public.semestre_erogazione else semestre end,
    cfu = case when p_valori ? 'cfu' then (p_valori->>'cfu')::numeric else cfu end,
    ore = case when p_valori ? 'ore' then (p_valori->>'ore')::integer else ore end,
    cds = case when p_valori ? 'cds' then p_valori->>'cds' else cds end
    where id = p_insegnamento_id;
  if not found then raise exception 'Insegnamento non trovato'; end if;
end; $$;

create or replace function public.app_partecipazione_annuale_aggiorna(
  p_anno text, p_stato text, p_note text
) returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Utente non autenticato'; end if;
  update public.partecipazioni_annuali set stato = p_stato, note = p_note, aggiornato_da = auth.uid(), updated_at = now()
    where user_id = auth.uid() and anno_accademico = p_anno;
  if not found then raise exception 'Partecipazione annuale non trovata'; end if;
end; $$;

create or replace function public.app_profilo_aggiorna(p_valori jsonb)
returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Utente non autenticato'; end if;
  update public.anagrafica set nome = case when p_valori ? 'nome' then p_valori->>'nome' else nome end,
    cognome = case when p_valori ? 'cognome' then p_valori->>'cognome' else cognome end,
    cellulare = case when p_valori ? 'cellulare' then p_valori->>'cellulare' else cellulare end,
    cod_ssd = case when p_valori ? 'cod_ssd' then p_valori->>'cod_ssd' else cod_ssd end
    where user_id = auth.uid();
  if not found then raise exception 'Profilo non trovato'; end if;
end; $$;

create or replace function public.app_risorsa_crea(p_valori jsonb)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not public.utente_owner_organizer() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  insert into public.risorse_mentoring(titolo, descrizione, categoria, anno_accademico, storage_path, nome_file, dimensione_bytes, ordine)
  values (trim(p_valori->>'titolo'), p_valori->>'descrizione', trim(p_valori->>'categoria'), p_valori->>'anno_accademico',
    p_valori->>'storage_path', p_valori->>'nome_file', (p_valori->>'dimensione_bytes')::bigint,
    coalesce((p_valori->>'ordine')::integer, 100)) returning id into v_id;
  return v_id;
end; $$;

create or replace function public.app_questionario_risposte_evento(
  p_questionario_id uuid, p_risposte jsonb
) returns uuid language plpgsql security definer set search_path = public as $$
declare v_comp uuid; r record;
begin
  if auth.uid() is null then raise exception 'Utente non autenticato'; end if;
  if exists (select 1 from public.questionari_compilazioni where questionario_id = p_questionario_id and user_id = auth.uid()) then
    raise exception 'Questionario già compilato';
  end if;
  insert into public.questionari_compilazioni(questionario_id, user_id) values (p_questionario_id, auth.uid()) returning id into v_comp;
  for r in select * from jsonb_each(coalesce(p_risposte, '{}'::jsonb)) loop
    insert into public.questionari_risposte(compilazione_id, domanda_id, valore) values (v_comp, r.key::uuid, r.value);
  end loop;
  return v_comp;
end; $$;

grant execute on function public.app_controllo_insegnamento_modifica(uuid,jsonb),
  public.app_partecipazione_annuale_aggiorna(text,text,text), public.app_profilo_aggiorna(jsonb),
  public.app_risorsa_crea(jsonb), public.app_questionario_risposte_evento(uuid,jsonb) to authenticated;
