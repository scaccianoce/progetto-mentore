import { corsHeaders } from 'npm:@supabase/supabase-js@^2/cors'

import {
  admin,
  createUser,
  getCaller,
  messaggioErrore,
  verificaPermessoSuUtente,
} from './user-admin.ts'

type UserRole =
  | 'owner'
  | 'organizer'
  | 'participant'

type Action =
  | 'list_users'
  | 'create_user'
  | 'reset_password'
  | 'update_email'
  | 'set_role'
  | 'confirm_email'
  | 'set_user_status'
  | 'delete_user'

type RequestBody = {
  action?: Action
  role?: UserRole
  user_id?: string
  email?: string
  password?: string
  active?: boolean
  page?: number
  per_page?: number
  anagrafica?: Record<string, unknown>
  anagrafica_riservata?: Record<string, unknown>
}

/**
 * Crea una risposta HTTP JSON con gli header CORS.
 */
function jsonResponse(data: unknown,status = 200,): Response {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      ...corsHeaders,
      'Content-Type': 'application/json',
    },
  })
}

/**
 * Recupera e valida lo user_id dal body.
 */
function requireUserId(body: RequestBody,): string {
  const userId = body.user_id?.toString().trim()
  if (!userId) {
    throw new Error('user_id obbligatorio.')
  }
  return userId
}

/**
 * Recupera e valida l'email dal body.
 */
function requireEmail(body: RequestBody,): string {
  const email = body.email?.toString().trim()
  if (!email) {
    throw new Error('Email obbligatoria.')
  }
  return email
}

/**
 * Recupera e valida la password dal body.
 */
function requirePassword(body: RequestBody,): string {
  const password = body.password?.toString()
  if (!password || password.length < 6) {
    throw new Error('La password deve contenere almeno 6 caratteri.',)
  }
  return password
}

/**
 * Verifica che il ruolo richiesto sia valido.
 */
function requireRole(body: RequestBody,): UserRole {
  const role = body.role
  if (role !== 'owner' && role !== 'organizer' && role !== 'participant') {
    throw new Error('Il ruolo deve essere owner, organizer oppure participant.',)
  }
  return role
}

/**
 * Elenca gli utenti presenti in Supabase Authentication.
 *
 * Questa operazione è riservata agli owner.
 */
async function listUsers(body: RequestBody,): Promise<Response> {
  const page = Number(body.page ?? 1)
  const perPage = Number(body.per_page ?? 1000)
  const {data,error,} = await admin.auth.admin.listUsers({page,perPage,})
  if (error) {
    throw new Error(`Elenco Authentication: ${error.message}`,)
  }

  return jsonResponse({
    users: data.users.map((user) => ({
      id: user.id,
      email: user.email,
      phone: user.phone,
      created_at: user.created_at,
      updated_at: user.updated_at,
      last_sign_in_at: user.last_sign_in_at,
      email_confirmed_at: user.email_confirmed_at,
      phone_confirmed_at: user.phone_confirmed_at,
      confirmed_at: user.confirmed_at,
      banned_until: user.banned_until,
      user_metadata: user.user_metadata,
      app_metadata: user.app_metadata,
    })),
  })
}

/**
 * Crea un singolo utente.
 *
 * Il ruolo viene ricevuto nel body:
 *
 * {
 *   "action": "create_user",
 *   "role": "participant"
 * }
 *
 * Un organizer può creare soltanto participant.
 * Un owner può creare qualsiasi ruolo.
 */
async function createSingleUser(callerRole: UserRole,body: RequestBody,): Promise<Response> {
  const email = requireEmail(body)
  const password = requirePassword(body)
  const role = requireRole(body)
  if (callerRole === 'organizer' && role !== 'participant') {
    return jsonResponse({error:'Un organizer può creare soltanto utenti participant.',},403,)
  }
  const result = await createUser({
    email,
    password,
    role,
    anagrafica: body.anagrafica ?? {},
    anagraficaRiservata: body.anagrafica_riservata ?? {},
  })
  return jsonResponse({ok: true,user: {id: result.id,email: result.email,role,},})
}

/**
 * Reimposta la password di un utente.
 */
async function resetPassword(callerRole: 'owner' | 'organizer',body: RequestBody,): Promise<Response> {
  const userId = requireUserId(body)
  const password = requirePassword(body)
  await verificaPermessoSuUtente(callerRole,userId,)
  const {data,error,} = await admin.auth.admin.updateUserById(userId,{ password },)
  if (error) {
    throw new Error(`Reset password: ${error.message}`,)
  }
  return jsonResponse({ok: true,user: data.user,})
}

/**
 * Aggiorna l'email sia in Authentication
 * sia nella tabella anagrafica.
 */
