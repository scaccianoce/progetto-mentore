import { withSupabase } from "npm:@supabase/server";

const VIEW = "mentoraggi_google_sheet";

type Mapping = {
  campoSorgente: string;
  colonnaGoogle: string;
};

type RuntimeConfig = {
  scriptUrl: string;
  scriptSecret: string;
  sheetUrl: string;
  sourceView: typeof VIEW;
  idField: string;
  emailField: string;
  mappings: Mapping[];
};

const fallbackMappings: Mapping[] = [
  { campoSorgente: "data_visita", colonnaGoogle: "data_visita" },
  { campoSorgente: "data_visita_1", colonnaGoogle: "data_visita_1" },
  { campoSorgente: "data_visita_2", colonnaGoogle: "data_visita_2" },
  { campoSorgente: "data_focus_group", colonnaGoogle: "data_focus_group" },
  {
    campoSorgente: "data_incontro_finale",
    colonnaGoogle: "data_incontro_finale",
  },
  { campoSorgente: "data_invio_scheda", colonnaGoogle: "data_invio_scheda" },
];

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function requiredString(
  value: unknown,
  field: string,
): string {
  if (typeof value !== "string" || value.trim() === "") {
    throw new Error(`Configurazione Google Sheet non valida: ${field}`);
  }
  return value.trim();
}

function isIdentifier(value: string): boolean {
  return /^[A-Za-z_][A-Za-z0-9_]*$/.test(value);
}

function parseRuntimeConfig(value: unknown): RuntimeConfig {
  if (!isRecord(value)) {
    throw new Error("Configurazione Google Sheet dal database non valida");
  }

  const sourceView = requiredString(value.sorgente_view, "sorgente_view");
  if (sourceView !== VIEW) {
    throw new Error(`Sorgente Google Sheet non supportata: ${sourceView}`);
  }

  const idField = requiredString(value.campo_id, "campo_id");
  const emailField = requiredString(value.campo_email, "campo_email");
  if (!isIdentifier(idField) || !isIdentifier(emailField)) {
    throw new Error("Configurazione Google Sheet: campo identificativo non valido");
  }

  if (!Array.isArray(value.mappature) || value.mappature.length === 0) {
    throw new Error("Configurazione Google Sheet: mappature mancanti");
  }

  const sourceFields = new Set<string>();
  const targetColumns = new Set<string>();
  const mappings = value.mappature.map((item): Mapping => {
    if (!isRecord(item)) {
      throw new Error("Configurazione Google Sheet: mappatura non valida");
    }

    const campoSorgente = requiredString(
      item.campo_sorgente,
      "campo_sorgente",
    );
    const colonnaGoogle = requiredString(
      item.colonna_google,
      "colonna_google",
    );

    if (!isIdentifier(campoSorgente)) {
      throw new Error(
        `Configurazione Google Sheet: campo sorgente non valido: ${campoSorgente}`,
      );
    }
    if (sourceFields.has(campoSorgente)) {
      throw new Error(
        `Configurazione Google Sheet: campo sorgente duplicato: ${campoSorgente}`,
      );
    }
    if (targetColumns.has(colonnaGoogle.toLowerCase())) {
      throw new Error(
        `Configurazione Google Sheet: colonna Google duplicata: ${colonnaGoogle}`,
      );
    }

    sourceFields.add(campoSorgente);
    targetColumns.add(colonnaGoogle.toLowerCase());
    return { campoSorgente, colonnaGoogle };
  });

  return {
    scriptUrl: requiredString(value.script_url, "script_url"),
    scriptSecret: requiredString(value.script_secret, "script_secret"),
    sheetUrl: requiredString(value.sheet_url, "sheet_url"),
    sourceView: VIEW,
    idField,
    emailField,
    mappings,
  };
}

function fallbackConfig(): RuntimeConfig {
  const scriptUrl = Deno.env.get("GOOGLE_SCRIPT_URL");
  const scriptSecret = Deno.env.get("GOOGLE_SCRIPT_SECRET");

  if (!scriptUrl || !scriptSecret) {
    throw new Error(
      "Nessuna configurazione Google Sheet attiva e fallback non configurato",
    );
  }

  return {
    scriptUrl,
    scriptSecret,
    sheetUrl: Deno.env.get("GOOGLE_SHEET_URL") ?? "",
    sourceView: VIEW,
    idField: "mentoraggio_id",
    emailField: "email_unipa",
    mappings: fallbackMappings,
  };
}

export default {
  fetch: withSupabase(
    { auth: "secret:google_sheet_sync" },
    async (req, ctx) => {
      try {
        const payload: unknown = await req.json();
        if (!isRecord(payload) || !isRecord(payload.record)) {
          throw new Error("Evento Supabase non valido");
        }

        const mentoraggioId = payload.record.id;
        if (typeof mentoraggioId !== "string" || mentoraggioId.trim() === "") {
          throw new Error("ID mentoraggio mancante");
        }

        const { data: runtimeData, error: runtimeError } =
          await ctx.supabaseAdmin.rpc(
            "google_sheet_configurazione_runtime",
            { p_sorgente_view: VIEW },
          );

        if (runtimeError) {
          throw new Error(
            `Lettura configurazione Google Sheet: ${runtimeError.message}`,
          );
        }

        const config = runtimeData === null
          ? fallbackConfig()
          : parseRuntimeConfig(runtimeData);

        const columns = [
          ...new Set([
            config.idField,
            config.emailField,
            ...config.mappings.map((mapping) => mapping.campoSorgente),
          ]),
        ];

        const { data: rowData, error: rowError } = await ctx.supabaseAdmin
          .from(config.sourceView)
          .select(columns.join(","))
          .eq(config.idField, mentoraggioId.trim())
          .maybeSingle();

        if (rowError) {
          throw rowError;
        }
        if (!isRecord(rowData)) {
          throw new Error(`Mentoraggio ${mentoraggioId} non trovato`);
        }

        const emailValue = rowData[config.emailField];
        if (typeof emailValue !== "string" || emailValue.trim() === "") {
          throw new Error("Email UniPa mancante");
        }

        const valori: Record<string, unknown> = {};
        for (const mapping of config.mappings) {
          valori[mapping.colonnaGoogle] =
            rowData[mapping.campoSorgente] ?? "";
        }

        const mappingEmail = config.mappings.find(
          (mapping) => mapping.campoSorgente === config.emailField,
        );
        const scriptResponse = await fetch(config.scriptUrl, {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            secret: config.scriptSecret,
            email: emailValue.trim(),
            ...(mappingEmail
              ? { colonna_email: mappingEmail.colonnaGoogle }
              : {}),
            sheet_url: config.sheetUrl,
            valori,
          }),
        });

        const responseText = await scriptResponse.text();
        let result: unknown;
        try {
          result = JSON.parse(responseText);
        } catch {
          throw new Error(`Risposta Apps Script non valida: ${responseText}`);
        }

        if (!isRecord(result)) {
          throw new Error("Risposta Apps Script non valida");
        }
        if (!scriptResponse.ok || result.ok !== true) {
          const errorMessage = typeof result.error === "string"
            ? result.error
            : `Errore Apps Script: HTTP ${scriptResponse.status}`;
          throw new Error(errorMessage);
        }

        return Response.json({
          ok: true,
          mentoraggio_id: mentoraggioId,
          email: emailValue.trim(),
          riga_google: result.riga,
        });
      } catch (error) {
        console.error("Errore sincronizzazione Google Sheet:", error);

        return Response.json(
          {
            ok: false,
            error: error instanceof Error ? error.message : "Errore sconosciuto",
          },
          { status: 500 },
        );
      }
    },
  ),
};
