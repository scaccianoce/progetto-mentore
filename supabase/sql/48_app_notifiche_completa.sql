create or replace function public.app_notifica_messaggio_aggiorna(p_id uuid, p_valori jsonb)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.notifiche_puo_gestire() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  update public.notifiche_messaggi set titolo = coalesce(p_valori->>'titolo', titolo), messaggio = coalesce(p_valori->>'messaggio', messaggio),
    destinatari_configurazione = coalesce(p_valori->'destinatari_configurazione', destinatari_configurazione),
    programmata_per = case when p_valori ? 'programmata_per' then (p_valori->>'programmata_per')::timestamptz else programmata_per end,
    invia_push = coalesce((p_valori->>'invia_push')::boolean, invia_push), invia_email = coalesce((p_valori->>'invia_email')::boolean, invia_email),
    stato = case when p_valori ? 'stato' then (p_valori->>'stato')::public.notifiche_stato_messaggio else stato end, updated_at = now()
    where id = p_id;
end; $$;

create or replace function public.app_notifica_messaggio_elimina(p_id uuid) returns void language plpgsql security definer set search_path = public as $$
begin if not public.notifiche_puo_gestire() then raise exception 'Operazione non autorizzata'; end if; delete from public.notifiche_messaggi where id = p_id; end; $$;
create or replace function public.app_notifica_destinatari_elimina(p_messaggio_id uuid) returns void language plpgsql security definer set search_path = public as $$
begin if not public.notifiche_puo_gestire() then raise exception 'Operazione non autorizzata'; end if; delete from public.notifiche_destinatari where messaggio_id = p_messaggio_id; end; $$;

create or replace function public.app_notifica_regola_salva(p_id uuid, p_valori jsonb) returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not public.notifiche_puo_gestire() then raise exception 'Operazione non autorizzata'; end if;
  if p_id is null then
    insert into public.notifiche_regole(codice, descrizione, attiva, tipo_attivazione, tabella, campo_data, offset_giorni, destinatari, configurazione, titolo_template, messaggio_template, invia_push, invia_email)
    values (p_valori->>'codice', p_valori->>'descrizione', coalesce((p_valori->>'attiva')::boolean,true), (p_valori->>'tipo_attivazione')::public.notifiche_tipo_attivazione, p_valori->>'tabella', p_valori->>'campo_data', coalesce((p_valori->>'offset_giorni')::integer,0), (p_valori->>'destinatari')::public.notifiche_tipo_destinatari, coalesce(p_valori->'configurazione','{}'::jsonb), p_valori->>'titolo_template', p_valori->>'messaggio_template', coalesce((p_valori->>'invia_push')::boolean,true), coalesce((p_valori->>'invia_email')::boolean,false)) returning id into v_id;
  else
    update public.notifiche_regole set descrizione=p_valori->>'descrizione', attiva=coalesce((p_valori->>'attiva')::boolean,attiva), configurazione=coalesce(p_valori->'configurazione',configurazione), titolo_template=p_valori->>'titolo_template', messaggio_template=p_valori->>'messaggio_template', invia_push=coalesce((p_valori->>'invia_push')::boolean,invia_push), invia_email=coalesce((p_valori->>'invia_email')::boolean,invia_email), updated_at=now() where id=p_id returning id into v_id;
  end if;
  return v_id;
end; $$;

grant execute on function public.app_notifica_messaggio_aggiorna(uuid,jsonb), public.app_notifica_messaggio_elimina(uuid), public.app_notifica_destinatari_elimina(uuid), public.app_notifica_regola_salva(uuid,jsonb) to authenticated;
