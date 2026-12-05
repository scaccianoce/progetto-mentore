import { createClient } from 'npm:@supabase/supabase-js@^2'

// Client amministrativo Supabase.
// La service role key deve essere utilizzata esclusivamente lato server.
const SUPABASE_URL = Deno.env.get('SUPABASE_URL')!
const SUPABASE_ANON_KEY = Deno.env.get('SUPABASE_ANON_KEY')!
const SUPABASE_SERVICE_ROLE_KEY =
  Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!

export const admin = createClient(
  SUPABASE_URL,
  SUPABASE_SERVICE_ROLE_KEY,
  {
    auth: {
      autoRefreshToken: false,
      persistSession: false,
    },
  },
)

type Caller = {
  user: {
    id: string
    email?: string
  }
  role: 'owner' | 'organizer'
}

type CreateUserInput = {
  email: string
  password: string
  anagrafica?: Record<string, unknown>
  anagraficaRiservata?: Record<string, unknown>
  role?: 'participant' | 'organizer' | 'owner'
}

type CreateUserResult = {
  id: string
  email: string | undefined
}

/**
 * Converte un errore sconosciuto in un messaggio leggibile.
 */
export function messaggioErrore(error: unknown): string {
  if (error instanceof Error) {
    return error.message
  }

  if (typeof error === 'string') {
    return error
  }

  if (error !== null && typeof error === 'object') {
    const value = error as Record<string, unknown>

    if (
      typeof value.message === 'string' &&
      value.message.trim().length > 0
    ) {
      return value.message
    }

    if (typeof value.error_description === 'string') {
      return value.error_description
    }

    try {
      return JSON.stringify(error)
    } catch {
      return 'Errore non serializzabile.'
    }
  }

  return String(error)
}

/**
 * Verifica il token dell'utente che ha chiamato la funzione
 * e controlla che abbia ruolo owner oppure organizer.
 */
export async function getCaller(
  req: Request,
): Promise<Caller> {
  const authHeader = req.headers.get('Authorization')

  if (!authHeader) {
    throw new Error('Authorization header mancante.')
  }

  const userClient = createClient(
    SUPABASE_URL,
    SUPABASE_ANON_KEY,
    {
      global: {
        headers: {
          Authorization: authHeader,
        },
      },
      auth: {
        autoRefreshToken: false,
        persistSession: false,
      },
    },
  )

  const {
    data: { user },
    error: userError,
  } = await userClient.auth.getUser()

  if (userError || !user) {
    throw new Error(
      `Utente non autenticato: ${
        userError?.message ?? 'token non valido'
      }`,
    )
  }

  const { data: roleRow, error: roleError } =
    await admin
      .from('user_roles')
      .select('role')
      .eq('user_id', user.id)
      .maybeSingle()

  if (roleError) {
    throw new Error(
      `Impossibile leggere il ruolo: ${roleError.message}`,
    )
  }

  const role = roleRow?.role?.toString()

  if (role !== 'owner' && role !== 'organizer') {
    throw new Error(
      'Utente non autorizzato al backoffice.',
    )
  }

  return {
    user: {
      id: user.id,
      email: user.email,
    },
    role,
  }
}

/**
 * Verifica se il chiamante può amministrare l'utente indicato.
 *
 * Un owner può amministrare tutti.
 * Un organizer può amministrare soltanto participant.
 */
export async function verificaPermessoSuUtente(
  callerRole: Caller['role'],
  targetUserId: string,
): Promise<void> {
  if (callerRole === 'owner') {
    return
  }

  const { data, error } = await admin
    .from('user_roles')
    .select('role')
    .eq('user_id', targetUserId)
    .maybeSingle()

  if (error) {
    throw new Error(
      `Impossibile leggere il ruolo dell'utente: ${
        error.message
      }`,
    )
  }

  const targetRole = data?.role?.toString()

  if (targetRole !== 'participant') {
    throw new Error(
      'Un organizer può amministrare soltanto utenti participant.',
    )
  }
}

/**
 * Crea un utente Authentication e le relative righe applicative.
 */
export async function createUser(
  input: CreateUserInput,
): Promise<CreateUserResult> {
  const email = input.email.trim()
  const password = input.password
  const role = input.role ?? 'participant'

  if (!email) {
    throw new Error('Email obbligatoria.')
  }

  if (!password || password.length < 6) {
    throw new Error(
      'La password deve contenere almeno 6 caratteri.',
    )
  }

  const { data: authData, error: authError } =
    await admin.auth.admin.createUser({
      email,
      password,
      email_confirm: true,
    })

  if (authError || !authData.user) {
    throw new Error(
      `Authentication: ${
        authError?.message ?? 'impossibile creare l’utente'
      }`,
    )
  }

  const userId = authData.user.id

  try {
    const { error: anagraficaError } = await admin
      .from('anagrafica')
      .insert({
        ...(input.anagrafica ?? {}),
        user_id: userId,
        email_unipa:
          input.anagrafica?.email_unipa ?? email,
      })

    if (anagraficaError) {
      throw new Error(
        `Anagrafica: ${anagraficaError.message}`,
      )
    }

    const { error: riservataError } = await admin
      .from('anagrafica_riservata')
      .upsert(
        {
          ...(input.anagraficaRiservata ?? {}),
          user_id: userId,
          attivo:
            input.anagraficaRiservata?.attivo ?? true,
        },
        {
          onConflict: 'user_id',
        },
      )

    if (riservataError) {
      throw new Error(
        `Anagrafica riservata: ${
          riservataError.message
        }`,
      )
    }

    const { error: roleError } = await admin
      .from('user_roles')
      .insert({
        user_id: userId,
        role,
      })

    if (roleError) {
      throw new Error(
        `Ruolo: ${roleError.message}`,
      )
    }

    return {
      id: userId,
      email: authData.user.email,
    }
  } catch (error) {
    await rollbackUser(userId)
    throw error
  }
}

/**
 * Annulla la creazione di un utente eliminando
 * i dati già inseriti nelle tabelle applicative.
 */
export async function rollbackUser(
  userId: string,
): Promise<void> {
  const operazioni = [
    admin
      .from('partecipazioni_annuali')
      .delete()
      .eq('user_id', userId),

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

  const risultati = await Promise.all(operazioni)

  for (const risultato of risultati) {
    if (risultato.error) {
      throw new Error(
        `Rollback fallito: ${risultato.error.message}`,
      )
    }
  }

  const { error } = await admin.auth.admin.deleteUser(userId)

  if (error) {
    throw new Error(
      `Rollback Authentication fallito: ${error.message}`,
    )
  }
}