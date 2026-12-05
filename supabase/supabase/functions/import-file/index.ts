import { createClient } from 'npm:@supabase/supabase-js@^2'
import { corsHeaders } from 'npm:@supabase/supabase-js@^2/cors'
import * as XLSX from 'npm:xlsx@0.18.5'

import {
  admin,
  createUser,
  getCaller,
  messaggioErrore,
  rollbackUser,
} from './user-admin.ts'

type ImportType = 'partecipanti' | 'insegnamenti'

type ImportResult = {
  ok: boolean
  tipo: ImportType
  totale: number
  creati: number
  errori: number
  dettagli: Array<Record<string, unknown>>
}

type SpreadsheetRow = Record<string, unknown>

/**
 * Crea una risposta JSON con gli header CORS.
 */
function jsonResponse(
  data: unknown,
  status = 200,
): Response {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      ...corsHeaders,
      'Content-Type': 'application/json',
    },
  })
}

/**
 * Converte un valore della tabella in una stringa pulita.
 */
function stringValue(
  value: unknown,
): string {
  return value == null ? '' : String(value).trim()
}

/**
 * Converte un valore numerico proveniente da CSV o XLSX.
 */
function numberValue(
  value: unknown,
): number | null {
  if (value == null || value === '') {
    return null
  }

  const number = Number(
    String(value).replace(',', '.').trim(),
  )

  return Number.isFinite(number) ? number : null
}

/**
 * Verifica che il file abbia un'estensione supportata.
 */
function verificaEstensioneFile(
  filename: string,
): void {
  const lowerName = filename.toLowerCase()

  const supportato =
    lowerName.endsWith('.csv') ||
    lowerName.endsWith('.xlsx') ||
    lowerName.endsWith('.xls')

  if (!supportato) {
    throw new Error(
      'Formato non supportato. Usa un file CSV, XLS o XLSX.',
    )
  }
}

/**
 * Legge il primo foglio del file e lo converte in un array di oggetti.
 *
 * La prima riga del file deve contenere i nomi delle colonne.
 */
async function leggiFile(
  file: File,
): Promise<SpreadsheetRow[]> {
  verificaEstensioneFile(file.name)

  const buffer = await file.arrayBuffer()

  const workbook = XLSX.read(buffer, {
    type: 'array',
    cellDates: false,
  })

  const firstSheetName =
    workbook.SheetNames[0]

  if (!firstSheetName) {
    throw new Error(
      'Il file non contiene alcun foglio.',
    )
  }

  const worksheet =
    workbook.Sheets[firstSheetName]

  const rows = XLSX.utils.sheet_to_json<
    SpreadsheetRow
  >(worksheet, {
    defval: null,
    raw: false,
  })

  if (rows.length === 0) {
    throw new Error(
      'Il file non contiene righe da importare.',
    )
  }

  return rows
}

/**
 * Inserisce una partecipazione annuale per un utente.
 */
async function creaPartecipazioneAnnuale(
  userId: string,
  annoAccademico: string,
): Promise<void> {
  const { error } = await admin
    .from('partecipazioni_annuali')
    .upsert(
      {
        user_id: userId,
        anno_accademico: annoAccademico,
        stato: 'confermato',
        confermato_at: new Date().toISOString(),
      },
      {
        onConflict: 'user_id,anno_accademico',
      },
    )

  if (error) {
    throw new Error(
      `Partecipazione annuale: ${error.message}`,
    )
  }
}

/**
 * Rimuove dai dati del foglio le colonne tecniche
 * che non devono essere copiate nell'anagrafica.
 */
function preparaDatiAnagrafica(
  row: SpreadsheetRow,
): Record<string, unknown> {
  const {
    id: _id,
    user_id: _userId,
    password_temporanea: _password,
    email: _email,
    email_unipa: _emailUnipa,
    importato: _importato,
    errore: _errore,
    created_at: _createdAt,
    imported_at: _importedAt,
    anno_accademico: _annoAccademico,
    ...dati
  } = row

  return dati
}

/**
 * Importa una singola riga come partecipante.
 */
