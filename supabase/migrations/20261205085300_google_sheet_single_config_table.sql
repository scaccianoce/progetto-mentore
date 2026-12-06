BEGIN;

DO $$
BEGIN
  IF EXISTS (
    SELECT 1
    FROM public.google_sheet_sorgenti
    WHERE nome_view <> 'mentoraggi_google_sheet'
  ) THEN
    RAISE EXCEPTION
      'Sorgenti Google Sheet non previste: migration interrotta senza eliminare dati';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.google_sheet_configurazioni
    WHERE sorgente_view <> 'mentoraggi_google_sheet'
  ) THEN
    RAISE EXCEPTION
      'Configurazioni Google Sheet non previste: migration interrotta senza eliminare dati';
  END IF;
END;
$$;

ALTER TABLE public.google_sheet_configurazioni
  ADD COLUMN mappature jsonb NOT NULL DEFAULT '[]'::jsonb;

UPDATE public.google_sheet_configurazioni c
SET mappature = coalesce((
  SELECT jsonb_agg(
    jsonb_build_object(
      'campo_sorgente', m.campo_sorgente,
      'colonna_google', m.colonna_google,
      'ordine', m.ordine
    )
    ORDER BY m.ordine, m.campo_sorgente
  )
  FROM public.google_sheet_mappature m
  WHERE m.configurazione_id = c.id
), '[]'::jsonb);

ALTER TABLE public.google_sheet_configurazioni
  ADD CONSTRAINT google_sheet_configurazioni_mappature_array
  CHECK (jsonb_typeof(mappature) = 'array');

ALTER TABLE public.google_sheet_configurazioni
  DROP CONSTRAINT IF EXISTS google_sheet_configurazioni_sorgente_view_fkey;

DROP TABLE public.google_sheet_mappature;
DROP TABLE public.google_sheet_sorgenti;

CREATE OR REPLACE FUNCTION public.google_sheet_sorgenti_elenco()
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_catalog'
AS $function$
BEGIN
  IF NOT public.app_owner(auth.uid()) THEN
    RAISE EXCEPTION 'Operazione riservata al proprietario';
  END IF;

  RETURN coalesce((
    SELECT jsonb_agg(
      jsonb_build_object(
        'nome_view', s.nome_view,
        'descrizione', s.descrizione,
        'campo_id_default', s.campo_id_default,
        'campo_email_default', s.campo_email_default,
        'campi', coalesce((
          SELECT jsonb_agg(c.column_name ORDER BY c.ordinal_position)
          FROM information_schema.columns c
          WHERE c.table_schema = 'public'
            AND c.table_name = s.nome_view
        ), '[]'::jsonb)
      ) ORDER BY s.nome_view
    )
    FROM (
      VALUES (
        'mentoraggi_google_sheet'::text,
        'Mentoraggi collegati al docente tramite email UniPa'::text,
        'mentoraggio_id'::text,
        'email_unipa'::text
      )
    ) AS s(nome_view, descrizione, campo_id_default, campo_email_default)
  ), '[]'::jsonb);
END;
$function$;

CREATE OR REPLACE FUNCTION public.google_sheet_configurazioni_elenco()
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT public.app_owner(auth.uid()) THEN
    RAISE EXCEPTION 'Operazione riservata al proprietario';
  END IF;

  RETURN coalesce((
    SELECT jsonb_agg(
      jsonb_build_object(
        'id', c.id,
        'nome', c.nome,
        'script_url', c.script_url,
        'sheet_url', c.sheet_url,
        'sorgente_view', c.sorgente_view,
        'campo_id', c.campo_id,
        'campo_email', c.campo_email,
        'attiva', c.attiva,
        'secret_configurato', c.secret_vault_id IS NOT NULL,
        'updated_at', c.updated_at,
        'mappature', c.mappature
      ) ORDER BY c.nome
    )
    FROM public.google_sheet_configurazioni c
  ), '[]'::jsonb);
END;
$function$;

