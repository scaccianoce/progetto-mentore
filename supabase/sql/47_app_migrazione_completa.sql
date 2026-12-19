-- ==========================================================================
-- CONSOLIDAMENTO OPERAZIONI APPLICATIVE RESIDUE
--
-- Questo file raccoglie le RPC ancora mancanti. Non crea Edge Function:
-- le operazioni riguardano dati pubblici e autorizzazioni RLS/RPC.
-- Le operazioni Admin Auth restano in backoffice-user-admin.
-- ==========================================================================

begin;

-- EVENTI --------------------------------------------------------------------
create or replace function public.app_evento_iscrizione(p_evento_id uuid, p_iscritto boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Utente non autenticato'; end if;
  if p_iscritto then
    insert into public.partecipazioni_eventi(evento_id, partecipante_id)
    values (p_evento_id, auth.uid()) on conflict (evento_id, partecipante_id) do nothing;
  else
    delete from public.partecipazioni_eventi
    where evento_id = p_evento_id and partecipante_id = auth.uid();
  end if;
end; $$;

create or replace function public.app_evento_presenza(
  p_evento_id uuid, p_partecipante_id uuid, p_presente boolean
) returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.utente_owner_organizer() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  update public.partecipazioni_eventi set presente = p_presente,
    presente_impostato_da = auth.uid(), presente_impostato_at = now()
    where evento_id = p_evento_id and partecipante_id = p_partecipante_id;
end; $$;

-- HOUSE OF MENTORE ----------------------------------------------------------
create or replace function public.app_house_iscrizione(
  p_evento_id uuid, p_opzione_id uuid, p_iscritto boolean
) returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Utente non autenticato'; end if;
  if p_iscritto then
    insert into public.partecipazioni_house_of_mentore(evento_id, partecipante_id, opzione_id)
    values (p_evento_id, auth.uid(), p_opzione_id)
    on conflict (evento_id, partecipante_id) do update set opzione_id = excluded.opzione_id;
  else
    delete from public.partecipazioni_house_of_mentore
    where evento_id = p_evento_id and partecipante_id = auth.uid();
  end if;
end; $$;

create or replace function public.app_house_presenza(
  p_evento_id uuid, p_partecipante_id uuid, p_presente boolean
) returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.utente_owner_organizer() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  update public.partecipazioni_house_of_mentore set presente = p_presente
    where evento_id = p_evento_id and partecipante_id = p_partecipante_id;
end; $$;

create or replace function public.app_house_opzione_salva(
  p_id uuid, p_evento_id uuid, p_descrizione text, p_ordine integer
) returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not public.utente_owner_organizer() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  if p_id is null then
    insert into public.house_of_mentore_opzioni(evento_id, descrizione, ordine_visualizzazione)
    values (p_evento_id, trim(p_descrizione), coalesce(p_ordine, 0)) returning id into v_id;
  else
    update public.house_of_mentore_opzioni set descrizione = trim(p_descrizione), ordine_visualizzazione = coalesce(p_ordine, 0)
      where id = p_id returning id into v_id;
  end if;
  if v_id is null then raise exception 'Opzione House non trovata'; end if;
  return v_id;
end; $$;

create or replace function public.app_house_opzione_elimina(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.utente_owner_organizer() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  delete from public.house_of_mentore_opzioni where id = p_id;
end; $$;

-- INSEGNAMENTI E MENTORAGGI -------------------------------------------------
create or replace function public.app_insegnamento_elimina(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.utente_owner_organizer() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  delete from public.insegnamenti where id = p_id;
end; $$;

create or replace function public.app_mentoraggio_elimina(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.utente_owner_organizer() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  delete from public.mentoraggi where id = p_id;
end; $$;

-- NOTIFICHE E QUESTIONARI ---------------------------------------------------
create or replace function public.app_notifica_regola_attiva(p_id uuid, p_attiva boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.utente_owner_organizer() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  update public.notifiche_regole set attiva = p_attiva, updated_at = now() where id = p_id;
end; $$;

create or replace function public.app_notifica_regola_elimina(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.utente_owner_organizer() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  delete from public.notifiche_regole where id = p_id;
end; $$;

create or replace function public.app_questionario_evento_elimina(p_id uuid)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_evento uuid;
begin
  if not public.utente_owner_organizer() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  if exists (select 1 from public.questionari_compilazioni where questionario_id = p_id) then
    raise exception 'Il questionario contiene già compilazioni';
  end if;
  delete from public.questionari where id = p_id returning evento_id into v_evento;
  return v_evento;
end; $$;

grant execute on function public.app_evento_iscrizione(uuid,boolean),
  public.app_evento_presenza(uuid,uuid,boolean), public.app_house_iscrizione(uuid,uuid,boolean),
  public.app_house_presenza(uuid,uuid,boolean),
  public.app_house_opzione_salva(uuid,uuid,text,integer), public.app_house_opzione_elimina(uuid),
  public.app_insegnamento_elimina(uuid), public.app_mentoraggio_elimina(uuid),
  public.app_notifica_regola_attiva(uuid,boolean), public.app_notifica_regola_elimina(uuid),
  public.app_questionario_evento_elimina(uuid) to authenticated;

commit;