async function importaPartecipante(
  row: SpreadsheetRow,
  annoAccademico: string,
): Promise<Record<string, unknown>> {
  const email =
    stringValue(
      row.email_unipa ?? row.email,
    )

  const password =
    stringValue(
      row.password_temporanea ??
        row.password,
    )

  const nome =
    stringValue(row.nome)

  const cognome =
    stringValue(row.cognome)

  if (!email) {
    throw new Error('Email mancante.')
  }

  if (!password || password.length < 8) {
    throw new Error(
      'Password temporanea non valida: minimo 8 caratteri.',
    )
  }

  if (!nome) {
    throw new Error('Nome mancante.')
  }

  if (!cognome) {
    throw new Error('Cognome mancante.')
  }

  const { data: existingUser, error: existingError } =
    await admin
      .from('anagrafica')
      .select('user_id')
      .ilike('email_unipa', email)
      .maybeSingle()

  if (existingError) {
    throw new Error(
      `Controllo email esistente: ${
        existingError.message
      }`,
    )
  }

  if (existingUser) {
    throw new Error(
      `Email già presente: ${email}`,
    )
  }

  const datiAnagrafica =
    preparaDatiAnagrafica(row)

  const created = await createUser({
    email,
    password,
    role: 'participant',
    anagrafica: {
      ...datiAnagrafica,
      nome,
      cognome,
      email_unipa: email,
    },
    anagraficaRiservata: {
      attivo: true,
    },
  })

  try {
    await creaPartecipazioneAnnuale(
      created.id,
      annoAccademico,
    )
  } catch (error) {
    await rollbackUser(created.id)
    throw error
  }

  return {
    email,
    user_id: created.id,
    stato: 'creato',
  }
}

/**
 * Elimina i dati creati per un insegnamento
 * quando la creazione del mentoraggio fallisce.
 */
async function rollbackInsegnamento(
  insegnamentoId: string | null,
  mentoraggioId: string | null,
): Promise<void> {
  if (mentoraggioId) {
    const { error } = await admin
      .from('mentoraggi')
      .delete()
      .eq('id', mentoraggioId)

    if (error) {
      throw new Error(
        `Rollback mentoraggio: ${error.message}`,
      )
    }
  }

  if (insegnamentoId) {
    const { error } = await admin
      .from('insegnamenti')
      .delete()
      .eq('id', insegnamentoId)

    if (error) {
      throw new Error(
        `Rollback insegnamento: ${error.message}`,
      )
    }
  }
}

/**
 * Importa una singola riga come insegnamento
 * e crea il relativo mentoraggio annuale.
 */
async function importaInsegnamento(
  row: SpreadsheetRow,
  annoAccademico: string,
): Promise<Record<string, unknown>> {
  const emailDocente =
    stringValue(row.email_docente)

  const nomeInsegnamento =
    stringValue(
      row.insegnamento ??
        row.nome_insegnamento,
    )

  const semestre =
    numberValue(row.semestre)

  if (!emailDocente) {
    throw new Error(
      'Email docente mancante.',
    )
  }

  if (!nomeInsegnamento) {
    throw new Error(
      'Nome insegnamento mancante.',
    )
  }

  if (semestre === null) {
    throw new Error(
      'Semestre mancante o non numerico.',
    )
  }

  const {
    data: docente,
    error: docenteError,
  } = await admin
    .from('anagrafica')
    .select('user_id, email_unipa')
    .ilike('email_unipa', emailDocente)
    .maybeSingle()

  if (docenteError) {
    throw new Error(
      `Ricerca docente: ${docenteError.message}`,
    )
  }

  if (!docente?.user_id) {
    throw new Error(
      `Docente non trovato: ${emailDocente}`,
    )
  }

  let insegnamentoId: string | null = null
  let mentoraggioId: string | null = null

  try {
    const {
      data: insegnamento,
      error: insegnamentoError,
    } = await admin
      .from('insegnamenti')
      .insert({
        docente_id: docente.user_id,
        insegnamento: nomeInsegnamento,
        semestre,
        cfu: numberValue(row.cfu),
        ore: numberValue(row.ore),
        cds: stringValue(row.cds) || null,
        anno_erogazione:
          stringValue(row.anno_erogazione) || null,
      })
      .select('id')
      .single()

    if (insegnamentoError) {
      throw new Error(
        `Insegnamento: ${
          insegnamentoError.message
        }`,
      )
    }

    insegnamentoId =
      String(insegnamento.id)

    const {
      data: mentoraggio,
      error: mentoraggioError,
    } = await admin
      .from('mentoraggi')
      .insert({
        insegnamento_id: insegnamentoId,
        anno_accademico: annoAccademico,
      })
      .select('id')
      .single()

    if (mentoraggioError) {
      throw new Error(
        `Mentoraggio: ${
          mentoraggioError.message
        }`,
      )
    }

    mentoraggioId =
      String(mentoraggio.id)

    return {
      email_docente: emailDocente,
      insegnamento: nomeInsegnamento,
      insegnamento_id: insegnamentoId,
      mentoraggio_id: mentoraggioId,
      stato: 'creato',
    }
  } catch (error) {
    try {
      await rollbackInsegnamento(
        insegnamentoId,
        mentoraggioId,
      )
    } catch (rollbackError) {
      throw new Error(
        `${messaggioErrore(error)} | ${
          messaggioErrore(rollbackError)
        }`,
      )
    }

    throw error
  }
}

