-- ============================================================================
-- 33 - VISTA MENTORAGGI E REGOLE DI NOTIFICA PERSONALIZZATE
--
-- Una riga per mentoraggio/insegnamento. I destinatari restano collegati
-- tramite mentoraggio_id: lo stesso utente riceve quindi un messaggio distinto
-- per ogni insegnamento nel quale e' assegnato come mentore.
-- ============================================================================

BEGIN;

CREATE OR REPLACE VIEW public.vista_mentoraggi AS
WITH mentori_ordinati AS (
  SELECT
    mm.mentoraggio_id,
    mm.mentore_id,
    a.cognome,
    a.nome,
    lower(trim(a.email_unipa::text)) AS email,
    concat_ws(' ', a.cognome, a.nome) AS nome_completo,
    row_number() OVER (
      PARTITION BY mm.mentoraggio_id
      ORDER BY lower(a.cognome), lower(a.nome), mm.mentore_id
    ) AS posizione
  FROM public.mentoraggio_mentori mm
  JOIN public.anagrafica a ON a.user_id = mm.mentore_id
  WHERE lower(mm.tipo::text) = 'mentor'
),
mentori AS (
  SELECT
    mentoraggio_id,
    (max(mentore_id::text) FILTER (WHERE posizione = 1))::uuid AS primo_mentore_user_id,
    max(nome_completo) FILTER (WHERE posizione = 1) AS primo_mentore,
    max(email) FILTER (WHERE posizione = 1) AS email_primo_mentore,
    (max(mentore_id::text) FILTER (WHERE posizione = 2))::uuid AS secondo_mentore_user_id,
    max(nome_completo) FILTER (WHERE posizione = 2) AS secondo_mentore,
    max(email) FILTER (WHERE posizione = 2) AS email_secondo_mentore,
    (max(mentore_id::text) FILTER (WHERE posizione = 3))::uuid AS terzo_mentore_user_id,
    max(nome_completo) FILTER (WHERE posizione = 3) AS terzo_mentore,
    max(email) FILTER (WHERE posizione = 3) AS email_terzo_mentore,
    (max(mentore_id::text) FILTER (WHERE posizione = 4))::uuid AS quarto_mentore_user_id,
    max(nome_completo) FILTER (WHERE posizione = 4) AS quarto_mentore,
    max(email) FILTER (WHERE posizione = 4) AS email_quarto_mentore,
    string_agg(nome_completo, ' e ' ORDER BY posizione) AS nomi_mentori,
    string_agg(email, '; ' ORDER BY posizione) AS email_mentori
  FROM mentori_ordinati
  GROUP BY mentoraggio_id
),
senior_ordinati AS (
  SELECT
    mm.mentoraggio_id,
    mm.mentore_id,
    lower(trim(a.email_unipa::text)) AS email,
    concat_ws(' ', a.cognome, a.nome) AS nome_completo,
    row_number() OVER (
      PARTITION BY mm.mentoraggio_id
      ORDER BY lower(a.cognome), lower(a.nome), mm.mentore_id
    ) AS posizione
  FROM public.mentoraggio_mentori mm
  JOIN public.anagrafica a ON a.user_id = mm.mentore_id
  WHERE lower(mm.tipo::text) = 'senior'
),
senior AS (
  SELECT
    mentoraggio_id,
    (max(mentore_id::text) FILTER (WHERE posizione = 1))::uuid AS senior_user_id,
    string_agg(nome_completo, ' e ' ORDER BY posizione) AS senior_supporto,
    string_agg(email, '; ' ORDER BY posizione) AS email_senior
  FROM senior_ordinati
  GROUP BY mentoraggio_id
)
SELECT
  -- Campi tecnici necessari a deduplicazione e destinatari.
  m.id AS id,
  m.id AS mentoraggio_id,
  m.insegnamento_id,
  m.anno_accademico,
  m.stato::text AS stato_mentoraggio,
  i.docente_id AS mentee_user_id,

  -- Dati del docente/mentee e dell'insegnamento.
  lower(trim(docente.email_unipa::text)) AS email_mentee,
  docente.cognome AS cognome_mentee,
  docente.nome AS nome_mentee,
  concat_ws(' ', docente.cognome, docente.nome) AS nome_completo_mentee,
  i.semestre::text AS semestre,
  docente.cellulare AS cellulare_mentee,

  -- Date vere, utilizzabili dal motore dei reminder.
  m.data_visita_1,
  m.data_visita_2,
  m.data_visita_3,
  m.data_visita_4,
  m.data_focus_group AS data_incontro_studenti,
  m.data_incontro_finale,
  m.data_invio_scheda,
  m.data_inizio,
  m.data_fine,

  -- Versioni gia' formattate da usare nei template email.
  to_char(m.data_visita_1, 'DD/MM/YYYY') AS data_visita_1_testo,
  to_char(m.data_visita_2, 'DD/MM/YYYY') AS data_visita_2_testo,
  to_char(m.data_visita_3, 'DD/MM/YYYY') AS data_visita_3_testo,
  to_char(m.data_visita_4, 'DD/MM/YYYY') AS data_visita_4_testo,
  to_char(m.data_focus_group, 'DD/MM/YYYY') AS data_incontro_studenti_testo,
  to_char(m.data_incontro_finale, 'DD/MM/YYYY') AS data_incontro_finale_testo,
  to_char(m.data_invio_scheda, 'DD/MM/YYYY') AS data_invio_scheda_testo,
  to_char(m.data_inizio, 'DD/MM/YYYY') AS data_inizio_testo,
  to_char(m.data_fine, 'DD/MM/YYYY') AS data_fine_testo,

  i.insegnamento AS nome_insegnamento,
  i.cds AS corso_di_studi,
  m.sede,
  m.giorni_orari_lezioni,
  m.note,
  m.link_questionario,
  m.azioni_miglioramento,

  mt.primo_mentore_user_id,
  coalesce(mt.primo_mentore, '') AS primo_mentore,
  coalesce(mt.email_primo_mentore, '') AS email_primo_mentore,
  mt.secondo_mentore_user_id,
  coalesce(mt.secondo_mentore, '') AS secondo_mentore,
  coalesce(mt.email_secondo_mentore, '') AS email_secondo_mentore,
  mt.terzo_mentore_user_id,
  coalesce(mt.terzo_mentore, '') AS terzo_mentore,
  coalesce(mt.email_terzo_mentore, '') AS email_terzo_mentore,
  mt.quarto_mentore_user_id,
  coalesce(mt.quarto_mentore, '') AS quarto_mentore,
  coalesce(mt.email_quarto_mentore, '') AS email_quarto_mentore,
  coalesce(mt.nomi_mentori, '') AS nomi_mentori,
  coalesce(mt.email_mentori, '') AS email_mentori,

  sr.senior_user_id,
  coalesce(sr.senior_supporto, '') AS senior_supporto,
  coalesce(sr.email_senior, '') AS email_senior,
  m.data_visita AS data_visita
