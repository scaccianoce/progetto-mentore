import { createClient } from 'npm:@supabase/supabase-js@2'

// Header condivisi da tutte le risposte HTTP della funzione.
const CORS_HEADERS = {'Access-Control-Allow-Origin': '*','Access-Control-Allow-Headers':'authorization, x-client-info, apikey, content-type, x-cron-secret','Access-Control-Allow-Methods': 'POST, OPTIONS',}
// Tag HTML ammessi nei messaggi inviati agli utenti.
const TAG_HTML_CONSENTITI = new Set(['b', 'strong','i','em','u','small','big','br','p','ul','ol','li','a',])
// Dopo questo numero di giorni senza accesso, un dispositivo viene disattivato. Il record non viene eliminato e può quindi essere riattivato in seguito.
const GIORNI_DISPOSITIVO_INATTIVO = 180

// Rappresenta i due modi autorizzati di chiamare la funzione.
type Chiamante =
  | { tipo: 'cron' }
  | { tipo: 'utente'; userId: string }

// Campi del messaggio recuperato dalla tabella notifiche_messaggi.
type Messaggio = {
  id: string
  titolo: string | null
  messaggio: string | null
  invia_push: boolean | null
  invia_email: boolean | null
  programmata_per: string | null
  stato: string
  created_at: string
}

// Destinatario selezionato per l'invio push.
type DestinatarioPush = {
  id: string
  user_id: string
  push_stato: string | null
}

// Destinatario selezionato per l'invio email.
type CandidatoEmail = {
  id: string
  user_id: string
  email_tentativi: number | null
}

// Dispositivo mobile registrato per un utente.
type Dispositivo = {
  id: string
  user_id: string
  token: string
  ultimo_accesso: string | null
}

// Risultato restituito dal servizio interno di invio push.
type EsitoPush = {
  ok: boolean
  status: number
  result: unknown
}

// FUNZIONI UTILITA' GENERALE
// Crea una risposta HTTP in formato JSON con gli header CORS.
function json(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), {status,headers: {...CORS_HEADERS,'Content-Type': 'application/json',},})
}

// Estrae un messaggio leggibile da un errore sconosciuto.
function errorMessage(error: unknown): string {
  if (error instanceof Error) return error.message
  if (typeof error === 'object' && error !== null) {
    const value = error as Record<string, unknown>
    if (typeof value.message === 'string') return value.message
    try {return JSON.stringify(error)} catch (_) {return String(error)}
  }
  return String(error)
}

// Codifica i caratteri speciali per inserirli in HTML in sicurezza.
function escapeHtml(value: string): string {
  return value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;')
}

// Accetta solo URL HTTP/HTTPS validi per i link dei messaggi.
function sanitizeLinkHref(value: string): string | null {
  try {
    const url = new URL(value.trim())
    if (url.protocol !== 'https:' && url.protocol !== 'http:') return null
    return url.toString()
  } catch (_) {
    return null
  }
}

// Rimuove HTML non autorizzato e mantiene solo la formattazione consentita.
function sanitizeRichTextHtml(input: string): string {
  const source = input.replaceAll('\r\n', '\n')
  const tokens = source.split(/(<[^>]+>)/g)
  const out: string[] = []

  for (const token of tokens) {
    if (!token) continue

    if (token.startsWith('<') && token.endsWith('>')) {
      const match = token.match(/^<\s*(\/?)\s*([a-zA-Z0-9]+)\b[^>]*>$/)
      if (!match) continue

      const chiusura = match[1] === '/'
      const tag = match[2].toLowerCase()
      if (!TAG_HTML_CONSENTITI.has(tag)) continue

      if (tag === 'a') {
        if (chiusura) {out.push('</a>') 
          continue
        }
        const hrefMatch = token.match(/\bhref\s*=\s*(?:"([^"]*)"|'([^']*)')/i,)
        const href = sanitizeLinkHref(hrefMatch?.[1] ?? hrefMatch?.[2] ?? '')
        if (href == null) continue
        out.push(`<a href="${escapeHtml(href)}" target="_blank" rel="noopener noreferrer">`,)
      } else if (tag === 'br') {
        out.push('<br>')
      } else {
        out.push(chiusura ? `</${tag}>` : `<${tag}>`)
      }
      continue
    }
    out.push(escapeHtml(token).replaceAll('\n', '<br>'))
  }
  return out.join('')
}