async function updateEmail(callerRole: 'owner' | 'organizer',body: RequestBody,): Promise<Response> {
  const userId = requireUserId(body)
  const email = requireEmail(body)
  await verificaPermessoSuUtente(callerRole,userId,)
  const {data,error: authError,} = await admin.auth.admin.updateUserById(userId,{ email },)
  if (authError) {
    throw new Error(`Aggiornamento email Authentication: ${authError.message}`,)
  }
  const { error: anagraficaError } =
    await admin
      .from('anagrafica')
      .update({email_unipa: email,})
      .eq('user_id', userId)

  if (anagraficaError) {
    throw new Error('Email Authentication aggiornata, ' + 'ma anagrafica non sincronizzata: ' + anagraficaError.message,)
  }
  return jsonResponse({ok: true, user: data.user,})
}

async function setRole(callerRole: 'owner' | 'organizer', body: RequestBody): Promise<Response> {
  if (callerRole !== 'owner') return jsonResponse({error: 'Solo owner può modificare i ruoli.'}, 403)
  const userId = requireUserId(body)
  const role = requireRole(body)
  const { error } = await admin.from('user_roles').update({role}).eq('user_id', userId)
  if (error) throw new Error(`Aggiornamento ruolo: ${error.message}`)
  return jsonResponse({ok: true, user_id: userId, role})
}

/**
 * Conferma manualmente l'email di un utente.
 *
 * È mantenuta perché possono esistere utenti creati
 * da procedure diverse dal backoffice.
 */
async function confirmEmail(
  body: RequestBody,
): Promise<Response> {
  const userId = requireUserId(body)
  const {data,error,} = await admin.auth.admin.updateUserById(userId,{email_confirm: true,},)
  if (error) {
    throw new Error(`Conferma email: ${error.message}`,)
  }
  return jsonResponse({
    ok: true,
    user: data.user,
  })
}

/**
 * Aggiorna lo stato dell'utente.
 *
 * active = true:
 * - utente riabilitato;
 * - nessun ban Authentication;
 * - anagrafica_riservata.attivo = true.
 *
 * active = false:
 * - utente bannato;
 * - anagrafica_riservata.attivo = false.
 */
async function setUserStatus(callerId: string,callerRole: 'owner' | 'organizer',body: RequestBody,): Promise<Response> {
  const userId = requireUserId(body)

  if (userId === callerId) {
    throw new Error('Non puoi modificare lo stato del tuo stesso account.',)
  }

  await verificaPermessoSuUtente(callerRole,userId,)

  if (typeof body.active !== 'boolean') {
    throw new Error(
      'Il campo active deve essere booleano.',
    )
  }

  const attivo = body.active

  const {data,error: authError,} = await admin.auth.admin.updateUserById(userId,
    {ban_duration: attivo ? 'none' : '876000h',},
  )

  if (authError) {
    throw new Error(
      `Impossibile ${
        attivo ? 'riabilitare' : 'disabilitare'
      } Authentication: ${authError.message}`,
    )
  }

  const {
    error: riservataError,
  } = await admin
    .from('anagrafica_riservata')
    .upsert(
      {
        user_id: userId,
        attivo,
      },
      {
        onConflict: 'user_id',
      },
    )

  if (riservataError) {
    // Tentativo di rollback dello stato Authentication.
    await admin.auth.admin.updateUserById(
      userId,
      {
        ban_duration: attivo
          ? '876000h'
          : 'none',
      },
    )

    throw new Error(
      'Authentication aggiornata, ma impossibile ' +
      'sincronizzare anagrafica_riservata.attivo: ' +
      riservataError.message,
    )
  }

  return jsonResponse({
    ok: true,
    attivo,
    user: data.user,
  })
}

/**
 * Verifica se l'utente possiede dati storici.
 *
 * Lo storico è rappresentato da:
 * - partecipazioni_annuali;
 * - insegnamenti.
 */
async function hasUserHistory(userId: string,): Promise<{
  hasHistory: boolean
  partecipazioni: number
  insegnamenti: number
}> {
  const {
    count: partecipazioni,
    error: partecipazioniError,
  } = await admin
    .from('partecipazioni_annuali')
    .select('user_id', {
      count: 'exact',
      head: true,
    })
    .eq('user_id', userId)

  if (partecipazioniError) {
    throw new Error(
      `Verifica partecipazioni annuali: ${
        partecipazioniError.message
      }`,
    )
  }

  const {
    count: insegnamenti,
    error: insegnamentiError,
  } = await admin
    .from('insegnamenti')
    .select('id', {
      count: 'exact',
      head: true,
    })
    .eq('docente_id', userId)

  if (insegnamentiError) {
    throw new Error(
      `Verifica insegnamenti: ${
        insegnamentiError.message
      }`,
    )
  }

  const numeroPartecipazioni =
    Number(partecipazioni ?? 0)

  const numeroInsegnamenti =
    Number(insegnamenti ?? 0)

  return {
    hasHistory:
      numeroPartecipazioni > 0 ||
      numeroInsegnamenti > 0,
    partecipazioni: numeroPartecipazioni,
    insegnamenti: numeroInsegnamenti,
  }
}

