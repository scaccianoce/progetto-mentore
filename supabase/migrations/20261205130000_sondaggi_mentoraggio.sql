BEGIN;

DO $$
BEGIN
  IF (SELECT count(*) FROM information_schema.columns
      WHERE table_schema = 'public' AND table_name = 'notifiche_messaggi'
        AND column_name IN ('invia_push', 'invia_email', 'tipo_messaggio', 'tipo_evento_utente')) <> 4 THEN
    RAISE EXCEPTION 'Installare prima lo schema notifiche V2.';
  END IF;
END;
$$;

CREATE TABLE public.sondaggi_mentoraggio (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  mentoraggio_id uuid NOT NULL REFERENCES public.mentoraggi(id) ON DELETE CASCADE,
  creato_da uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  tipo text NOT NULL CHECK (tipo IN ('visita', 'studenti', 'confronto', 'finale')),
  stato text NOT NULL DEFAULT 'aperto' CHECK (stato IN ('aperto', 'confermato', 'annullato')),
  opzione_confermata uuid,
  campo_mentoraggio text,
  destinatari_conferma jsonb,
  creato_il timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX sondaggi_mentoraggio_per_mentoraggio
  ON public.sondaggi_mentoraggio (mentoraggio_id, creato_il DESC);

CREATE TABLE public.sondaggi_mentoraggio_opzioni (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  sondaggio_id uuid NOT NULL REFERENCES public.sondaggi_mentoraggio(id) ON DELETE CASCADE,
  inizio timestamptz NOT NULL,
  fine timestamptz NOT NULL,
  CHECK (fine > inizio),
  UNIQUE (sondaggio_id, inizio, fine),
  UNIQUE (sondaggio_id, id)
);

ALTER TABLE public.sondaggi_mentoraggio
  ADD CONSTRAINT sondaggi_opzione_confermata_fk
  FOREIGN KEY (id, opzione_confermata)
  REFERENCES public.sondaggi_mentoraggio_opzioni(sondaggio_id, id);

CREATE TABLE public.sondaggi_mentoraggio_risposte (
  opzione_id uuid NOT NULL REFERENCES public.sondaggi_mentoraggio_opzioni(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  disponibile boolean NOT NULL,
  PRIMARY KEY (opzione_id, user_id)
);

ALTER TABLE public.sondaggi_mentoraggio ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sondaggi_mentoraggio_opzioni ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sondaggi_mentoraggio_risposte ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.sondaggi_mentoraggio, public.sondaggi_mentoraggio_opzioni,
  public.sondaggi_mentoraggio_risposte FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.sondaggio_partecipanti(p_mentoraggio_id uuid, p_tipo text)
RETURNS TABLE (user_id uuid)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public
AS $$
  SELECT mm.mentore_id
  FROM public.mentoraggio_mentori mm
  WHERE mm.mentoraggio_id = p_mentoraggio_id AND mm.tipo::text = 'mentor'
  UNION
  SELECT i.docente_id
  FROM public.mentoraggi m
  JOIN public.insegnamenti i ON i.id = m.insegnamento_id
  WHERE m.id = p_mentoraggio_id AND p_tipo IN ('studenti', 'finale');
$$;
REVOKE ALL ON FUNCTION public.sondaggio_partecipanti(uuid, text) FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.sondaggio_elenco(p_mentoraggio_id uuid)
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_result jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT (
    EXISTS (SELECT 1 FROM public.mentoraggio_mentori
      WHERE mentoraggio_id = p_mentoraggio_id AND mentore_id = auth.uid())
    OR EXISTS (SELECT 1 FROM public.mentoraggi m
      JOIN public.insegnamenti i ON i.id = m.insegnamento_id
      WHERE m.id = p_mentoraggio_id AND i.docente_id = auth.uid())
  ) THEN
    RAISE EXCEPTION 'Non autorizzato a consultare questo mentoraggio.';
  END IF;

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'id', s.id, 'tipo', s.tipo, 'stato', s.stato,
    'creato_da', s.creato_da, 'opzione_confermata', s.opzione_confermata,
    'campo_mentoraggio', s.campo_mentoraggio,
    'puo_votare', EXISTS (SELECT 1 FROM public.sondaggio_partecipanti(s.mentoraggio_id, s.tipo) p WHERE p.user_id = auth.uid()),
    'partecipanti', COALESCE((
      SELECT jsonb_agg(jsonb_build_object('user_id', p.user_id,
        'nome', concat_ws(' ', a.nome, a.cognome)) ORDER BY a.cognome, a.nome)
      FROM public.sondaggio_partecipanti(s.mentoraggio_id, s.tipo) p
      LEFT JOIN public.anagrafica a ON a.user_id = p.user_id
    ), '[]'::jsonb),
    'opzioni', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'id', o.id, 'inizio', o.inizio, 'fine', o.fine,
        'data_italiana', (o.inizio AT TIME ZONE 'Europe/Rome')::date,
        'risposte', COALESCE((
          SELECT jsonb_agg(jsonb_build_object('user_id', r.user_id, 'disponibile', r.disponibile))
          FROM public.sondaggi_mentoraggio_risposte r WHERE r.opzione_id = o.id
        ), '[]'::jsonb)
      ) ORDER BY o.inizio)
      FROM public.sondaggi_mentoraggio_opzioni o WHERE o.sondaggio_id = s.id
    ), '[]'::jsonb)
  ) ORDER BY s.creato_il DESC), '[]'::jsonb)
  INTO v_result
  FROM public.sondaggi_mentoraggio s
  WHERE s.mentoraggio_id = p_mentoraggio_id
    AND (
      EXISTS (SELECT 1 FROM public.mentoraggio_mentori mm
        WHERE mm.mentoraggio_id = s.mentoraggio_id AND mm.mentore_id = auth.uid())
      OR s.tipo IN ('studenti', 'finale')
    );
  RETURN v_result;
