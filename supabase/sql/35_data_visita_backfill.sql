-- Allineamento iniziale del nuovo modello JSON con i dati storici.
-- Non elimina e non modifica data_visita_1..4.

UPDATE public.mentoraggi m
SET data_visita = src.visite
FROM (
  SELECT
    m0.id,
    coalesce(
      (
        SELECT jsonb_agg(
          jsonb_build_object(
            'data', x.data_visita::text,
            'tipo', coalesce(mm.tipo::text, 'mentor'),
            'user_id', mm.mentore_id::text
          ) ORDER BY x.posizione, mm.mentore_id
        )
        FROM (
          VALUES
            (1, m0.data_visita_1),
            (2, m0.data_visita_2),
            (3, m0.data_visita_3),
            (4, m0.data_visita_4)
        ) AS x(posizione, data_visita)
        JOIN LATERAL (
          SELECT mm1.mentore_id, mm1.tipo
          FROM public.mentoraggio_mentori mm1
          WHERE mm1.mentoraggio_id = m0.id
          ORDER BY CASE WHEN lower(mm1.tipo::text) = 'mentor' THEN 0 ELSE 1 END,
                   mm1.mentore_id
          OFFSET x.posizione - 1 LIMIT 1
        ) mm ON true
        WHERE x.data_visita IS NOT NULL
      ),
      '[]'::jsonb
    ) AS visite
  FROM public.mentoraggi m0
) src
WHERE m.id = src.id
  AND (
    m.data_visita IS NULL
    OR jsonb_typeof(m.data_visita) <> 'array'
    OR jsonb_array_length(m.data_visita) = 0
  )
  AND (
    m.data_visita_1 IS NOT NULL
    OR m.data_visita_2 IS NOT NULL
    OR m.data_visita_3 IS NOT NULL
    OR m.data_visita_4 IS NOT NULL
  );

COMMENT ON COLUMN public.mentoraggi.data_visita IS
  'Elenco JSON delle visite: [{data: YYYY-MM-DD, tipo: mentor|senior, user_id: UUID}]. I campi data_visita_1..4 restano legacy.';
