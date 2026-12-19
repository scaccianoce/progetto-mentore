-- API applicativa centralizzata per ruoli e CRUD dei contenuti.
-- Le Edge Function non sono necessarie per queste operazioni: il client
-- chiama direttamente le RPC, mentre RLS e queste verifiche proteggono i dati.

create or replace function public.app_puo_gestire_contenuti()
returns boolean language sql stable security definer set search_path = public as $$
  select public.utente_owner_organizer(auth.uid());
$$;

revoke all on function public.app_puo_gestire_contenuti() from public, anon;
grant execute on function public.app_puo_gestire_contenuti() to authenticated;

create or replace function public.app_news_crea(p_valori jsonb)
returns public.news language plpgsql security definer set search_path = public as $$
declare v public.news;
begin
  if not public.app_puo_gestire_contenuti() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  insert into public.news(titolo, testo, data_pubblicazione, attiva)
  values (nullif(trim(p_valori->>'titolo'), ''), p_valori->>'testo',
          coalesce((p_valori->>'data_pubblicazione')::timestamp, now()),
          coalesce((p_valori->>'attiva')::boolean, true)) returning * into v;
  return v;
end; $$;

create or replace function public.app_news_modifica(p_id bigint, p_valori jsonb)
returns public.news language plpgsql security definer set search_path = public as $$
declare v public.news;
begin
  if not public.app_puo_gestire_contenuti() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  update public.news set titolo = coalesce(nullif(trim(p_valori->>'titolo'), ''), titolo),
    testo = case when p_valori ? 'testo' then p_valori->>'testo' else testo end,
    data_pubblicazione = case when p_valori ? 'data_pubblicazione' then (p_valori->>'data_pubblicazione')::timestamp else data_pubblicazione end,
    attiva = case when p_valori ? 'attiva' then (p_valori->>'attiva')::boolean else attiva end,
    updated_at = now() where id = p_id returning * into v;
  if not found then raise exception 'News non trovata'; end if;
  return v;
end; $$;

create or replace function public.app_news_elimina(p_id bigint)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.app_puo_gestire_contenuti() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  delete from public.news where id = p_id;
  if not found then raise exception 'News non trovata'; end if;
end; $$;

create or replace function public.app_evento_elimina(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.app_puo_gestire_contenuti() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  delete from public.eventi where id = p_id;
  if not found then raise exception 'Evento non trovato'; end if;
end; $$;

create or replace function public.app_evento_crea(p_valori jsonb)
returns public.eventi language plpgsql security definer set search_path = public as $$
declare v public.eventi;
begin
  if not public.app_puo_gestire_contenuti() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  insert into public.eventi(titolo, anno_accademico, luogo, data_evento, tipologia, descrizione, modalita,
    relatori, moderatori, note_organizzative, locandina_url, data_apertura_iscrizioni, data_chiusura_iscrizioni, attiva)
  values (nullif(trim(p_valori->>'titolo'), ''), p_valori->>'anno_accademico', p_valori->>'luogo',
    (p_valori->>'data_evento')::date, (p_valori->>'tipologia')::public.tipologia_evento,
    p_valori->>'descrizione', (p_valori->>'modalita')::public.modalita_svolgimento,
    p_valori->>'relatori', p_valori->>'moderatori', p_valori->>'note_organizzative', p_valori->>'locandina_url',
    (p_valori->>'data_apertura_iscrizioni')::date, (p_valori->>'data_chiusura_iscrizioni')::date,
    coalesce((p_valori->>'attiva')::boolean, true)) returning * into v;
  return v;
end; $$;

create or replace function public.app_evento_modifica(p_id uuid, p_valori jsonb)
returns public.eventi language plpgsql security definer set search_path = public as $$
declare v public.eventi;
begin
  if not public.app_puo_gestire_contenuti() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  update public.eventi set titolo = coalesce(nullif(trim(p_valori->>'titolo'), ''), titolo),
    luogo = case when p_valori ? 'luogo' then p_valori->>'luogo' else luogo end,
    data_evento = case when p_valori ? 'data_evento' then (p_valori->>'data_evento')::date else data_evento end,
    descrizione = case when p_valori ? 'descrizione' then p_valori->>'descrizione' else descrizione end,
    relatori = case when p_valori ? 'relatori' then p_valori->>'relatori' else relatori end,
    moderatori = case when p_valori ? 'moderatori' then p_valori->>'moderatori' else moderatori end,
    note_organizzative = case when p_valori ? 'note_organizzative' then p_valori->>'note_organizzative' else note_organizzative end,
    locandina_url = case when p_valori ? 'locandina_url' then p_valori->>'locandina_url' else locandina_url end,
    attiva = case when p_valori ? 'attiva' then (p_valori->>'attiva')::boolean else attiva end
    where id = p_id returning * into v;
  if not found then raise exception 'Evento non trovato'; end if;
  return v;
end; $$;

create or replace function public.app_house_elimina(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.app_puo_gestire_contenuti() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  delete from public.house_of_mentore where id = p_id;
  if not found then raise exception 'House of Mentore non trovata'; end if;
end; $$;

create or replace function public.app_house_crea(p_valori jsonb)
returns public.house_of_mentore language plpgsql security definer set search_path = public as $$
declare v public.house_of_mentore;
begin
  if not public.app_puo_gestire_contenuti() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  insert into public.house_of_mentore(titolo, descrizione, anno_accademico, data_evento, luogo, locandina_url, iscrizioni_aperte)
  values (nullif(trim(p_valori->>'titolo'), ''), p_valori->>'descrizione', p_valori->>'anno_accademico',
    (p_valori->>'data_evento')::date, p_valori->>'luogo', p_valori->>'locandina_url',
    coalesce((p_valori->>'iscrizioni_aperte')::boolean, false)) returning * into v;
  return v;
end; $$;

create or replace function public.app_house_modifica(p_id uuid, p_valori jsonb)
returns public.house_of_mentore language plpgsql security definer set search_path = public as $$
declare v public.house_of_mentore;
begin
  if not public.app_puo_gestire_contenuti() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  update public.house_of_mentore set titolo = coalesce(nullif(trim(p_valori->>'titolo'), ''), titolo),
    descrizione = case when p_valori ? 'descrizione' then p_valori->>'descrizione' else descrizione end,
    data_evento = case when p_valori ? 'data_evento' then (p_valori->>'data_evento')::date else data_evento end,
    luogo = case when p_valori ? 'luogo' then p_valori->>'luogo' else luogo end,
    locandina_url = case when p_valori ? 'locandina_url' then p_valori->>'locandina_url' else locandina_url end,
    iscrizioni_aperte = case when p_valori ? 'iscrizioni_aperte' then (p_valori->>'iscrizioni_aperte')::boolean else iscrizioni_aperte end,
    updated_at = now() where id = p_id returning * into v;
  if not found then raise exception 'House of Mentore non trovata'; end if;
  return v;
end; $$;

grant execute on function public.app_news_crea(jsonb), public.app_news_modifica(bigint,jsonb),
  public.app_news_elimina(bigint), public.app_evento_crea(jsonb), public.app_evento_modifica(uuid,jsonb),
  public.app_evento_elimina(uuid), public.app_house_crea(jsonb), public.app_house_modifica(uuid,jsonb),
  public.app_house_elimina(uuid)
  to authenticated;