END;
$$;

CREATE FUNCTION public.sondaggio_crea(p_mentoraggio_id uuid, p_tipo text, p_inizio timestamptz, p_fine timestamptz)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
DECLARE v_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.mentoraggio_mentori
    WHERE mentoraggio_id = p_mentoraggio_id AND mentore_id = auth.uid() AND tipo::text = 'mentor'
  ) THEN RAISE EXCEPTION 'Solo un mentore assegnato può creare un sondaggio.'; END IF;
  IF NOT public.mentoraggio_anno_corrente(p_mentoraggio_id) THEN
    RAISE EXCEPTION 'Il mentoraggio non appartiene all’anno corrente.';
  END IF;
  IF p_tipo IS NULL OR p_tipo NOT IN ('visita', 'studenti', 'confronto', 'finale')
    OR p_inizio IS NULL OR p_fine IS NULL OR p_fine <= p_inizio OR p_inizio <= now() THEN
    RAISE EXCEPTION 'Tipo o intervallo di date non valido.';
  END IF;
  INSERT INTO public.sondaggi_mentoraggio (mentoraggio_id, creato_da, tipo)
  VALUES (p_mentoraggio_id, auth.uid(), p_tipo) RETURNING id INTO v_id;
  INSERT INTO public.sondaggi_mentoraggio_opzioni (sondaggio_id, inizio, fine)
  VALUES (v_id, p_inizio, p_fine);
  RETURN v_id;
END;
$$;