// Converte le principali entità HTML nei caratteri corrispondenti.
function decodeHtmlEntities(value: string): string {
  return value
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&#39;', "'")
    .replaceAll('&quot;', '"')
    .replaceAll('&gt;', '>')
    .replaceAll('&lt;', '<')
    .replaceAll('&amp;', '&')
}

// Converte il messaggio HTML nella versione testuale per email e notifiche push.
function richTextToPlainText(html: string): string {
  const withBreaks = html
    .replaceAll(/<a\s+[^>]*href="([^"]+)"[^>]*>(.*?)<\/a>/gis,'$2 ($1)',)
    .replaceAll(/<\s*br\s*\/?>/gi, '\n')
    .replaceAll(/<\s*\/p\s*>/gi, '\n\n')
    .replaceAll(/<\s*p\s*>/gi, '')
    .replaceAll(/<\s*li\s*>/gi, '- ')
    .replaceAll(/<\s*\/li\s*>/gi, '\n')
    .replaceAll(/<\s*\/?(ul|ol|b|strong|i|em|u|small|big)\s*>/gi, '')
    .replaceAll(/<[^>]+>/g, '')
  return decodeHtmlEntities(withBreaks).replaceAll(/\n{3,}/g, '\n\n').trim()
}

// Recupera la chiave amministrativa Supabase dalle variabili d'ambiente.
function parseSecretKey(): string {
  const direct = Deno.env.get('PROJECT_SECRET_KEY')?.trim()
  if (direct) return direct

  const mapRaw = Deno.env.get('SUPABASE_SECRET_KEYS')
  if (mapRaw) {
    try {
      const values = JSON.parse(mapRaw)
      if (typeof values?.default === 'string' && values.default.length > 0) {
        return values.default
      }
    } catch (_) {
      // Messaggio esplicito sotto.
    }
  }

  throw new Error(
    'Secret key Supabase non configurata. Usa SUPABASE_SECRET_KEYS oppure PROJECT_SECRET_KEY.',
  )
}

// FUNZIONI AUTENTICAZIONE
// Verifica se la richiesta proviene dal Cron o da un utente autorizzato.
async function verificaChiamante(req: Request,supabaseAdmin: ReturnType<typeof createClient>,): Promise<Chiamante> {
  const cronSecret = Deno.env.get('NOTIFICHE_CRON_SECRET')?.trim()
  if (
    cronSecret &&
    req.headers.get('x-cron-secret') === cronSecret
  ) {
    return { tipo: 'cron' }
  }

  const authHeader = req.headers.get('Authorization')
  const apiKey = req.headers.get('apikey')
  if (!authHeader || !apiKey) throw new Error('Utente non autenticato')

  const accessToken = authHeader.replace(/^Bearer\s+/i, '').trim()
  if (!accessToken) throw new Error('Token utente mancante')

  const userClient = createClient(Deno.env.get('SUPABASE_URL')!, apiKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  })

  const { data: userData, error: userError } =
    await userClient.auth.getUser(accessToken)
  if (userError || !userData.user) {
    throw new Error(
      `Token utente non valido: ${userError?.message ?? 'utente assente'}`,
    )
  }

  const { data: roleRow, error: roleError } = await supabaseAdmin
    .from('user_roles')
    .select('role')
    .eq('user_id', userData.user.id)
    .maybeSingle()

  if (roleError) throw roleError
  if (roleRow?.role !== 'owner' && roleRow?.role !== 'organizer') {
    throw new Error('Operazione consentita solo a owner o organizer')
  }

  return { tipo: 'utente', userId: userData.user.id }
}

