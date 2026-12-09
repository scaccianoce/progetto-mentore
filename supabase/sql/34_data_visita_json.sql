-- Gestione indipendente delle visite per mentore/senior.
-- I campi data_visita_1..4 restano intatti per compatibilità e storico.

alter table public.mentoraggi
  add column if not exists data_visita jsonb
  not null default '[]'::jsonb;

alter table public.mentoraggi
  drop constraint if exists mentoraggi_data_visita_array_check;

alter table public.mentoraggi
  add constraint mentoraggi_data_visita_array_check
  check (jsonb_typeof(data_visita) = 'array');

comment on column public.mentoraggi.data_visita is
  'Elenco visite: [{data: YYYY-MM-DD, tipo: mentor|senior, user_id: UUID}]';

-- Registra o sostituisce la visita del mentore/senior indicato.
create or replace function public.mentoraggio_visita_salva(
  p_mentoraggio_id uuid,
  p_data date,
  p_mentore_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_actor uuid := auth.uid();
  v_tipo text;
  v_esistente jsonb;
  v_visite jsonb;
begin
  if v_actor is null then
    raise exception 'Utente non autenticato';
  end if;

  select lower(coalesce(mm.tipo::text, 'mentor'))
    into v_tipo
  from public.mentoraggio_mentori mm
  where mm.mentoraggio_id = p_mentoraggio_id
    and mm.mentore_id = p_mentore_id;

  if v_tipo is null then
    raise exception 'Il mentore indicato non è assegnato al mentoraggio';
  end if;

  if v_actor <> p_mentore_id
     and not public.utente_owner_organizer(v_actor) then
    raise exception 'Operazione consentita solo al mentore interessato, owner o organizer';
  end if;

  select data_visita
    into v_esistente
  from public.mentoraggi
  where id = p_mentoraggio_id
  for update;

  if not found then
    raise exception 'Mentoraggio non trovato';
  end if;

  select coalesce(jsonb_agg(item order by item->>'data', item->>'tipo', item->>'user_id'), '[]'::jsonb)
    into v_visite
  from jsonb_array_elements(coalesce(v_esistente, '[]'::jsonb)) item
  where item->>'user_id' <> p_mentore_id::text;

  v_visite := v_visite || jsonb_build_array(
    jsonb_build_object(
      'data', p_data::text,
      'tipo', v_tipo,
      'user_id', p_mentore_id::text
    )
  );

  update public.mentoraggi
  set data_visita = v_visite
  where id = p_mentoraggio_id;

  return v_visite;
end;
$function$;

-- Elimina la visita associata al mentore/senior indicato.
create or replace function public.mentoraggio_visita_elimina(
  p_mentoraggio_id uuid,
  p_mentore_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_actor uuid := auth.uid();
  v_esistente jsonb;
  v_visite jsonb;
begin
  if v_actor is null then
    raise exception 'Utente non autenticato';
  end if;

  if not exists (
    select 1
    from public.mentoraggio_mentori mm
    where mm.mentoraggio_id = p_mentoraggio_id
      and mm.mentore_id = p_mentore_id
  ) then
    raise exception 'Il mentore indicato non è assegnato al mentoraggio';
  end if;

  if v_actor <> p_mentore_id
     and not public.utente_owner_organizer(v_actor) then
    raise exception 'Operazione non autorizzata';
  end if;

  select data_visita into v_esistente
  from public.mentoraggi
  where id = p_mentoraggio_id
  for update;

  if not found then
    raise exception 'Mentoraggio non trovato';
  end if;

  select coalesce(jsonb_agg(item order by item->>'data', item->>'tipo', item->>'user_id'), '[]'::jsonb)
    into v_visite
  from jsonb_array_elements(coalesce(v_esistente, '[]'::jsonb)) item
  where item->>'user_id' <> p_mentore_id::text;

  update public.mentoraggi
  set data_visita = v_visite
  where id = p_mentoraggio_id;

  return v_visite;
end;
$function$;

grant execute on function public.mentoraggio_visita_salva(uuid, date, uuid)
  to authenticated;
grant execute on function public.mentoraggio_visita_elimina(uuid, uuid)
  to authenticated;
