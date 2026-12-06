BEGIN;

-- Rimuove le tabelle di staging e gli eventuali dati residui.
DROP TABLE IF EXISTS public.import_mentoraggi_csv_20260918;
DROP TABLE IF EXISTS public.import_insegnamenti;
DROP TABLE IF EXISTS public.import_partecipanti;

COMMIT;