CREATE FUNCTION public.sondaggio_aggiungi_opzione(p_sondaggio_id uuid, p_inizio timestamptz, p_fine timestamptz)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
DECLARE v_s public.sondaggi_mentoraggio%ROWTYPE;
BEGIN
  SELECT * INTO v_s FROM public.sondaggi_mentoraggio WHERE id = p_sondaggio_id FOR UPDATE;
  IF NOT FOUND OR auth.uid() IS NULL OR v_s.creato_da IS DISTINCT FROM auth.uid() OR v_s.stato <> 'aperto'
    OR NOT EXISTS (SELECT 1 FROM public.mentoraggio_mentori WHERE mentoraggio_id = v_s.mentoraggio_id AND mentore_id = auth.uid() AND tipo::text = 'mentor')
    OR NOT public.mentoraggio_anno_corrente(v_s.mentoraggio_id) THEN
    RAISE EXCEPTION 'Operazione non autorizzata o sondaggio non aperto.';
  END IF;
  IF p_inizio IS NULL OR p_fine IS NULL OR p_fine <= p_inizio OR p_inizio <= now() THEN
    RAISE EXCEPTION 'Intervallo di date non valido.';
  END IF;
  INSERT INTO public.sondaggi_mentoraggio_opzioni (sondaggio_id, inizio, fine)
  VALUES (p_sondaggio_id, p_inizio, p_fine);
END;
$$;

CREATE FUNCTION public.sondaggio_rispondi(p_opzione_id uuid, p_disponibile boolean)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
DECLARE v_s public.sondaggi_mentoraggio%ROWTYPE; v_inizio timestamptz;
BEGIN
  SELECT s.* INTO v_s FROM public.sondaggi_mentoraggio s
  JOIN public.sondaggi_mentoraggio_opzioni o ON o.sondaggio_id = s.id
  WHERE o.id = p_opzione_id FOR UPDATE OF s;
  IF NOT FOUND OR auth.uid() IS NULL OR v_s.stato <> 'aperto'
    OR NOT public.mentoraggio_anno_corrente(v_s.mentoraggio_id)
    OR NOT EXISTS (SELECT 1 FROM public.sondaggio_partecipanti(v_s.mentoraggio_id, v_s.tipo) WHERE user_id = auth.uid())
    OR p_disponibile IS NULL THEN
    RAISE EXCEPTION 'Non puoi rispondere a questo sondaggio.';
  END IF;
  SELECT inizio INTO v_inizio FROM public.sondaggi_mentoraggio_opzioni WHERE id = p_opzione_id;
  IF v_inizio <= now() THEN RAISE EXCEPTION 'La data proposta è già trascorsa.'; END IF;
  INSERT INTO public.sondaggi_mentoraggio_risposte (opzione_id, user_id, disponibile)
  VALUES (p_opzione_id, auth.uid(), p_disponibile)
  ON CONFLICT (opzione_id, user_id) DO UPDATE SET disponibile = EXCLUDED.disponibile;
END;
$$;

CREATE FUNCTION public.sondaggio_accoda_notifica(p_sondaggio_id uuid, p_annullato boolean)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
DECLARE v_s public.sondaggi_mentoraggio%ROWTYPE; v_o public.sondaggi_mentoraggio_opzioni%ROWTYPE;
  v_ids jsonb; v_anno text; v_insegnamento text; v_titolo text;