FROM public.mentoraggi m
JOIN public.insegnamenti i ON i.id = m.insegnamento_id
JOIN public.anagrafica docente ON docente.user_id = i.docente_id
LEFT JOIN mentori mt ON mt.mentoraggio_id = m.id
LEFT JOIN senior sr ON sr.mentoraggio_id = m.id;

COMMENT ON VIEW public.vista_mentoraggi IS
  'Vista sorgente delle regole di notifica: una riga per mentoraggio.';

COMMENT ON COLUMN public.vista_mentoraggi.id IS '@app:hidden @app:readonly';
COMMENT ON COLUMN public.vista_mentoraggi.mentoraggio_id IS '@app:hidden @app:readonly';
COMMENT ON COLUMN public.vista_mentoraggi.insegnamento_id IS '@app:hidden @app:readonly';
COMMENT ON COLUMN public.vista_mentoraggi.mentee_user_id IS '@app:hidden @app:readonly';
COMMENT ON COLUMN public.vista_mentoraggi.primo_mentore_user_id IS '@app:hidden @app:readonly';
COMMENT ON COLUMN public.vista_mentoraggi.secondo_mentore_user_id IS '@app:hidden @app:readonly';
COMMENT ON COLUMN public.vista_mentoraggi.terzo_mentore_user_id IS '@app:hidden @app:readonly';
COMMENT ON COLUMN public.vista_mentoraggi.quarto_mentore_user_id IS '@app:hidden @app:readonly';
COMMENT ON COLUMN public.vista_mentoraggi.senior_user_id IS '@app:hidden @app:readonly';
COMMENT ON COLUMN public.vista_mentoraggi.email_mentee IS '@app:label=Email docente (mentee) @app:readonly';
COMMENT ON COLUMN public.vista_mentoraggi.cognome_mentee IS '@app:label=Cognome docente (mentee) @app:readonly';
COMMENT ON COLUMN public.vista_mentoraggi.nome_mentee IS '@app:label=Nome docente (mentee) @app:readonly';
COMMENT ON COLUMN public.vista_mentoraggi.nome_completo_mentee IS '@app:label=Docente (Cognome e Nome) @app:readonly';
COMMENT ON COLUMN public.vista_mentoraggi.cellulare_mentee IS '@app:label=Cellulare docente (mentee) @app:readonly';
COMMENT ON COLUMN public.vista_mentoraggi.data_incontro_studenti IS '@app:label=Data incontro studenti @app:readonly';
COMMENT ON COLUMN public.vista_mentoraggi.data_invio_scheda IS '@app:label=Data invio scheda riassuntiva @app:readonly';
COMMENT ON COLUMN public.vista_mentoraggi.nome_insegnamento IS '@app:label=Nome insegnamento @app:readonly';
COMMENT ON COLUMN public.vista_mentoraggi.corso_di_studi IS '@app:label=Nome del Corso di Studi @app:readonly';
COMMENT ON COLUMN public.vista_mentoraggi.giorni_orari_lezioni IS '@app:label=Giorni e orario lezioni @app:readonly';
COMMENT ON COLUMN public.vista_mentoraggi.senior_supporto IS '@app:label=Senior a supporto @app:readonly';

