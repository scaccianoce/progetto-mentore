-- Centralizzazione Insegnamenti e Database generico.

create or replace function public.app_insegnamento_salva(
  p_id uuid, p_valori jsonb
) returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not public.utente_owner_organizer() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  if nullif(trim(p_valori->>'insegnamento'), '') is null then raise exception 'Nome insegnamento obbligatorio'; end if;
  if nullif(trim(p_valori->>'docente_id'), '') is null then raise exception 'Docente obbligatorio'; end if;
  if p_id is null then
    insert into public.insegnamenti(docente_id, insegnamento)
    values ((p_valori->>'docente_id')::uuid, trim(p_valori->>'insegnamento')) returning id into v_id;
  else
    update public.insegnamenti set docente_id = (p_valori->>'docente_id')::uuid,
      insegnamento = trim(p_valori->>'insegnamento') where id = p_id returning id into v_id;
  end if;
  if v_id is null then raise exception 'Insegnamento non trovato'; end if;
  return v_id;
end; $$;

create or replace function public.app_mentoraggio_crea(
  p_insegnamento_id uuid, p_anno_accademico text
) returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not public.utente_owner_organizer() then raise exception 'Operazione non autorizzata' using errcode = '42501'; end if;
  if nullif(trim(p_anno_accademico), '') is null then raise exception 'Anno accademico obbligatorio'; end if;
  insert into public.mentoraggi(insegnamento_id, anno_accademico)
  values (p_insegnamento_id, trim(p_anno_accademico)) returning id into v_id;
  return v_id;
exception when unique_violation then
  raise exception 'Esiste già un mentoraggio per questo insegnamento nell’anno accademico indicato';
end; $$;

create or replace function public.app_database_inserisci(p_tabella text, p_valori jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_result jsonb;
begin
  if not exists (select 1 from public.app_database_tabelle_ammesse() x where x.nome = p_tabella) then raise exception 'Tabella non autorizzata'; end if;
  execute format('insert into public.%I select * from jsonb_populate_record(null::public.%I, $1) returning to_jsonb(%I)', p_tabella, p_tabella, p_tabella)
    into v_result using p_valori;
  return v_result;
end; $$;

create or replace function public.app_database_aggiorna(p_tabella text, p_valori jsonb, p_chiave jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_result jsonb; v_set text; v_where text; v_all jsonb := coalesce(p_chiave, '{}'::jsonb) || coalesce(p_valori, '{}'::jsonb);
begin
  if not exists (select 1 from public.app_database_tabelle_ammesse() x where x.nome = p_tabella) then raise exception 'Tabella non autorizzata'; end if;
  select string_agg(format('t.%I = src.%I', k, k), ', ' order by k) into v_set
    from jsonb_object_keys(coalesce(p_valori, '{}'::jsonb)) k
    where exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = p_tabella and c.column_name = k);
  select string_agg(format('t.%I = src.%I', k, k), ' and ' order by k) into v_where
    from jsonb_object_keys(coalesce(p_chiave, '{}'::jsonb)) k
    where exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = p_tabella and c.column_name = k);
  if v_set is null or v_where is null then raise exception 'Dati di aggiornamento non validi'; end if;
  execute format('update public.%I t set %s from jsonb_populate_record(null::public.%I, $1) src where %s returning to_jsonb(t)', p_tabella, v_set, p_tabella, v_where)
    into v_result using v_all;
  return v_result;
end; $$;

create or replace function public.app_database_elimina(p_tabella text, p_chiave jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare v_where text;
begin
  if not exists (select 1 from public.app_database_tabelle_ammesse() x where x.nome = p_tabella) then raise exception 'Tabella non autorizzata'; end if;
  select string_agg(format('t.%I = src.%I', k, k), ' and ' order by k) into v_where
    from jsonb_object_keys(coalesce(p_chiave, '{}'::jsonb)) k
    where exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = p_tabella and c.column_name = k);
  if v_where is null then raise exception 'Chiave non valida'; end if;
  execute format('delete from public.%I t using jsonb_populate_record(null::public.%I, $1) src where %s', p_tabella, p_tabella, v_where) using p_chiave;
end; $$;

grant execute on function public.app_insegnamento_salva(uuid,jsonb), public.app_mentoraggio_crea(uuid,text),
  public.app_database_inserisci(text,jsonb), public.app_database_aggiorna(text,jsonb,jsonb),
  public.app_database_elimina(text,jsonb) to authenticated;