// FUNZIONI INVIO PUSH/EMAIL
// Invia una notifica push alla funzione interna dedicata a Firebase.
async function inviaFcm(token: string,titolo: string,corpo: string,): Promise<EsitoPush> {
  const response = await fetch(
    `${Deno.env.get('SUPABASE_URL')}/functions/v1/send-notifiche-push`,
    {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'x-notifiche-internal-secret': Deno.env.get('NOTIFICHE_INTERNAL_SECRET') ?? '',
      },
      body: JSON.stringify({
        token,
        titolo,
        messaggio: corpo,
      }),
    },
  )

  const result = await response.json().catch(() => ({}))
  return { ok: response.ok, status: response.status, result }
}

// Invia una email tramite la funzione interna send-email.
async function inviaSmtpEmail(to: string,subject: string,textBody: string,htmlBody: string,) {
  try {
    const response = await fetch(
      `${Deno.env.get('SUPABASE_URL')}/functions/v1/send-email`,
      {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'x-notifiche-internal-secret': Deno.env.get('NOTIFICHE_INTERNAL_SECRET') ?? '',
        },
        body: JSON.stringify({ to, subject, html: htmlBody, text: textBody }),
      },
    )
    const result = await response.json().catch(() => ({}))
    return { ok: response.ok && result?.ok !== false, status: response.status, result }
  } catch (error) {
    return {
      ok: false,
      status: 500,
      result: { message: errorMessage(error) },
    }
  }
}

// Invia le email pronte e aggiorna l'esito di ciascun destinatario.
async function inviaEmailMessaggio(supabaseAdmin: ReturnType<typeof createClient>,messaggio: Messaggio,) {
  const titoloMessaggio = String(messaggio.titolo ?? 'Notifica')
  const corpoHtml = sanitizeRichTextHtml(String(messaggio.messaggio ?? ''))
  const corpoText = richTextToPlainText(corpoHtml)

  const oggi = new Date().toISOString().slice(0, 10)
  const nowIso = new Date().toISOString()

  const { data: candidati, error: candidatiError } = await supabaseAdmin
    .from('notifiche_destinatari')
    .select('id, user_id, email_tentativi')
    .eq('messaggio_id', messaggio.id)
    .eq('email_stato', 'in_coda')
    .lte('email_programmata_per', oggi)

  if (candidatiError) throw candidatiError

  const userIds = [
    ...new Set((candidati ?? []).map((d: { user_id: string }) => d.user_id)),
  ]
  const emailPerUtente = new Map<string, string>()

  if (userIds.length > 0) {
    const { data: anagrafiche, error: anagraficheError } = await supabaseAdmin
      .from('anagrafica')
      .select('user_id, email_unipa')
      .in('user_id', userIds)
    if (anagraficheError) throw anagraficheError

    for (const r of anagrafiche ?? []) {
      const email = r.email_unipa?.toString().trim()
      if (email) emailPerUtente.set(r.user_id, email)
    }
  }

  let inviate = 0
  let fallite = 0
  let senzaEmail = 0
  for (const candidato of (candidati ?? []) as CandidatoEmail[]) {
    const tentativi = Number(candidato.email_tentativi ?? 0)
    const emailDestinatario = emailPerUtente.get(candidato.user_id)

    if (!emailDestinatario) {
      senzaEmail++
      await aggiornaDestinatario(supabaseAdmin, candidato.id, {
        email_stato: 'fallita',
        email_tentativi: tentativi + 1,
        email_errore: 'Email destinatario assente in anagrafica.',
      })
      continue
    }

    const esito = await inviaSmtpEmail(
      emailDestinatario,
      titoloMessaggio,
      corpoText,
      corpoHtml,
    )

    if (esito.ok) {
      inviate++
      await aggiornaDestinatario(supabaseAdmin, candidato.id, {
        email_stato: 'inviata',
        email_tentativi: tentativi + 1,
        email_inviata_at: nowIso,
        email_errore: null,
      })
    } else {
      fallite++
      await aggiornaDestinatario(supabaseAdmin, candidato.id, {
        email_stato: 'fallita',
        email_tentativi: tentativi + 1,
        email_errore: JSON.stringify(esito.result).slice(0, 4000),
      })
    }
  }

  return {
    pronte: (candidati ?? []).length,
    inviate,
    fallite,
    senza_email: senzaEmail,
  }
}