REVOKE ALL ON public.vista_mentoraggi FROM anon, authenticated;
GRANT SELECT ON public.vista_mentoraggi TO service_role;

-- Espone nello schema applicativo soltanto questa view, oltre alle tabelle.
CREATE OR REPLACE FUNCTION public.app_database_schema()
RETURNS jsonb
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO ''
AS $function$
  SELECT jsonb_build_object(
    'version', 2,
    'tables', coalesce(jsonb_agg(table_info ORDER BY table_info->>'name'), '[]'::jsonb)
  )
  FROM (
    SELECT jsonb_build_object(
      'name', cls.relname,
      'table_type', CASE cls.relkind
        WHEN 'v' THEN 'VIEW'
        WHEN 'm' THEN 'MATERIALIZED VIEW'
        ELSE 'BASE TABLE'
      END,
      'comment', pg_catalog.obj_description(cls.oid, 'pg_class'),
      'primary_key', coalesce((
        SELECT jsonb_agg(att.attname ORDER BY key_part.position)
        FROM pg_catalog.pg_constraint pk
        CROSS JOIN LATERAL unnest(pk.conkey) WITH ORDINALITY AS key_part(attnum, position)
        JOIN pg_catalog.pg_attribute att
          ON att.attrelid = cls.oid AND att.attnum = key_part.attnum
        WHERE pk.conrelid = cls.oid AND pk.contype = 'p'
      ), '[]'::jsonb),
      'columns', coalesce((
        SELECT jsonb_agg(
          jsonb_build_object(
            'name', att.attname,
            'position', att.attnum,
            'data_type', pg_catalog.format_type(att.atttypid, att.atttypmod),
            'nullable', NOT att.attnotnull,
            'default', pg_catalog.pg_get_expr(def.adbin, def.adrelid),
            'identity', att.attidentity <> '',
            'generated', att.attgenerated <> '',
            'comment', pg_catalog.col_description(att.attrelid, att.attnum),
            'enum_values', coalesce((
              SELECT jsonb_agg(enum.enumlabel ORDER BY enum.enumsortorder)
              FROM pg_catalog.pg_enum enum
              WHERE enum.enumtypid = att.atttypid
            ), '[]'::jsonb),
            'foreign_key', (
              SELECT jsonb_build_object(
                'table', target.relname,
                'column', target_att.attname
              )
              FROM pg_catalog.pg_constraint fk
              CROSS JOIN LATERAL unnest(fk.conkey)
                WITH ORDINALITY AS source_key(attnum, position)
              CROSS JOIN LATERAL unnest(fk.confkey)
                WITH ORDINALITY AS target_key(attnum, position)
              JOIN pg_catalog.pg_class target ON target.oid = fk.confrelid
              JOIN pg_catalog.pg_namespace target_ns ON target_ns.oid = target.relnamespace
              JOIN pg_catalog.pg_attribute target_att
                ON target_att.attrelid = fk.confrelid
               AND target_att.attnum = target_key.attnum
              WHERE fk.conrelid = cls.oid
                AND fk.contype = 'f'
                AND source_key.attnum = att.attnum
                AND source_key.position = target_key.position
                AND target_ns.nspname = 'public'
              LIMIT 1
            )
          ) ORDER BY att.attnum
        )
        FROM pg_catalog.pg_attribute att
        LEFT JOIN pg_catalog.pg_attrdef def
          ON def.adrelid = att.attrelid AND def.adnum = att.attnum
        WHERE att.attrelid = cls.oid
          AND att.attnum > 0
          AND NOT att.attisdropped
      ), '[]'::jsonb)
    ) AS table_info
    FROM pg_catalog.pg_class cls
    JOIN pg_catalog.pg_namespace ns ON ns.oid = cls.relnamespace
    WHERE ns.nspname = 'public'
      AND (
        cls.relkind IN ('r', 'p')
        OR (cls.relkind = 'v' AND cls.relname = 'vista_mentoraggi')
      )
  ) objects;
