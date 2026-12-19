-- CRUD centralizzato dei template e delle domande dei questionari.

create or replace function public.app_questionario_template_salva(
  p_id uuid, p_titolo text, p_destinatario text, p_descrizione text, p_attivo boolean
) returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not public.utente_owner_organizer() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  if nullif(trim(p_titolo), '') is null then raise exception 'Titolo obbligatorio'; end if;
  if p_id is null then
    insert into public.questionari_template(titolo, destinatario, descrizione, attivo, created_by)
    values (trim(p_titolo), p_destinatario::public.questionario_destinatario,
      nullif(trim(p_descrizione), ''), coalesce(p_attivo, true), auth.uid()) returning id into v_id;
  else
    update public.questionari_template set titolo = trim(p_titolo),
      destinatario = p_destinatario::public.questionario_destinatario,
      descrizione = nullif(trim(p_descrizione), ''), attivo = coalesce(p_attivo, true), updated_at = now()
      where id = p_id returning id into v_id;
    if not found then raise exception 'Template non trovato'; end if;
  end if;
  return v_id;
end; $$;

create or replace function public.app_questionario_domanda_salva(
  p_id uuid, p_template_id uuid, p_ordine integer, p_testo text,
  p_tipo text, p_obbligatoria boolean, p_opzioni jsonb
) returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not public.utente_owner_organizer() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  if nullif(trim(p_testo), '') is null then raise exception 'Testo della domanda obbligatorio'; end if;
  if p_id is null then
    insert into public.questionari_domande(template_id, ordine, testo, tipo, obbligatoria, opzioni)
    values (p_template_id, p_ordine, trim(p_testo), p_tipo::public.questionario_tipo_domanda,
      coalesce(p_obbligatoria, false), p_opzioni) returning id into v_id;
  else
    update public.questionari_domande set testo = trim(p_testo), tipo = p_tipo::public.questionario_tipo_domanda,
      obbligatoria = coalesce(p_obbligatoria, false), opzioni = p_opzioni where id = p_id returning id into v_id;
    if not found then raise exception 'Domanda non trovata'; end if;
  end if;
  return v_id;
end; $$;

create or replace function public.app_questionario_domanda_elimina(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.utente_owner_organizer() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  delete from public.questionari_domande where id = p_id;
  if not found then raise exception 'Domanda non trovata'; end if;
end; $$;

create or replace function public.app_questionario_domanda_riordina(
  p_domanda_id uuid, p_altra_id uuid, p_ordine_temporaneo integer,
  p_ordine_domanda integer, p_ordine_altra integer
) returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.utente_owner_organizer() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  update public.questionari_domande set ordine = p_ordine_temporaneo where id = p_domanda_id;
  update public.questionari_domande set ordine = p_ordine_domanda where id = p_domanda_id;
  update public.questionari_domande set ordine = p_ordine_altra where id = p_altra_id;
end; $$;

grant execute on function public.app_questionario_template_salva(uuid,text,text,text,boolean),
  public.app_questionario_domanda_salva(uuid,uuid,integer,text,text,boolean,jsonb),
  public.app_questionario_domanda_elimina(uuid),
  public.app_questionario_domanda_riordina(uuid,uuid,integer,integer,integer) to authenticated;
