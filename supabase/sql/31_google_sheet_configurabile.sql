-- ============================================================================
-- 31 - CONFIGURAZIONE DINAMICA GOOGLE SHEET
-- La sorgente autorizzata e' una allow-list statica; le mappature sono
-- conservate in JSONB. I secret sono conservati in Vault.
-- ============================================================================

create table if not exists public.google_sheet_configurazioni (
  id uuid primary key default gen_random_uuid(),
  nome text not null,
  script_url text not null,
  sheet_url text not null,
  secret_vault_id uuid not null,
  sorgente_view text not null,
  campo_id text not null,
  campo_email text not null,
  mappature jsonb not null default '[]'::jsonb,
  attiva boolean not null default false,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint google_sheet_configurazioni_mappature_array
    check (jsonb_typeof(mappature) = 'array')
);

create unique index if not exists google_sheet_una_config_attiva_sorgente
  on public.google_sheet_configurazioni (sorgente_view)
  where attiva;

alter table public.google_sheet_configurazioni enable row level security;

revoke all on table public.google_sheet_configurazioni from public, anon, authenticated;
grant all on table public.google_sheet_configurazioni to service_role;

create or replace function public.google_sheet_sorgenti_elenco()
returns jsonb
language plpgsql
stable security definer
set search_path to 'public', 'pg_catalog'
as $function$
begin
  if not public.app_owner(auth.uid()) then
    raise exception 'Operazione riservata al proprietario';
  end if;

  return coalesce((
    select jsonb_agg(
      jsonb_build_object(
        'nome_view', s.nome_view,
        'descrizione', s.descrizione,
        'campo_id_default', s.campo_id_default,
        'campo_email_default', s.campo_email_default,
        'campi', coalesce((
          select jsonb_agg(c.column_name order by c.ordinal_position)
          from information_schema.columns c
          where c.table_schema = 'public'
            and c.table_name = s.nome_view
        ), '[]'::jsonb)
      ) order by s.nome_view
    )
    from (
      values (
        'mentoraggi_google_sheet'::text,
        'Mentoraggi collegati al docente tramite email UniPa'::text,
        'mentoraggio_id'::text,
        'email_unipa'::text
      )
    ) as s(nome_view, descrizione, campo_id_default, campo_email_default)
  ), '[]'::jsonb);
end;
$function$;

create or replace function public.google_sheet_configurazioni_elenco()
returns jsonb
language plpgsql
stable security definer
set search_path to 'public'
as $function$
begin
  if not public.app_owner(auth.uid()) then
    raise exception 'Operazione riservata al proprietario';
  end if;

  return coalesce((
    select jsonb_agg(
      jsonb_build_object(
        'id', c.id,
        'nome', c.nome,
        'script_url', c.script_url,
        'sheet_url', c.sheet_url,
        'sorgente_view', c.sorgente_view,
        'campo_id', c.campo_id,
        'campo_email', c.campo_email,
        'attiva', c.attiva,
        'secret_configurato', c.secret_vault_id is not null,
        'updated_at', c.updated_at,
        'mappature', c.mappature
      ) order by c.nome
    )
    from public.google_sheet_configurazioni c
  ), '[]'::jsonb);
end;
$function$;

create or replace function public.google_sheet_configurazione_salva(
  p_id uuid,
  p_nome text,
  p_script_url text,
  p_sheet_url text,
  p_secret text,
  p_sorgente_view text,
  p_campo_id text,
  p_campo_email text,
  p_attiva boolean,
  p_mappature jsonb
)
returns uuid
language plpgsql
security definer
set search_path to 'public', 'vault', 'pg_catalog'
as $function$
declare
  v_id uuid := coalesce(p_id, gen_random_uuid());
  v_secret_id uuid;
  v_mappa jsonb;
  v_ordine integer := 0;
  v_campo_sorgente text;
  v_colonna_google text;
  v_campi_sorgente text[] := ARRAY[]::text[];
  v_colonne_google text[] := ARRAY[]::text[];
  v_mappature_normalizzate jsonb := '[]'::jsonb;