// FUNZIONI GESTIONE DESTINATARI E DISPOSITIVI
// Genera nel database i destinatari del messaggio tramite una funzione RPC.
async function generaDestinatari(supabaseAdmin: ReturnType<typeof createClient>,messaggioId: string,) {
  const { data, error } = await supabaseAdmin.rpc(
    'notifiche_genera_destinatari',
    { p_messaggio_id: messaggioId },
  )
  if (error) throw error
  return Number(data ?? 0)
}

// Pianifica le email rispettando il limite giornaliero configurato.
async function pianificaEmailMessaggio(supabaseAdmin: ReturnType<typeof createClient>,messaggioId: string,) {
  const { data, error } = await supabaseAdmin.rpc(
    'notifiche_email_pianifica_messaggio',
    {
      p_messaggio_id: messaggioId,
      p_limite_giornaliero: 90,
    },
  )
  if (error) throw error

  const oggi = new Date().toISOString().slice(0, 10)
  const { count, error: countError } = await supabaseAdmin
    .from('notifiche_destinatari')
    .select('*', { count: 'exact', head: true })
    .eq('messaggio_id', messaggioId)
    .eq('email_stato', 'in_coda')
    .lte('email_programmata_per', oggi)

  if (countError) throw countError

  return {
    pianificate: Number(data ?? 0),
    pronteOggi: Number(count ?? 0),
  }
}

// Aggiorna un destinatario e interrompe il flusso se Supabase restituisce un errore.
async function aggiornaDestinatario(supabaseAdmin: ReturnType<typeof createClient>,id: string,valori: Record<string, unknown>,) {
  const { error } = await supabaseAdmin
    .from('notifiche_destinatari')
    .update(valori)
    .eq('id', id)

  if (error) throw error
}

// Disattiva i dispositivi attivi che non risultano utilizzati da molto tempo. I dispositivi vengono disattivati, non cancellati, per mantenere lo storico.
async function pulisciDispositiviInattivi(supabaseAdmin: ReturnType<typeof createClient>,) {
  const soglia = new Date(
    Date.now() - GIORNI_DISPOSITIVO_INATTIVO * 24 * 60 * 60 * 1000,
  ).toISOString()

  const { error } = await supabaseAdmin
    .from('notifiche_dispositivi')
    .update({ attivo: false })
    .eq('attivo', true)
    .not('ultimo_accesso', 'is', null)
    .lt('ultimo_accesso', soglia)

  if (error) throw error
}

