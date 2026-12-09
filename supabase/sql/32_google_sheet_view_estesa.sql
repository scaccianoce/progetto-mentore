-- ============================================================================
-- 32 - ESTENSIONE CAMPI VIEW mentoraggi_google_sheet
--
-- Estende la view usata dalla sincronizzazione Google Sheet per includere
-- i campi richiesti dal backoffice (anagrafica, team mentori/senior,
-- dettagli insegnamento e mentoraggio).
-- ============================================================================

DROP VIEW IF EXISTS public.mentoraggi_google_sheet;

CREATE OR REPLACE VIEW public.mentoraggi_google_sheet AS
WITH mentori_ordinati AS (
  SELECT
    mm.mentoraggio_id,
    concat_ws(' ', a.cognome, a.nome) AS nome_completo,
    row_number() OVER (
      PARTITION BY mm.mentoraggio_id
      ORDER BY lower(coalesce(a.cognome, '')), lower(coalesce(a.nome, '')), mm.mentore_id
    ) AS posizione
  FROM public.mentoraggio_mentori mm
  JOIN public.anagrafica a ON a.user_id = mm.mentore_id
  WHERE coalesce(mm.tipo::text, 'mentor') <> 'senior'
),
mentori AS (
  SELECT
    mentoraggio_id,
    max(nome_completo) FILTER (WHERE posizione = 1) AS primo_mentore,
    max(nome_completo) FILTER (WHERE posizione = 2) AS secondo_mentore
  FROM mentori_ordinati
  GROUP BY mentoraggio_id
),
senior AS (
  SELECT
    mm.mentoraggio_id,
    string_agg(
      concat_ws(' ', a.cognome, a.nome),
      ' | '
      ORDER BY lower(coalesce(a.cognome, '')), lower(coalesce(a.nome, ''))
    ) AS senior_supporto
  FROM public.mentoraggio_mentori mm
  JOIN public.anagrafica a ON a.user_id = mm.mentore_id
  WHERE mm.tipo::text = 'senior'
  GROUP BY mm.mentoraggio_id
)
SELECT
  m.id AS mentoraggio_id,
  lower(trim(a.email_unipa)) AS email_unipa,
  a.cognome,
  a.nome,
  i.semestre::text AS semestre,
  a.cellulare,
  coalesce(mt.primo_mentore, '') AS primo_mentore,
  coalesce(mt.secondo_mentore, '') AS secondo_mentore,
  coalesce(sr.senior_supporto, '') AS senior_supporto,
  to_char(m.data_visita_1::timestamptz, 'DD-MM-YYYY') AS data_visita_1,
  to_char(m.data_visita_2::timestamptz, 'DD-MM-YYYY') AS data_visita_2,
  to_char(m.data_visita_3::timestamptz, 'DD-MM-YYYY') AS data_visita_3,
  to_char(m.data_visita_4::timestamptz, 'DD-MM-YYYY') AS data_visita_4,
  m.data_visita AS data_visita,
  to_char(m.data_focus_group::timestamptz, 'DD-MM-YYYY') AS data_focus_group,
  to_char(m.data_incontro_finale::timestamptz, 'DD-MM-YYYY') AS data_incontro_finale,
  to_char(m.data_invio_scheda::timestamptz, 'DD-MM-YYYY') AS data_invio_scheda,
  to_char(m.data_inizio::timestamptz, 'DD-MM-YYYY') AS data_inizio,
  to_char(m.data_fine::timestamptz, 'DD-MM-YYYY') AS data_fine,
  i.insegnamento,
  i.cds,
  m.sede,
  m.giorni_orari_lezioni,
  m.numero_studenti,
  m.note,
  m.link_questionario,
  m.azioni_miglioramento
FROM public.mentoraggi m
JOIN public.insegnamenti i ON i.id = m.insegnamento_id
JOIN public.anagrafica a ON a.user_id = i.docente_id
LEFT JOIN mentori mt ON mt.mentoraggio_id = m.id
LEFT JOIN senior sr ON sr.mentoraggio_id = m.id;

CREATE OR REPLACE FUNCTION public.sync_mentoraggio_google_sheet()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'vault', 'net'
AS $function$
declare
    v_project_url text;
    v_secret_key text;
begin
    if
        old.data_visita_1 is distinct from new.data_visita_1
        or old.data_visita_2 is distinct from new.data_visita_2
        or old.data_visita_3 is distinct from new.data_visita_3
        or old.data_visita_4 is distinct from new.data_visita_4
        or old.data_visita is distinct from new.data_visita
        or old.data_focus_group is distinct from new.data_focus_group
        or old.data_incontro_finale is distinct from new.data_incontro_finale
        or old.data_invio_scheda is distinct from new.data_invio_scheda
        or old.data_inizio is distinct from new.data_inizio
        or old.data_fine is distinct from new.data_fine
        or old.sede is distinct from new.sede
        or old.giorni_orari_lezioni is distinct from new.giorni_orari_lezioni
        or old.numero_studenti is distinct from new.numero_studenti
        or old.note is distinct from new.note
        or old.link_questionario is distinct from new.link_questionario
        or old.azioni_miglioramento is distinct from new.azioni_miglioramento
    then
        select decrypted_secret
        into v_project_url
        from vault.decrypted_secrets
        where name = 'mentoraggi_google_sheet_project_url';

        select decrypted_secret
        into v_secret_key
        from vault.decrypted_secrets
        where name = 'mentoraggi_google_sheet_secret_key';

        if v_project_url is null then
            raise exception
                'Secret mentoraggi_google_sheet_project_url non trovato';
        end if;

        if v_secret_key is null then
            raise exception
                'Secret mentoraggi_google_sheet_secret_key non trovato';
        end if;

        perform net.http_post(
            url := v_project_url || '/functions/v1/mentoraggi-google-sheet',
            headers := jsonb_build_object(
                'Content-Type', 'application/json',
                'apikey', v_secret_key
            ),
            body := jsonb_build_object(
                'type', 'UPDATE',
                'table', 'mentoraggi',
                'schema', 'public',
                'record', to_jsonb(new),
                'old_record', to_jsonb(old)
            )
        );
    end if;

    return new;
end;
$function$;