/**
 * Disattiva e banna un utente che possiede storico.
 */
async function deactivateUser(
  userId: string,
): Promise<Response> {
  const {
    data,
    error: authError,
  } = await admin.auth.admin.updateUserById(
    userId,
    {
      ban_duration: '876000h',
    },
  )

  if (authError) {
    throw new Error(
      `Impossibile disattivare l'utente: ${
        authError.message
      }`,
    )
  }

  const {
    error: riservataError,
  } = await admin
    .from('anagrafica_riservata')
    .upsert(
      {
        user_id: userId,
        attivo: false,
      },
      {
        onConflict: 'user_id',
      },
    )

  if (riservataError) {
    throw new Error(
      'Utente bannato, ma impossibile aggiornare ' +
      'anagrafica_riservata.attivo: ' +
      riservataError.message,
    )
  }

  return jsonResponse({
    ok: true,
    azione: 'disattivato',
    user: data.user,
  })
}

/**
 * Elimina i dati applicativi di un utente.
 */
async function deleteApplicationData(
  userId: string,
): Promise<void> {
  const operations = [
    admin
      .from('user_roles')
      .delete()
      .eq('user_id', userId),

    admin
      .from('anagrafica_riservata')
      .delete()
      .eq('user_id', userId),

    admin
      .from('anagrafica')
      .delete()
      .eq('user_id', userId),
  ]

  const results = await Promise.all(operations)

  for (const result of results) {
    if (result.error) {
      throw new Error(
        `Pulizia dati utente: ${
          result.error.message
        }`,
      )
    }
  }
}

/**
 * Elimina completamente un utente privo di storico.
 */
async function permanentlyDeleteUser(
  userId: string,
): Promise<Response> {
  const {
    error: authError,
  } = await admin.auth.admin.deleteUser(
    userId,
  )

  if (authError) {
    throw new Error(
      `Impossibile eliminare Authentication: ${
        authError.message
      }`,
    )
  }

  await deleteApplicationData(userId)

  return jsonResponse({
    ok: true,
    azione: 'eliminato',
  })
}

/**
 * Elimina un utente senza storico oppure
 * lo disattiva se possiede dati storici.
 */
async function deleteUser(
  callerId: string,
  callerRole: 'owner' | 'organizer',
  body: RequestBody,
): Promise<Response> {
  const userId = requireUserId(body)

  if (userId === callerId) {
    throw new Error(
      'Non puoi eliminare il tuo stesso account.',
    )
  }

  await verificaPermessoSuUtente(callerRole,userId,)

  const history = await hasUserHistory(userId)

  if (history.hasHistory) {
    return deactivateUser(userId)
  }

  return permanentlyDeleteUser(userId)
}

/**
 * Smista l'azione richiesta alla funzione corrispondente.
 */
async function handleAction(
  caller: Awaited<ReturnType<typeof getCaller>>,
  body: RequestBody,
): Promise<Response> {
  if (!body.action) {
    return jsonResponse(
      {
        error: 'Parametro action mancante.',
      },
      400,
    )
  }

  switch (body.action) {
    case 'list_users':
      if (caller.role !== 'owner') {
        return jsonResponse(
          {
            error:
              'Solo owner può visualizzare gli utenti.',
          },
          403,
        )
      }

      return listUsers(body)

    case 'create_user':
      return createSingleUser(
        caller.role,
        body,
      )

    case 'reset_password':
      return resetPassword(
        caller.role,
        body,
      )

    case 'update_email':
      return updateEmail(
        caller.role,
        body,
      )

    case 'set_role':
      return setRole(caller.role, body)

    case 'confirm_email':
      if (caller.role !== 'owner') {
        return jsonResponse(
          {
            error:
              'Solo owner può confermare manualmente una email.',
          },
          403,
        )
      }

      return confirmEmail(body)

    case 'set_user_status':
      return setUserStatus(
        caller.user.id,
        caller.role,
        body,
      )

    case 'delete_user':
      return deleteUser(
        caller.user.id,
        caller.role,
        body,
      )

    default:
      return jsonResponse(
        {
          error:
            `Azione non riconosciuta: ${body.action}`,
        },
        400,
      )
  }
}

/**
 * Gestisce le richieste HTTP della Edge Function.
 */
Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', {headers: corsHeaders,})
  }

  if (req.method !== 'POST') {
    return jsonResponse({error: 'Metodo non consentito.',},405,)
  }

  try {
    const caller = await getCaller(req)

    const body =
      (await req.json()) as RequestBody

    return await handleAction(caller,body,)
  } catch (error) {
    console.error('backoffice-user-admin:',error,)
    return jsonResponse({ok: false,error: messaggioErrore(error),},500,)
  }
})