// ######### FUNZIONE PRINCIPALE #########
// Coordina generazione destinatari, invio push/email e aggiornamento dello stato.
async function inviaMessaggio(supabaseAdmin: ReturnType<typeof createClient>,messaggio: Messaggio,) {
  const titoloMessaggio = String(messaggio.titolo ?? 'Notifica')
  const corpoHtml = sanitizeRichTextHtml(String(messaggio.messaggio ?? ''))
  const corpoText = richTextToPlainText(corpoHtml)

  if (
    messaggio.programmata_per &&
    new Date(messaggio.programmata_per) > new Date()
  ) {
    return null
  }

  const destinatariGenerati = await generaDestinatari(
    supabaseAdmin,
    String(messaggio.id),
  )

  const inviaPush = messaggio.invia_push !== false
  const inviaEmail = messaggio.invia_email === true

  let emailPianificate = 0
  let emailPronteOggi = 0
  if (inviaEmail) {
    // Compatibilita': alcuni flussi legacy generano destinatari con
    // email_stato='non_richiesta' anche quando il messaggio richiede email.
    // Li riallineiamo prima della pianificazione.
    const { error: riallineaEmailError } = await supabaseAdmin
      .from('notifiche_destinatari')
      .update({ email_stato: 'da_inviare' })
      .eq('messaggio_id', messaggio.id)
      .eq('email_stato', 'non_richiesta')
    if (riallineaEmailError) throw riallineaEmailError

    const email = await pianificaEmailMessaggio(
      supabaseAdmin,
      String(messaggio.id),
    )
    emailPianificate = email.pianificate
    emailPronteOggi = email.pronteOggi
  }

  const esitoEmail = inviaEmail
    ? await inviaEmailMessaggio(supabaseAdmin, messaggio)
    : { pronte: 0, inviate: 0, fallite: 0, senza_email: 0 }

  if (!inviaPush && !inviaEmail) {
    await supabaseAdmin
      .from('notifiche_messaggi')
      .update({
        stato: 'errore',
        inviata_at: new Date().toISOString(),
      })
      .eq('id', messaggio.id)

    return {
      messaggio_id: messaggio.id,
      destinatari_generati: destinatariGenerati,
      inviati: 0,
      errori: 1,
      senza_dispositivo: 0,
      esclusi_inattivi: 0,
      email_pianificate: 0,
      email_pronte_oggi: 0,
      email_inviate: 0,
      email_fallite: 0,
      email_senza_indirizzo: 0,
      stato: 'errore',
      nota: 'Nessun canale abilitato (invia_push/invia_email).',
    }
  }

  if (!inviaPush) {
    await supabaseAdmin
      .from('notifiche_destinatari')
      .update({
        push_stato: 'non_richiesta',
        push_errore: null,
      })
      .eq('messaggio_id', messaggio.id)

    const haErroriEmail = esitoEmail.fallite > 0 || esitoEmail.senza_email > 0
    const haEmailPendenti = emailPianificate > esitoEmail.inviate
    const stato = haErroriEmail
      ? (esitoEmail.inviate > 0 ? 'parziale' : 'errore')
      : (haEmailPendenti ? 'programmato' : 'inviato')
    await supabaseAdmin
      .from('notifiche_messaggi')
      .update({
        stato,
        inviata_at: stato === 'inviato' ? new Date().toISOString() : null,
      })
      .eq('id', messaggio.id)

    return {
      messaggio_id: messaggio.id,
      destinatari_generati: destinatariGenerati,
      inviati: 0,
      errori: 0,
      senza_dispositivo: 0,
      esclusi_inattivi: 0,
      email_pianificate: emailPianificate,
      email_pronte_oggi: emailPronteOggi,
      email_inviate: esitoEmail.inviate,
      email_fallite: esitoEmail.fallite,
      email_senza_indirizzo: esitoEmail.senza_email,
      stato,
      nota: 'Canale push disattivato. Email processate via Resend.',
    }
  }

  await supabaseAdmin
    .from('notifiche_messaggi')
    .update({ stato: 'in_invio' })
    .eq('id', messaggio.id)

  const { data: destinatari, error: destinatariError } = await supabaseAdmin
    .from('notifiche_destinatari')
    .select('id, user_id, push_stato')
    .eq('messaggio_id', messaggio.id)
    .in('push_stato', ['da_inviare', 'fallita'])

  if (destinatariError) throw destinatariError

  const userIds = [
    ...new Set((destinatari ?? []).map((d: { user_id: string }) => d.user_id)),
  ]
  const destinatariPush = (destinatari ?? []) as DestinatarioPush[]
  const dispositiviPerUtente = new Map<string, Dispositivo[]>()

  // Recupera tutti i dispositivi con una sola query, evitando una query per utente.
  if (userIds.length > 0) {
    const { data: dispositivi, error: dispositiviError } = await supabaseAdmin
      .from('notifiche_dispositivi')
      .select('id, user_id, token, ultimo_accesso')
      .in('user_id', userIds)
      .eq('attivo', true)

    if (dispositiviError) throw dispositiviError

    for (const dispositivo of (dispositivi ?? []) as Dispositivo[]) {
      const lista = dispositiviPerUtente.get(dispositivo.user_id) ?? []
      lista.push(dispositivo)
      dispositiviPerUtente.set(dispositivo.user_id, lista)
    }
  }

  const attivi = new Set<string>()

  if (userIds.length > 0) {
    const { data: righeAttive, error: attiviError } = await supabaseAdmin
      .from('anagrafica_riservata')
      .select('user_id')
      .in('user_id', userIds)
      .eq('attivo', true)
    if (attiviError) throw attiviError
    for (const r of righeAttive ?? []) attivi.add(r.user_id)
  }

  let inviati = 0
  let errori = 0
  let senzaDispositivo = 0
  let esclusi = 0

  for (const destinatario of destinatariPush) {
    if (!attivi.has(destinatario.user_id)) {
      esclusi++
      await aggiornaDestinatario(supabaseAdmin, destinatario.id, {
        stato: 'escluso_inattivo',
        push_stato: 'esclusa',
        errore: null,
        push_errore: null,
      })
      continue
    }

    const dispositivi = dispositiviPerUtente.get(destinatario.user_id) ?? []

    if (dispositivi.length === 0) {
      senzaDispositivo++
      await aggiornaDestinatario(supabaseAdmin, destinatario.id, {
        stato: 'senza_dispositivo',
        push_stato: 'esclusa',
        errore: null,
        push_errore: null,
      })
      continue
    }

    let almenoUno = false
    const erroriToken: string[] = []

    // Invia al massimo cinque notifiche contemporaneamente.
    for (let i = 0; i < dispositivi.length; i += 5) {
      const lotto = dispositivi.slice(i, i + 5)
      const risultati = await Promise.all(
        lotto.map(async (dispositivo) => ({
          dispositivo,
          esito: await inviaFcm(dispositivo.token, titoloMessaggio, corpoText),
        })),
      )

      for (const { dispositivo, esito } of risultati) {
        if (esito.ok) {
          almenoUno = true
        } else {
          const testo = JSON.stringify(esito.result)
          erroriToken.push(testo)

          if (
            testo.includes('UNREGISTERED') ||
            testo.includes('registration-token-not-registered')
          ) {
            const { error } = await supabaseAdmin
            .from('notifiche_dispositivi')
            .update({ attivo: false })
            .eq('id', dispositivo.id)
            if (error) throw error
          }
        }
      }
    }

    if (almenoUno) {
      inviati++
      const timestampInvio = new Date().toISOString()
      await aggiornaDestinatario(supabaseAdmin, destinatario.id, {
        stato: 'inviato',
        push_stato: 'inviata',
        inviato_at: timestampInvio,
        push_inviata_at: timestampInvio,
        errore: null,
        push_errore: null,
      })
    } else {
      errori++
      const errorePush = erroriToken.join('\n').slice(0, 4000)
      await aggiornaDestinatario(supabaseAdmin, destinatario.id, {
        stato: 'errore',
        push_stato: 'fallita',
        errore: errorePush,
        push_errore: errorePush,
      })
    }
  }

  // Nessun destinatario effettivo: il processamento e comunque concluso.
  // Il dettaglio destinatari mostra chiaramente 0 righe.
  let stato = 'inviato'
  const haErroriPush = errori > 0 || senzaDispositivo > 0
  const haErroriEmail = esitoEmail.fallite > 0 || esitoEmail.senza_email > 0
  const haEmailPendenti = emailPianificate > esitoEmail.inviate

  if (haErroriPush || haErroriEmail) {
    stato = (inviati > 0 || esitoEmail.inviate > 0) ? 'parziale' : 'errore'
  } else if (haEmailPendenti) {
    stato = 'programmato'
  }

  await supabaseAdmin
    .from('notifiche_messaggi')
    .update({
      stato,
      inviata_at: new Date().toISOString(),
    })
    .eq('id', messaggio.id)

  return {
    messaggio_id: messaggio.id,
    destinatari_generati: destinatariGenerati,
    inviati,
    errori,
    senza_dispositivo: senzaDispositivo,
    esclusi_inattivi: esclusi,
    email_pianificate: emailPianificate,
    email_pronte_oggi: emailPronteOggi,
    email_inviate: esitoEmail.inviate,
    email_fallite: esitoEmail.fallite,
    email_senza_indirizzo: esitoEmail.senza_email,
    stato,
  }
}