begin
  if not public.app_owner(auth.uid()) then
    raise exception 'Operazione riservata al proprietario';
  end if;

  p_nome := btrim(p_nome);
  p_script_url := btrim(p_script_url);
  p_sheet_url := nullif(btrim(p_sheet_url), '');
  p_secret := nullif(btrim(p_secret), '');
  p_sorgente_view := btrim(p_sorgente_view);
  p_campo_id := btrim(p_campo_id);
  p_campo_email := btrim(p_campo_email);

  if p_nome is null or p_nome = '' then
    raise exception 'Nome obbligatorio';
  end if;
  if p_script_url is null
     or p_script_url !~ '^https://script\.google\.com/' then
    raise exception 'Inserire l URL /exec di Google Apps Script';
  end if;
  if p_sheet_url is null
     or p_sheet_url !~ '^https://docs\.google\.com/spreadsheets/' then
    raise exception 'Inserire un link valido al foglio Google';
  end if;
  if p_sorgente_view is null or p_sorgente_view = ''
     or p_campo_id is null or p_campo_id = ''
     or p_campo_email is null or p_campo_email = '' then
    raise exception 'Sorgente, campo identificativo ed email sono obbligatori';
  end if;
  if p_sorgente_view <> 'mentoraggi_google_sheet' then
    raise exception 'Sorgente non autorizzata';
  end if;
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = p_sorgente_view
      and column_name = p_campo_id
  ) or not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = p_sorgente_view
      and column_name = p_campo_email
  ) then
    raise exception 'Campo identificativo o email non valido';
  end if;
  if jsonb_typeof(coalesce(p_mappature, '[]'::jsonb)) <> 'array' then
    raise exception 'Formato delle corrispondenze non valido';
  end if;
  if jsonb_array_length(coalesce(p_mappature, '[]'::jsonb)) = 0 then
    raise exception 'Aggiungere almeno una corrispondenza';
  end if;

  for v_mappa in select value from jsonb_array_elements(p_mappature)
  loop
    if jsonb_typeof(v_mappa) <> 'object' then
      raise exception 'Formato corrispondenza non valido';
    end if;

    v_campo_sorgente := nullif(btrim(v_mappa->>'campo_sorgente'), '');
    v_colonna_google := nullif(btrim(v_mappa->>'colonna_google'), '');

    if v_campo_sorgente is null then
      raise exception 'Campo sorgente obbligatorio';
    end if;
    if v_colonna_google is null then
      raise exception 'Nome colonna Google obbligatorio';
    end if;
    if v_campo_sorgente = any(v_campi_sorgente) then
      raise exception 'Campo sorgente duplicato: %', v_campo_sorgente;
    end if;
    if v_colonna_google = any(v_colonne_google) then
      raise exception 'Colonna Google duplicata: %', v_colonna_google;
    end if;
    if not exists (
      select 1 from information_schema.columns
      where table_schema = 'public'
        and table_name = p_sorgente_view
        and column_name = v_campo_sorgente
    ) then
      raise exception 'Campo sorgente non valido: %', v_campo_sorgente;
    end if;

    v_campi_sorgente := array_append(v_campi_sorgente, v_campo_sorgente);
    v_colonne_google := array_append(v_colonne_google, v_colonna_google);
    v_mappature_normalizzate := v_mappature_normalizzate || jsonb_build_array(
      jsonb_build_object(
        'campo_sorgente', v_campo_sorgente,
        'colonna_google', v_colonna_google,
        'ordine', v_ordine
      )
    );
    v_ordine := v_ordine + 1;
  end loop;

  select secret_vault_id into v_secret_id
  from public.google_sheet_configurazioni where id = p_id;

  if v_secret_id is null then
    if p_secret is null then raise exception 'Secret obbligatorio'; end if;
    v_secret_id := vault.create_secret(
      p_secret,
      'google_sheet_config_' || v_id::text,
      'Secret Apps Script configurazione ' || p_nome
    );
  elsif p_secret is not null then
    perform vault.update_secret(v_secret_id, p_secret);
  end if;

  insert into public.google_sheet_configurazioni (
    id, nome, script_url, sheet_url, secret_vault_id, sorgente_view,
    campo_id, campo_email, mappature, attiva, created_by
  ) values (
    v_id, p_nome, p_script_url, p_sheet_url, v_secret_id, p_sorgente_view,
    p_campo_id, p_campo_email, v_mappature_normalizzate,
    coalesce(p_attiva, false), auth.uid()
  )
  on conflict (id) do update set
    nome = excluded.nome,
    script_url = excluded.script_url,
    sheet_url = excluded.sheet_url,
    secret_vault_id = excluded.secret_vault_id,
    sorgente_view = excluded.sorgente_view,
    campo_id = excluded.campo_id,
    campo_email = excluded.campo_email,
    mappature = excluded.mappature,
    attiva = excluded.attiva,
    updated_at = now();

  return v_id;