BEGIN
  SELECT * INTO STRICT v_s FROM public.sondaggi_mentoraggio WHERE id = p_sondaggio_id;
  SELECT * INTO STRICT v_o FROM public.sondaggi_mentoraggio_opzioni WHERE id = v_s.opzione_confermata;
  SELECT m.anno_accademico, i.insegnamento INTO STRICT v_anno, v_insegnamento
  FROM public.mentoraggi m JOIN public.insegnamenti i ON i.id = m.insegnamento_id WHERE m.id = v_s.mentoraggio_id;
  IF p_annullato THEN
    v_ids := v_s.destinatari_conferma;
  ELSE
    SELECT jsonb_agg(user_id) INTO v_ids FROM (
      SELECT user_id FROM public.sondaggio_partecipanti(v_s.mentoraggio_id, v_s.tipo)
      UNION SELECT mentore_id FROM public.mentoraggio_mentori
        WHERE mentoraggio_id = v_s.mentoraggio_id AND tipo::text = 'senior'
    ) destinatari;
    UPDATE public.sondaggi_mentoraggio SET destinatari_conferma = v_ids WHERE id = v_s.id;
  END IF;
  IF v_ids IS NULL THEN RAISE EXCEPTION 'Nessun destinatario per il sondaggio.'; END IF;
  v_titolo := CASE WHEN p_annullato THEN 'Incontro annullato' ELSE 'Incontro confermato' END;
  INSERT INTO public.notifiche_messaggi
    (anno_accademico, titolo, messaggio, destinatari, destinatari_configurazione,
     origine_tabella, origine_id, stato, invia_push, invia_email, tipo_messaggio,
     tipo_evento_utente, creata_da)
  VALUES
    (v_anno, v_titolo,
     v_insegnamento || ': ' || CASE v_s.tipo
       WHEN 'visita' THEN 'mentoraggio insieme' WHEN 'studenti' THEN 'incontro con gli studenti'
       WHEN 'confronto' THEN 'confronto tra mentori' ELSE 'incontro finale' END ||
       ' - ' || to_char(v_o.inizio AT TIME ZONE 'Europe/Rome', 'DD/MM/YYYY HH24:MI') ||
       ' - ' || to_char(v_o.fine AT TIME ZONE 'Europe/Rome', 'HH24:MI') || ' (ora italiana).',
     'manuale', jsonb_build_object('user_ids', v_ids), 'sondaggi_mentoraggio', v_s.id,
     'da_inviare', true, true, 'automatica', 'aggiornamento', auth.uid());
END;
$$;
REVOKE ALL ON FUNCTION public.sondaggio_accoda_notifica(uuid, boolean) FROM PUBLIC, anon, authenticated;

CREATE FUNCTION public.sondaggio_conferma(p_sondaggio_id uuid, p_opzione_id uuid, p_campo text, p_valore_atteso date)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
DECLARE v_s public.sondaggi_mentoraggio%ROWTYPE; v_o public.sondaggi_mentoraggio_opzioni%ROWTYPE;
  v_m public.mentoraggi%ROWTYPE; v_valore date; v_data date;