// Gestisce le richieste HTTP, autentica il chiamante e processa i messaggi in coda.
Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: CORS_HEADERS })
  }
  if (req.method !== 'POST') {
    return json({ error: 'Metodo non consentito' }, 405)
  }

  try {
    const supabaseUrl = Deno.env.get('SUPABASE_URL')
    if (!supabaseUrl) throw new Error('SUPABASE_URL mancante')

    const secretKey = parseSecretKey()
    const supabaseAdmin = createClient(supabaseUrl, secretKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    })

    const chiamante = await verificaChiamante(req, supabaseAdmin)
    const body = await req.json().catch(() => ({}))
    const azione = body?.azione?.toString()
    const messaggioId = body?.messaggio_id?.toString()

    // Il Cron, prima di spedire la coda, crea i messaggi dovuti dalle regole
    // di tipo data e programmata.
    let materializzati = 0
    if (chiamante.tipo === 'cron' || azione === 'processa_coda') {
      if (chiamante.tipo !== 'cron') {
        throw new Error('processa_coda puo essere richiamata soltanto dal Cron')
      }
      const { data, error } = await supabaseAdmin.rpc(
        'notifiche_materializza_regole_temporali',
      )
      if (error) throw error
      materializzati = Number(data ?? 0)
    }

    let messaggi: Messaggio[] = []

    if (messaggioId) {
      // Invio/retry manuale esplicito: ammette anche errore/parziale.
      const { data, error } = await supabaseAdmin
        .from('notifiche_messaggi')
        .select('*')
        .eq('id', messaggioId)
        .in('stato', [
          'da_inviare',
          'programmato',
          'in_invio',
          'errore',
          'parziale',
        ])
        .limit(1)
      if (error) throw error
      messaggi = data ?? []
    } else {
      // Worker automatico: non ritenta all'infinito i messaggi in errore.
      // Gli errori/parziali possono essere ritentati esplicitamente dal backoffice.
      const ora = new Date().toISOString()
      const { data, error } = await supabaseAdmin
        .from('notifiche_messaggi')
        .select('*')
        .in('stato', ['da_inviare', 'programmato'])
        .or(`programmata_per.is.null,programmata_per.lte.${ora}`)
        .order('created_at', { ascending: true })
        .limit(100)
      if (error) throw error
      messaggi = data ?? []
    }

    const riepilogo: Array<Record<string, unknown>> = []

    // La pulizia viene eseguita una sola volta per ogni esecuzione della funzione,
    // prima di processare l'eventuale lista di messaggi in coda.
    await pulisciDispositiviInattivi(supabaseAdmin)

    for (const messaggio of messaggi) {
      const esito = await inviaMessaggio(supabaseAdmin, messaggio)
      if (esito) riepilogo.push(esito)
    }

    return json({
      ok: true,
      materializzati,
      processati: riepilogo.length,
      messaggi: riepilogo,
    })
  } catch (error) {
    console.error('ERRORE notifiche-invia:', error)
    return json({ error: errorMessage(error) }, 500)
  }
})