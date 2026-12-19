-- Ultime RPC per profilo, partecipazione annuale e controllo partecipanti.

create or replace function public.app_profilo_partecipazione_aggiorna(
  p_anno text, p_valori jsonb
) returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Utente non autenticato'; end if;
  update public.partecipazioni_annuali set preferenza_periodo_mentore = case when p_valori ? 'preferenza_periodo_mentore' then (p_valori->>'preferenza_periodo_mentore')::public.preferenza_periodo_mentore_enum else preferenza_periodo_mentore end,
    note_attivita_mentore = case when p_valori ? 'note_attivita_mentore' then p_valori->>'note_attivita_mentore' else note_attivita_mentore end,
    solo_mentore = case when p_valori ? 'solo_mentore' then (p_valori->>'solo_mentore')::boolean else solo_mentore end,
    valutazione_mentori_precedenti = case when p_valori ? 'valutazione_mentori_precedenti' then (p_valori->>'valutazione_mentori_precedenti')::smallint else valutazione_mentori_precedenti end,
    cambiare_mentore = case when p_valori ? 'cambiare_mentore' then (p_valori->>'cambiare_mentore')::boolean else cambiare_mentore end,
    cambiare_mentee_seguiti = case when p_valori ? 'cambiare_mentee_seguiti' then p_valori->>'cambiare_mentee_seguiti' else cambiare_mentee_seguiti end,
    disponibile_mentoring_esami = case when p_valori ? 'disponibile_mentoring_esami' then (p_valori->>'disponibile_mentoring_esami')::boolean else disponibile_mentoring_esami end,
    segnalazioni_suggerimenti = case when p_valori ? 'segnalazioni_suggerimenti' then p_valori->>'segnalazioni_suggerimenti' else segnalazioni_suggerimenti end,
    note_sui_mentori = case when p_valori ? 'note_sui_mentori' then p_valori->>'note_sui_mentori' else note_sui_mentori end,
    aggiornato_da = auth.uid(), updated_at = now()
    where user_id = auth.uid() and anno_accademico = p_anno;
  if not found then raise exception 'Partecipazione annuale non trovata'; end if;
end; $$;

create or replace function public.app_profilo_aggiorna_completo(p_valori jsonb)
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

grant execute on function public.app_profilo_partecipazione_aggiorna(text,jsonb), public.app_profilo_aggiorna_completo(jsonb) to authenticated;
