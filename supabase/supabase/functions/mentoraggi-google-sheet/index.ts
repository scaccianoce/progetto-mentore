import { withSupabase } from "npm:@supabase/server";

export default {
  // Protegge la funzione usando il secret configurato:
  // google_sheet_sync
  fetch: withSupabase(
    { auth: "secret:google_sheet_sync" },

    async (req, ctx) => {
      try {
        // Legge il corpo della richiesta ricevuta da Supabase
        const payload = await req.json();

        // Recupera l'ID del mentoraggio dal record dell'evento
        const mentoraggioId = payload.record?.id;

        if (!mentoraggioId) {
          throw new Error("ID mentoraggio mancante");
        }

        // Cerca il mentoraggio nella view Supabase
        const { data, error } = await ctx.supabaseAdmin
          .from("mentoraggi_google_sheet")
          .select(`
            mentoraggio_id,
            email_unipa,
            data_visita_1,
            data_visita_2,
            data_focus_group,
            data_incontro_finale,
            data_invio_scheda
          `)
          .eq("mentoraggio_id", mentoraggioId)
          .maybeSingle();

        // Interrompe l'esecuzione se Supabase restituisce un errore
        if (error) {
          throw error;
        }

        // Verifica che il mentoraggio esista
        if (!data) {
          throw new Error(
            `Mentoraggio ${mentoraggioId} non trovato`,
          );
        }

        // L'email viene utilizzata da Apps Script
        // per individuare la riga corretta nel Google Sheet
        if (!data.email_unipa) {
          throw new Error("Email UniPa mancante");
        }

        // Recupera URL e secret di Google Apps Script
        const scriptUrl = Deno.env.get("GOOGLE_SCRIPT_URL");
        const scriptSecret = Deno.env.get("GOOGLE_SCRIPT_SECRET");

        if (!scriptUrl || !scriptSecret) {
          throw new Error(
            "Configurazione Google Apps Script mancante",
          );
        }

        // Invia i dati a Google Apps Script
        const response = await fetch(scriptUrl, {
          method: "POST",

          headers: {
            "Content-Type": "application/json",
          },


          body: JSON.stringify({
            // Secret per autorizzare la richiesta
            secret: scriptSecret,
            // Nome del file google sheet
            sheet_file_name: Deno.env.get("GOOGLE_SHEET_FILE_NAME"),
            // nome della scheda/foglio interno
            sheet_name: Deno.env.get("GOOGLE_SHEET_SHEET_NAME"),

            // Dati utilizzati da Apps Script
            email: data.email_unipa,

            sheet_url: Deno.env.get("GOOGLE_SHEET_URL"),

            // Valori da scrivere nel Google Sheet
            valori: {
              data_visita_1: data.data_visita_1,
              data_visita_2: data.data_visita_2,
              data_focus_group: data.data_focus_group,
              data_incontro_finale: data.data_incontro_finale,
              data_invio_scheda: data.data_invio_scheda,
            }
          }),
        });

        // Legge la risposta restituita da Apps Script
        const testo = await response.text();

        let risultato;

        // Converte la risposta da testo a JSON
        try {
          risultato = JSON.parse(testo);
        } catch {
          throw new Error(
            `Risposta Apps Script non valida: ${testo}`,
          );
        }

        // Verifica il codice HTTP e il risultato restituito
        if (!response.ok || !risultato.ok) {
          throw new Error(
            risultato.error ??
              `Errore Apps Script: HTTP ${response.status}`,
          );
        }

        // Restituisce una risposta positiva
        return Response.json({
          ok: true,
          mentoraggio_id: mentoraggioId,
          email: data.email_unipa,
          riga_google: risultato.riga,
        });
      } catch (error) {
        // Scrive l'errore nei log della Edge Function
        console.error(error);

        // Restituisce una risposta di errore
        return Response.json(
          {
            ok: false,
            error: error instanceof Error
              ? error.message
              : "Errore sconosciuto",
          },
          { status: 500 },
        );
      }
    },
  ),
};