end;
$function$;

create or replace function public.google_sheet_configurazione_elimina(p_id uuid)
returns boolean
language plpgsql
security definer
set search_path to 'public', 'vault'
as $function$
declare
  v_secret_id uuid;
begin
  if not public.app_owner(auth.uid()) then
    raise exception 'Operazione riservata al proprietario';
  end if;
  delete from public.google_sheet_configurazioni
  where id = p_id returning secret_vault_id into v_secret_id;
  if v_secret_id is not null then
    delete from vault.secrets where id = v_secret_id;
    return true;
  end if;
  return false;
end;
$function$;

create or replace function public.google_sheet_configurazione_runtime(
  p_id uuid default null,
  p_sorgente_view text default null
)
returns jsonb
language sql
stable security definer
set search_path to 'public', 'vault'
as $function$
  select jsonb_build_object(
    'id', c.id,
    'script_url', c.script_url,
    'sheet_url', c.sheet_url,
    'script_secret', v.decrypted_secret,
    'sorgente_view', c.sorgente_view,
    'campo_id', c.campo_id,
    'campo_email', c.campo_email,
    'mappature', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'campo_sorgente', m.value->>'campo_sorgente',
          'colonna_google', m.value->>'colonna_google'
        ) order by (m.value->>'ordine')::integer
      ) from jsonb_array_elements(c.mappature) as m(value)
    ), '[]'::jsonb)
  )
  from public.google_sheet_configurazioni c
  join vault.decrypted_secrets v on v.id = c.secret_vault_id
  where c.attiva
    and (p_id is null or c.id = p_id)
    and (p_sorgente_view is null or c.sorgente_view = p_sorgente_view)
  order by c.updated_at desc
  limit 1;
$function$;

revoke all on function public.google_sheet_sorgenti_elenco() from public, anon;
revoke all on function public.google_sheet_configurazioni_elenco() from public, anon;
revoke all on function public.google_sheet_configurazione_salva(uuid,text,text,text,text,text,text,text,boolean,jsonb) from public, anon;
revoke all on function public.google_sheet_configurazione_elimina(uuid) from public, anon;
revoke all on function public.google_sheet_configurazione_runtime(uuid,text) from public, anon, authenticated;

grant execute on function public.google_sheet_sorgenti_elenco() to authenticated;
grant execute on function public.google_sheet_configurazioni_elenco() to authenticated;
grant execute on function public.google_sheet_configurazione_salva(uuid,text,text,text,text,text,text,text,boolean,jsonb) to authenticated;
grant execute on function public.google_sheet_configurazione_elimina(uuid) to authenticated;
grant execute on function public.google_sheet_configurazione_runtime(uuid,text) to service_role;

notify pgrst, 'reload schema';