$function$;

-- Crea un messaggio distinto per ogni mentoraggio, anche quando lo stesso
-- destinatario partecipa a piu' insegnamenti.
CREATE OR REPLACE FUNCTION public.notifiche_crea_messaggio_da_regola(
  p_regola_id uuid,
  p_record jsonb DEFAULT '{}'::jsonb,
  p_evento text DEFAULT NULL,
  p_data_riferimento timestamptz DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_regola public.notifiche_regole%rowtype;
  v_anno text;
  v_origine_id uuid;
  v_id_testo text;
  v_context jsonb;
  v_config_dest jsonb;
  v_chiave text;
  v_nuovo_id uuid;
  v_campi_chiave jsonb;
  v_campo_chiave text;
  v_tipo_evento text;
  v_email_policy text := 'posticipa';
BEGIN
  SELECT * INTO v_regola
  FROM public.notifiche_regole
  WHERE id = p_regola_id AND attiva IS TRUE;

  IF NOT FOUND THEN RETURN NULL; END IF;

  v_anno := coalesce(
    nullif(p_record->>'anno_accademico', ''),
    public.notifiche_anno_corrente()
  );
  IF v_anno IS NULL THEN
    RAISE EXCEPTION 'Nessun anno accademico corrente disponibile per la regola %.',
      v_regola.codice;
  END IF;

  v_id_testo := coalesce(
    nullif(p_record->>'id', ''),
    nullif(p_record->>'mentoraggio_id', '')
  );
  IF v_id_testo ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$' THEN
    v_origine_id := v_id_testo::uuid;
  END IF;

  v_context := public.notifiche_costruisci_context(v_regola.tabella, p_record);
  v_config_dest := public.notifiche_config_destinatari_regola(
    v_regola.destinatari::text,
    p_record,
    v_anno,
    v_regola.configurazione
  );

  IF v_regola.tipo_attivazione::text = 'insert' THEN
    v_chiave := v_regola.codice || ':' || coalesce(v_id_testo, 'record') || ':insert';
    v_tipo_evento := 'nuovo_inserimento';
  ELSIF v_regola.tipo_attivazione::text = 'data' THEN
    v_chiave := v_regola.codice || ':' || coalesce(v_id_testo, 'record')
      || ':data:' || coalesce(p_data_riferimento::date::text, '');
    IF coalesce(v_regola.offset_giorni, 0) < 0 THEN
      v_tipo_evento := 'reminder_prima_data';
    ELSIF coalesce(v_regola.offset_giorni, 0) = 0 THEN
      v_tipo_evento := 'reminder_giorno_data';
    ELSE
      v_tipo_evento := 'reminder_dopo_data';
    END IF;
  ELSIF v_regola.tipo_attivazione::text = 'programmata' THEN
    v_chiave := v_regola.codice || ':' || coalesce(v_id_testo, 'record')
      || ':programmata:' || coalesce(v_regola.data_programmata::text, '');
    v_tipo_evento := 'programmata';
  ELSE
    v_tipo_evento := 'aggiornamento';
    v_campi_chiave := v_regola.configurazione->'chiave_univoca_campi';
    IF jsonb_typeof(v_campi_chiave) = 'array'
       AND jsonb_array_length(v_campi_chiave) > 0 THEN
      v_chiave := v_regola.codice;
      FOR v_campo_chiave IN
        SELECT value FROM jsonb_array_elements_text(v_campi_chiave)
      LOOP
        v_chiave := v_chiave || ':' || coalesce(p_record->>v_campo_chiave, '');
      END LOOP;
    END IF;
  END IF;

  INSERT INTO public.notifiche_messaggi (
    regola_id,
    anno_accademico,
    titolo,
    messaggio,
    destinatari,
    destinatari_configurazione,
    origine_tabella,
    origine_id,
    chiave_univoca,
    programmata_per,
    stato,
    creata_da,
    invia_push,
    invia_email,
    tipo_messaggio,
    tipo_evento_utente,
    riferimento_data,
    email_policy,
    template_context
  ) VALUES (
    v_regola.id,
    v_anno,
    public.notifiche_render_template_v2(v_regola.titolo_template, v_context),
    public.notifiche_render_template_v2(v_regola.messaggio_template, v_context),
    v_regola.destinatari,
    v_config_dest,
    v_regola.tabella,
    v_origine_id,
    v_chiave,
    NULL,
    'da_inviare',
    NULL,
    coalesce(v_regola.invia_push, true),
    coalesce(v_regola.invia_email, false),
    'automatica',
    v_tipo_evento,
    coalesce(p_data_riferimento::date, current_date),
    v_email_policy,
    v_context
  )
  ON CONFLICT DO NOTHING
  RETURNING id INTO v_nuovo_id;

  RETURN v_nuovo_id;
END;
$function$;

-- Materializza sia i reminder relativi a un campo data sia le date prefissate.
-- Le regole sulla view vengono sempre sviluppate una volta per mentoraggio.
CREATE OR REPLACE FUNCTION public.notifiche_materializza_regole_temporali()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_regola public.notifiche_regole%rowtype;
  v_record jsonb;
  v_data timestamptz;
  v_scadenza timestamptz;
  v_id uuid;
  v_count integer := 0;
  v_anno_corrente text := public.notifiche_anno_corrente();
  v_solo_anno_corrente boolean;
BEGIN
  FOR v_regola IN
    SELECT * FROM public.notifiche_regole
    WHERE attiva IS TRUE
      AND tipo_attivazione::text = 'programmata'
      AND data_programmata IS NOT NULL
      AND data_programmata <= now()
  LOOP
    IF v_regola.tabella = 'vista_mentoraggi' THEN
      v_solo_anno_corrente := coalesce(
        (v_regola.configurazione->>'solo_anno_corrente')::boolean,
        true
      );
      FOR v_record IN
        SELECT to_jsonb(v)
        FROM public.vista_mentoraggi v
        WHERE NOT v_solo_anno_corrente
           OR v_anno_corrente IS NULL
           OR v.anno_accademico = v_anno_corrente
      LOOP
        IF (v_regola.destinatari::text = 'mentor'
              AND nullif(v_record->>'primo_mentore_user_id', '') IS NULL)
           OR (v_regola.destinatari::text = 'senior'
              AND nullif(v_record->>'senior_user_id', '') IS NULL)
           OR (v_regola.destinatari::text = 'mentor_senior'
              AND nullif(v_record->>'primo_mentore_user_id', '') IS NULL
              AND nullif(v_record->>'senior_user_id', '') IS NULL) THEN
          CONTINUE;
        END IF;

        IF NOT public.notifiche_condizioni_regola_ok(
          v_regola.tabella, v_record, v_regola.configurazione
        ) THEN
          CONTINUE;
        END IF;
        v_id := public.notifiche_crea_messaggio_da_regola(
          v_regola.id, v_record, 'programmata', v_regola.data_programmata
        );
        IF v_id IS NOT NULL THEN v_count := v_count + 1; END IF;
      END LOOP;
    ELSE
      v_id := public.notifiche_crea_messaggio_da_regola(
        v_regola.id, '{}'::jsonb, 'programmata', v_regola.data_programmata
      );
      IF v_id IS NOT NULL THEN v_count := v_count + 1; END IF;
    END IF;
  END LOOP;

  FOR v_regola IN
    SELECT * FROM public.notifiche_regole
    WHERE attiva IS TRUE
      AND tipo_attivazione::text = 'data'
      AND tabella IS NOT NULL
      AND campo_data IS NOT NULL
  LOOP
    IF NOT EXISTS (
      SELECT 1 FROM information_schema.columns c
      WHERE c.table_schema = 'public'
        AND c.table_name = v_regola.tabella
        AND c.column_name = v_regola.campo_data
    ) THEN
      CONTINUE;
    END IF;

    v_solo_anno_corrente := coalesce(
      (v_regola.configurazione->>'solo_anno_corrente')::boolean,
      true
    );

    FOR v_record IN EXECUTE format(
      'select to_jsonb(t) from public.%I t where %I is not null',
      v_regola.tabella,
      v_regola.campo_data
    )
    LOOP
      BEGIN
        v_data := (v_record->>v_regola.campo_data)::timestamptz;
      EXCEPTION WHEN others THEN
        CONTINUE;
      END;

      IF (v_regola.tabella = 'vista_mentoraggi'
            AND v_regola.destinatari::text = 'mentor'
            AND nullif(v_record->>'primo_mentore_user_id', '') IS NULL)
         OR (v_regola.tabella = 'vista_mentoraggi'
            AND v_regola.destinatari::text = 'senior'
            AND nullif(v_record->>'senior_user_id', '') IS NULL)
         OR (v_regola.tabella = 'vista_mentoraggi'
            AND v_regola.destinatari::text = 'mentor_senior'
            AND nullif(v_record->>'primo_mentore_user_id', '') IS NULL
            AND nullif(v_record->>'senior_user_id', '') IS NULL) THEN
        CONTINUE;
      END IF;

      v_scadenza := v_data + make_interval(days => v_regola.offset_giorni);
      IF v_scadenza::date > current_date
         OR v_scadenza::date < v_regola.created_at::date THEN
        CONTINUE;
      END IF;

      IF v_solo_anno_corrente
         AND nullif(v_record->>'anno_accademico', '') IS NOT NULL
         AND v_record->>'anno_accademico' <> v_anno_corrente THEN
        CONTINUE;
      END IF;

      IF NOT public.notifiche_condizioni_regola_ok(
        v_regola.tabella, v_record, v_regola.configurazione
      ) THEN
        CONTINUE;
      END IF;

      v_id := public.notifiche_crea_messaggio_da_regola(
        v_regola.id, v_record, 'data', v_scadenza
      );
      IF v_id IS NOT NULL THEN v_count := v_count + 1; END IF;
    END LOOP;
  END LOOP;

  RETURN v_count;
END;
$function$;

COMMIT;

-- Verifiche rapide:
-- SELECT * FROM public.vista_mentoraggi ORDER BY anno_accademico, nome_insegnamento;
-- SELECT public.notifiche_materializza_regole_temporali();
