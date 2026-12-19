-- API RPC per la creazione di notifiche manuali.
-- L'invio effettivo resta alle Edge Function send-email e send-notifiche-push.

create or replace function public.app_notifica_manuale_crea(
  p_anno_accademico text,
  p_titolo text,
  p_messaggio text,
  p_destinatari public.notifiche_tipo_destinatari,
  p_configurazione jsonb default '{}'::jsonb,
  p_programmata_per timestamptz default null,
  p_invia_push boolean default true,
  p_invia_email boolean default false
) returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not public.notifiche_puo_gestire() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  if nullif(trim(p_titolo), '') is null or nullif(trim(p_messaggio), '') is null then
    raise exception 'Titolo e messaggio sono obbligatori';
  end if;
  insert into public.notifiche_messaggi(
    anno_accademico, titolo, messaggio, destinatari, destinatari_configurazione,
    programmata_per, invia_push, invia_email, creata_da, stato
  ) values (
    p_anno_accademico, trim(p_titolo), trim(p_messaggio), p_destinatari,
    coalesce(p_configurazione, '{}'::jsonb), p_programmata_per,
    coalesce(p_invia_push, true), coalesce(p_invia_email, false), auth.uid(),
    case when p_programmata_per is null then 'da_inviare'::public.notifiche_stato_messaggio else 'programmato'::public.notifiche_stato_messaggio end
  ) returning id into v_id;
  perform public.notifiche_genera_destinatari(v_id);
  return v_id;
end; $$;

revoke all on function public.app_notifica_manuale_crea(text,text,text,public.notifiche_tipo_destinatari,jsonb,timestamptz,boolean,boolean) from public, anon;
grant execute on function public.app_notifica_manuale_crea(text,text,text,public.notifiche_tipo_destinatari,jsonb,timestamptz,boolean,boolean) to authenticated;
