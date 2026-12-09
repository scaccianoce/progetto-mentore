-- Conferma dei sondaggi visita sul nuovo elenco JSON.
-- I campi data_visita_1..4 restano supportati per i sondaggi storici.

CREATE OR REPLACE FUNCTION public.sondaggio_conferma(
  p_sondaggio_id uuid,
  p_opzione_id uuid,
  p_campo text,
  p_valore_atteso date
) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_s public.sondaggi_mentoraggio%ROWTYPE;
  v_o public.sondaggi_mentoraggio_opzioni%ROWTYPE;
  v_m public.mentoraggi%ROWTYPE;
  v_valore date;
  v_data date;
  v_user_id uuid;
  v_visite jsonb;
BEGIN
  SELECT * INTO v_s FROM public.sondaggi_mentoraggio
  WHERE id = p_sondaggio_id FOR UPDATE;
  IF NOT FOUND OR auth.uid() IS NULL OR v_s.creato_da IS DISTINCT FROM auth.uid()
     OR v_s.stato <> 'aperto'
     OR NOT EXISTS (SELECT 1 FROM public.mentoraggio_mentori
       WHERE mentoraggio_id = v_s.mentoraggio_id AND mentore_id = auth.uid()
         AND tipo::text = 'mentor')
     OR NOT public.mentoraggio_anno_corrente(v_s.mentoraggio_id) THEN
    RAISE EXCEPTION 'Operazione non autorizzata o sondaggio non aperto.';
  END IF;
  SELECT * INTO v_o FROM public.sondaggi_mentoraggio_opzioni
  WHERE id = p_opzione_id AND sondaggio_id = v_s.id;
  IF NOT FOUND OR v_o.inizio <= now() THEN
    RAISE EXCEPTION 'Opzione non valida o trascorsa.';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.sondaggio_partecipanti(v_s.mentoraggio_id, v_s.tipo))
     OR EXISTS (SELECT 1 FROM public.sondaggio_partecipanti(v_s.mentoraggio_id, v_s.tipo) p
       WHERE NOT EXISTS (SELECT 1 FROM public.sondaggi_mentoraggio_risposte r
         WHERE r.opzione_id = v_o.id AND r.user_id = p.user_id AND r.disponibile)) THEN
    RAISE EXCEPTION 'Tutti i partecipanti devono risultare disponibili.';
  END IF;
  SELECT * INTO STRICT v_m FROM public.mentoraggi
  WHERE id = v_s.mentoraggio_id FOR UPDATE;

  IF v_s.tipo = 'visita' AND p_campo LIKE 'data_visita:%' THEN
    v_user_id := substring(p_campo FROM 13)::uuid;
    IF NOT EXISTS (SELECT 1 FROM public.mentoraggio_mentori
      WHERE mentoraggio_id = v_m.id AND mentore_id = v_user_id) THEN
      RAISE EXCEPTION 'Mentore non assegnato al mentoraggio.';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(coalesce(v_m.data_visita, '[]'::jsonb)) e
      WHERE e->>'user_id' = v_user_id::text
        AND (e->>'data')::date IS NOT DISTINCT FROM p_valore_atteso) THEN
      RAISE EXCEPTION 'La data della visita è cambiata: ricarica e conferma nuovamente.';
    END IF;
    v_data := (v_o.inizio AT TIME ZONE 'Europe/Rome')::date;
    SELECT coalesce(jsonb_agg(
      CASE WHEN e->>'user_id' = v_user_id::text
        THEN jsonb_set(e, '{data}', to_jsonb(v_data::text)) ELSE e END
      ORDER BY ord), '[]'::jsonb)
    INTO v_visite
    FROM jsonb_array_elements(coalesce(v_m.data_visita, '[]'::jsonb)) WITH ORDINALITY x(e, ord);
    UPDATE public.mentoraggi SET data_visita = v_visite WHERE id = v_m.id;
  ELSIF v_s.tipo = 'visita' AND p_campo IN ('data_visita_1','data_visita_2','data_visita_3','data_visita_4') THEN
    v_valore := CASE p_campo WHEN 'data_visita_1' THEN v_m.data_visita_1
      WHEN 'data_visita_2' THEN v_m.data_visita_2 WHEN 'data_visita_3' THEN v_m.data_visita_3
      ELSE v_m.data_visita_4 END;
    IF v_valore IS DISTINCT FROM p_valore_atteso THEN RAISE EXCEPTION 'La data nel mentoraggio è cambiata: ricarica e conferma nuovamente.'; END IF;
    v_data := (v_o.inizio AT TIME ZONE 'Europe/Rome')::date;
    EXECUTE format('UPDATE public.mentoraggi SET %I = $1 WHERE id = $2', p_campo) USING v_data, v_m.id;
  ELSIF v_s.tipo IN ('studenti','finale') AND p_campo IN ('data_focus_group','data_incontro_finale') THEN
    v_valore := CASE p_campo WHEN 'data_focus_group' THEN v_m.data_focus_group ELSE v_m.data_incontro_finale END;
    IF v_valore IS DISTINCT FROM p_valore_atteso THEN RAISE EXCEPTION 'La data nel mentoraggio è cambiata: ricarica e conferma nuovamente.'; END IF;
    v_data := (v_o.inizio AT TIME ZONE 'Europe/Rome')::date;
    EXECUTE format('UPDATE public.mentoraggi SET %I = $1 WHERE id = $2', p_campo) USING v_data, v_m.id;
  ELSIF v_s.tipo = 'confronto' AND p_campo IS NULL THEN
    NULL;
  ELSE
    RAISE EXCEPTION 'Campo del mentoraggio non valido per il tipo di incontro.';
  END IF;

  UPDATE public.sondaggi_mentoraggio SET stato = 'confermato', opzione_confermata = p_opzione_id,
    campo_mentoraggio = p_campo WHERE id = v_s.id;
  PERFORM public.sondaggio_accoda_notifica(v_s.id, false);
END;
$$;

REVOKE ALL ON FUNCTION public.sondaggio_conferma(uuid, uuid, text, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.sondaggio_conferma(uuid, uuid, text, date) TO authenticated;