CREATE OR REPLACE FUNCTION public.google_sheet_configurazione_salva(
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
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'vault', 'pg_catalog'
AS $function$
DECLARE
  v_id uuid := coalesce(p_id, gen_random_uuid());
  v_secret_id uuid;
  v_mappa jsonb;
  v_ordine integer := 0;
  v_campo_sorgente text;
  v_colonna_google text;
  v_campi_sorgente text[] := ARRAY[]::text[];
  v_colonne_google text[] := ARRAY[]::text[];
  v_mappature_normalizzate jsonb := '[]'::jsonb;
BEGIN
  IF NOT public.app_owner(auth.uid()) THEN
    RAISE EXCEPTION 'Operazione riservata al proprietario';
  END IF;

  p_nome := btrim(p_nome);
  p_script_url := btrim(p_script_url);
  p_sheet_url := nullif(btrim(p_sheet_url), '');
  p_secret := nullif(btrim(p_secret), '');
  p_sorgente_view := btrim(p_sorgente_view);
  p_campo_id := btrim(p_campo_id);
  p_campo_email := btrim(p_campo_email);

  IF p_nome IS NULL OR p_nome = '' THEN
    RAISE EXCEPTION 'Nome obbligatorio';
  END IF;
  IF p_script_url IS NULL
     OR p_script_url !~ '^https://script\.google\.com/' THEN
    RAISE EXCEPTION 'Inserire l URL /exec di Google Apps Script';
  END IF;
  IF p_sheet_url IS NULL
     OR p_sheet_url !~ '^https://docs\.google\.com/spreadsheets/' THEN
    RAISE EXCEPTION 'Inserire un link valido al foglio Google';
  END IF;
  IF p_sorgente_view IS NULL OR p_sorgente_view = ''
     OR p_campo_id IS NULL OR p_campo_id = ''
     OR p_campo_email IS NULL OR p_campo_email = '' THEN
    RAISE EXCEPTION 'Sorgente, campo identificativo ed email sono obbligatori';
  END IF;
  IF p_sorgente_view <> 'mentoraggi_google_sheet' THEN
    RAISE EXCEPTION 'Sorgente non autorizzata';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = p_sorgente_view
      AND column_name = p_campo_id
  ) OR NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = p_sorgente_view
      AND column_name = p_campo_email
  ) THEN
    RAISE EXCEPTION 'Campo identificativo o email non valido';
  END IF;
  IF jsonb_typeof(coalesce(p_mappature, '[]'::jsonb)) <> 'array' THEN
    RAISE EXCEPTION 'Formato delle corrispondenze non valido';
  END IF;
  IF jsonb_array_length(coalesce(p_mappature, '[]'::jsonb)) = 0 THEN
    RAISE EXCEPTION 'Aggiungere almeno una corrispondenza';
  END IF;

  FOR v_mappa IN SELECT value FROM jsonb_array_elements(p_mappature)
  LOOP
    IF jsonb_typeof(v_mappa) <> 'object' THEN
      RAISE EXCEPTION 'Formato corrispondenza non valido';
    END IF;

    v_campo_sorgente := nullif(btrim(v_mappa->>'campo_sorgente'), '');
    v_colonna_google := nullif(btrim(v_mappa->>'colonna_google'), '');

    IF v_campo_sorgente IS NULL THEN
      RAISE EXCEPTION 'Campo sorgente obbligatorio';
    END IF;
    IF v_colonna_google IS NULL THEN
      RAISE EXCEPTION 'Nome colonna Google obbligatorio';
    END IF;
    IF v_campo_sorgente = ANY(v_campi_sorgente) THEN
      RAISE EXCEPTION 'Campo sorgente duplicato: %', v_campo_sorgente;
    END IF;
    IF v_colonna_google = ANY(v_colonne_google) THEN
      RAISE EXCEPTION 'Colonna Google duplicata: %', v_colonna_google;
    END IF;
    IF NOT EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = 'public'
        AND table_name = p_sorgente_view
        AND column_name = v_campo_sorgente
    ) THEN
      RAISE EXCEPTION 'Campo sorgente non valido: %', v_campo_sorgente;
    END IF;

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
  END LOOP;

  SELECT secret_vault_id INTO v_secret_id
  FROM public.google_sheet_configurazioni WHERE id = p_id;

  IF v_secret_id IS NULL THEN
    IF p_secret IS NULL THEN
      RAISE EXCEPTION 'Secret obbligatorio';
    END IF;
    v_secret_id := vault.create_secret(
      p_secret,
      'google_sheet_config_' || v_id::text,
      'Secret Apps Script configurazione ' || p_nome
    );
  ELSIF p_secret IS NOT NULL THEN
    PERFORM vault.update_secret(v_secret_id, p_secret);
  END IF;

  INSERT INTO public.google_sheet_configurazioni (
    id, nome, script_url, sheet_url, secret_vault_id, sorgente_view,
    campo_id, campo_email, mappature, attiva, created_by
  ) VALUES (
    v_id, p_nome, p_script_url, p_sheet_url, v_secret_id, p_sorgente_view,
    p_campo_id, p_campo_email, v_mappature_normalizzate,
    coalesce(p_attiva, false), auth.uid()
  )
  ON CONFLICT (id) DO UPDATE SET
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

  RETURN v_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.google_sheet_configurazione_runtime(
  p_id uuid DEFAULT NULL,
  p_sorgente_view text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'vault'
AS $function$
  SELECT jsonb_build_object(
    'id', c.id,
    'script_url', c.script_url,
    'sheet_url', c.sheet_url,
    'script_secret', v.decrypted_secret,
    'sorgente_view', c.sorgente_view,
    'campo_id', c.campo_id,
    'campo_email', c.campo_email,
    'mappature', coalesce((
      SELECT jsonb_agg(
        jsonb_build_object(
          'campo_sorgente', m.value->>'campo_sorgente',
          'colonna_google', m.value->>'colonna_google'
        ) ORDER BY (m.value->>'ordine')::integer
      )
      FROM jsonb_array_elements(c.mappature) AS m(value)
    ), '[]'::jsonb)
  )
  FROM public.google_sheet_configurazioni c
  JOIN vault.decrypted_secrets v ON v.id = c.secret_vault_id
  WHERE c.attiva
    AND (p_id IS NULL OR c.id = p_id)
    AND (p_sorgente_view IS NULL OR c.sorgente_view = p_sorgente_view)
  ORDER BY c.updated_at DESC
  LIMIT 1;
$function$;

NOTIFY pgrst, 'reload schema';

COMMIT;