BEGIN
  SELECT * INTO v_s FROM public.sondaggi_mentoraggio WHERE id = p_sondaggio_id FOR UPDATE;
  IF NOT FOUND OR auth.uid() IS NULL OR v_s.creato_da IS DISTINCT FROM auth.uid() OR v_s.stato <> 'aperto'
    OR NOT EXISTS (SELECT 1 FROM public.mentoraggio_mentori WHERE mentoraggio_id = v_s.mentoraggio_id AND mentore_id = auth.uid() AND tipo::text = 'mentor')
    OR NOT public.mentoraggio_anno_corrente(v_s.mentoraggio_id) THEN
    RAISE EXCEPTION 'Operazione non autorizzata o sondaggio non aperto.';
  END IF;
  SELECT * INTO v_o FROM public.sondaggi_mentoraggio_opzioni WHERE id = p_opzione_id AND sondaggio_id = v_s.id;
  IF NOT FOUND OR v_o.inizio <= now() THEN RAISE EXCEPTION 'Opzione non valida o trascorsa.'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.sondaggio_partecipanti(v_s.mentoraggio_id, v_s.tipo))
    OR EXISTS (SELECT 1 FROM public.sondaggio_partecipanti(v_s.mentoraggio_id, v_s.tipo) p
      WHERE NOT EXISTS (SELECT 1 FROM public.sondaggi_mentoraggio_risposte r
        WHERE r.opzione_id = v_o.id AND r.user_id = p.user_id AND r.disponibile)) THEN
    RAISE EXCEPTION 'Tutti i partecipanti devono risultare disponibili.';
  END IF;
  IF (v_s.tipo = 'visita' AND (p_campo IS NULL OR p_campo NOT IN ('data_visita_1', 'data_visita_2', 'data_visita_3', 'data_visita_4')))
    OR (v_s.tipo = 'studenti' AND p_campo IS DISTINCT FROM 'data_focus_group')
    OR (v_s.tipo = 'finale' AND p_campo IS DISTINCT FROM 'data_incontro_finale')
    OR (v_s.tipo = 'confronto' AND p_campo IS NOT NULL) THEN
    RAISE EXCEPTION 'Campo del mentoraggio non valido per il tipo di incontro.';
  END IF;
  SELECT * INTO STRICT v_m FROM public.mentoraggi WHERE id = v_s.mentoraggio_id FOR UPDATE;
  IF p_campo IS NOT NULL THEN
    v_valore := CASE p_campo
      WHEN 'data_visita_1' THEN v_m.data_visita_1 WHEN 'data_visita_2' THEN v_m.data_visita_2
      WHEN 'data_visita_3' THEN v_m.data_visita_3 WHEN 'data_visita_4' THEN v_m.data_visita_4
      WHEN 'data_focus_group' THEN v_m.data_focus_group ELSE v_m.data_incontro_finale END;
    IF v_valore IS DISTINCT FROM p_valore_atteso THEN
      RAISE EXCEPTION 'La data nel mentoraggio è cambiata: ricarica e conferma nuovamente.';
    END IF;
    v_data := (v_o.inizio AT TIME ZONE 'Europe/Rome')::date;
    EXECUTE format('UPDATE public.mentoraggi SET %I = $1 WHERE id = $2', p_campo)
      USING v_data, v_s.mentoraggio_id;
  END IF;
  UPDATE public.sondaggi_mentoraggio SET stato = 'confermato',
    opzione_confermata = p_opzione_id, campo_mentoraggio = p_campo WHERE id = v_s.id;
  PERFORM public.sondaggio_accoda_notifica(v_s.id, false);
END;
$$;

CREATE FUNCTION public.sondaggio_annulla(p_sondaggio_id uuid)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
DECLARE v_s public.sondaggi_mentoraggio%ROWTYPE;
BEGIN
  SELECT * INTO v_s FROM public.sondaggi_mentoraggio WHERE id = p_sondaggio_id FOR UPDATE;
  IF NOT FOUND OR auth.uid() IS NULL OR v_s.creato_da IS DISTINCT FROM auth.uid() OR v_s.stato = 'annullato'
    OR NOT EXISTS (SELECT 1 FROM public.mentoraggio_mentori WHERE mentoraggio_id = v_s.mentoraggio_id AND mentore_id = auth.uid() AND tipo::text = 'mentor')
    OR NOT public.mentoraggio_anno_corrente(v_s.mentoraggio_id) THEN
    RAISE EXCEPTION 'Operazione non autorizzata o sondaggio già annullato.';
  END IF;
  UPDATE public.sondaggi_mentoraggio SET stato = 'annullato' WHERE id = v_s.id;
  IF v_s.stato = 'confermato' THEN
    PERFORM public.sondaggio_accoda_notifica(v_s.id, true);
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.sondaggio_elenco(uuid),
  public.sondaggio_crea(uuid, text, timestamptz, timestamptz),
  public.sondaggio_aggiungi_opzione(uuid, timestamptz, timestamptz),
  public.sondaggio_rispondi(uuid, boolean),
  public.sondaggio_conferma(uuid, uuid, text, date),
  public.sondaggio_annulla(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.sondaggio_elenco(uuid),
  public.sondaggio_crea(uuid, text, timestamptz, timestamptz),
  public.sondaggio_aggiungi_opzione(uuid, timestamptz, timestamptz),
  public.sondaggio_rispondi(uuid, boolean),
  public.sondaggio_conferma(uuid, uuid, text, date),
  public.sondaggio_annulla(uuid) TO authenticated;

COMMIT;