/**
 * Importa tutte le righe come partecipanti o insegnamenti.
 *
 * Ogni riga viene elaborata separatamente:
 * un errore non interrompe le righe successive.
 */
async function eseguiImportazione(
  rows: SpreadsheetRow[],
  tipo: ImportType,
  annoAccademico: string,
): Promise<ImportResult> {
  let creati = 0
  let errori = 0

  const dettagli: Array<
    Record<string, unknown>
  > = []

  for (let index = 0; index < rows.length; index++) {
    const row = rows[index]

    try {
      const risultato =
        tipo === 'partecipanti'
          ? await importaPartecipante(
              row,
              annoAccademico,
            )
          : await importaInsegnamento(
              row,
              annoAccademico,
            )

      creati++
      dettagli.push({
        riga: index + 2,
        ...risultato,
      })
    } catch (error) {
      errori++

      dettagli.push({
        riga: index + 2,
        stato: 'errore',
        errore: messaggioErrore(error),
      })
    }
  }

  return {
    ok: errori === 0,
    tipo,
    totale: rows.length,
    creati,
    errori,
    dettagli,
  }
}

/**
 * Gestisce upload, autenticazione e importazione del file.
 */
Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', {
      headers: corsHeaders,
    })
  }

  if (req.method !== 'POST') {
    return jsonResponse(
      {
        error: 'Metodo non consentito.',
      },
      405,
    )
  }

  try {
    const caller = await getCaller(req)

    if (caller.role !== 'owner') {
      return jsonResponse(
        {
          error:
            'Solo un owner può eseguire importazioni massive.',
        },
        403,
      )
    }

    const formData = await req.formData()

    const file = formData.get('file')
    const tipo = stringValue(
      formData.get('tipo'),
    ) as ImportType

    const annoAccademico =
      stringValue(
        formData.get('anno_accademico'),
      ) || '2026-27'

    if (!(file instanceof File)) {
      return jsonResponse(
        {
          error:
            'È necessario allegare un file nel campo "file".',
        },
        400,
      )
    }

    if (
      tipo !== 'partecipanti' &&
      tipo !== 'insegnamenti'
    ) {
      return jsonResponse(
        {
          error:
            'Il campo "tipo" deve essere "partecipanti" oppure "insegnamenti".',
        },
        400,
      )
    }

    const rows = await leggiFile(file)

    const risultato = await eseguiImportazione(
      rows,
      tipo,
      annoAccademico,
    )

    return jsonResponse(risultato)
  } catch (error) {
    console.error('Errore import-file:', error)

    return jsonResponse(
      {
        ok: false,
        error: messaggioErrore(error),
      },
      500,
    )
  }
})