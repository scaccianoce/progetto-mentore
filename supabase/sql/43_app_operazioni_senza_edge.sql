-- Operazioni applicative centralizzate senza necessità di Edge Function.

create or replace function public.app_anno_crea(
  p_codice text, p_data_inizio date, p_data_fine date
) returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.utente_owner_organizer() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  if nullif(trim(p_codice), '') is null then raise exception 'Codice anno obbligatorio'; end if;
  insert into public.anni_accademici(codice, data_inizio, data_fine, stato, corrente)
  values (trim(p_codice), p_data_inizio, p_data_fine, 'preparazione', false);
end; $$;

create or replace function public.app_anno_stato(p_codice text, p_stato text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.utente_owner_organizer() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  if p_stato not in ('preparazione', 'attivo', 'chiuso') then raise exception 'Stato non valido'; end if;
  if p_stato = 'attivo' then
    update public.anni_accademici set corrente = false, stato = case when stato = 'attivo' then 'chiuso' else stato end
    where codice <> p_codice and corrente;
  end if;
  update public.anni_accademici set stato = p_stato, corrente = p_stato = 'attivo' where codice = p_codice;
  if not found then raise exception 'Anno accademico non trovato'; end if;
end; $$;

create or replace function public.app_mentoraggio_team_imposta(
  p_mentoraggio_id uuid, p_mentore_id uuid, p_tipo text
) returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.utente_owner_organizer() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  if p_tipo not in ('mentor', 'senior') then raise exception 'Tipo team non valido'; end if;
  insert into public.mentoraggio_mentori(mentoraggio_id, mentore_id, tipo)
  values (p_mentoraggio_id, p_mentore_id, p_tipo::public.tipo_mentore)
  on conflict (mentoraggio_id, mentore_id) do update set tipo = excluded.tipo;
end; $$;

create or replace function public.app_mentoraggio_team_rimuovi(
  p_mentoraggio_id uuid, p_mentore_id uuid
) returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.utente_owner_organizer() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  delete from public.mentoraggio_mentori where mentoraggio_id = p_mentoraggio_id and mentore_id = p_mentore_id;
end; $$;

create or replace function public.app_questionario_invia(
  p_questionario_id uuid, p_risposte jsonb
) returns uuid language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_comp uuid; r record;
begin
  if v_uid is null then raise exception 'Utente non autenticato'; end if;
  if not exists (select 1 from public.questionari where id = p_questionario_id and aperto) then
    raise exception 'Questionario non disponibile';
  end if;
  if exists (select 1 from public.questionari_compilazioni where questionario_id = p_questionario_id and user_id = v_uid) then
    raise exception 'Questionario già compilato';
  end if;
  insert into public.questionari_compilazioni(questionario_id, user_id) values (p_questionario_id, v_uid) returning id into v_comp;
  for r in select * from jsonb_each(coalesce(p_risposte, '{}'::jsonb)) loop
    insert into public.questionari_risposte(compilazione_id, domanda_id, valore)
    values (v_comp, r.key::uuid, r.value);
  end loop;
  return v_comp;
exception when others then
  raise;
end; $$;

create or replace function public.app_questionario_crea_evento(
  p_evento_id uuid, p_template_id uuid, p_titolo text
) returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not public.utente_owner_organizer() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  insert into public.questionari(template_id, titolo, provider, evento_id, aperto, created_by)
  values (p_template_id, trim(p_titolo), 'interno'::public.questionario_provider, p_evento_id, true, auth.uid())
  returning id into v_id;
  return v_id;
end; $$;

create or replace function public.app_risorsa_elimina(p_id uuid)
returns text language plpgsql security definer set search_path = public as $$
declare v_path text;
begin
  if not public.utente_owner_organizer() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  delete from public.risorse_mentoring where id = p_id returning storage_path into v_path;
  if not found then raise exception 'Risorsa non trovata'; end if;
  return v_path;
end; $$;

create or replace function public.app_questionario_pubblico_crea(
  p_mentoraggio_id uuid, p_template_id uuid, p_titolo text
) returns table(id uuid, token_pubblico uuid) language plpgsql security definer set search_path = public as $$
begin
  if not public.utente_owner_organizer() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  return query insert into public.questionari(template_id, titolo, provider, mentoraggio_id, aperto, created_by)
    values (p_template_id, trim(p_titolo), 'pubblico'::public.questionario_provider, p_mentoraggio_id, true, auth.uid())
    returning questionari.id, questionari.token_pubblico;
end; $$;

create or replace function public.app_questionario_pubblico_elimina(p_id uuid)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_mentoraggio uuid;
begin
  if not public.utente_owner_organizer() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  if exists (select 1 from public.questionari_compilazioni where questionario_id = p_id) then
    raise exception 'Il questionario contiene già risposte';
  end if;
  delete from public.questionari where id = p_id returning mentoraggio_id into v_mentoraggio;
  if not found then raise exception 'Questionario non trovato'; end if;
  return v_mentoraggio;
end; $$;

grant execute on function public.app_anno_crea(text,date,date), public.app_anno_stato(text,text),
  public.app_mentoraggio_team_imposta(uuid,uuid,text), public.app_mentoraggio_team_rimuovi(uuid,uuid),
  public.app_questionario_invia(uuid,jsonb), public.app_questionario_crea_evento(uuid,uuid,text),
  public.app_risorsa_elimina(uuid), public.app_questionario_pubblico_crea(uuid,uuid,text),
  public.app_questionario_pubblico_elimina(uuid) to authenticated;
