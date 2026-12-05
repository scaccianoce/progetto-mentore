import { GoogleAuth } from "npm:google-auth-library@9";

function json(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), { status, headers: { "Content-Type": "application/json", }, });
}

function messaggioErrore(error: unknown) {
  return error instanceof Error ? error.message : String(error);
}

Deno.serve(async (req: Request) => {
  // method
  if (req.method !== "POST") { return json( { ok: false, errore: "Metodo non consentito", }, 405, ); }

  try {
   // NOTIFICHE_INTERNAL_SECRET vedere se c'è ed è uguale a quello passato
    const secretConfigurato = Deno.env .get("NOTIFICHE_INTERNAL_SECRET") ?.trim();
    if (!secretConfigurato) {throw new Error("Secret NOTIFICHE_INTERNAL_SECRET non configurato",);}
    const secretRicevuto = req.headers.get("x-notifiche-internal-secret")?.trim();
    if (!secretRicevuto || secretRicevuto !== secretConfigurato) {return json({ok: false,errore: "Non autorizzato",},401,);}

    // Recupero informazioni inviate dalla funzione notifiche
     const body = await req.json() as Record<string, unknown>;
     const token = String(body.token ?? "").trim();
     const titolo = String(body.titolo ?? "Notifica push",).trim();
     const messaggio = String(body.messaggio ?? "",).trim();
 
     // controllo esitenza token e messaggio
     if (!token) { return json({ok: false,errore: "Il campo token è obbligatorio",},400,);}
     if (!messaggio) {return json({ok: false,errore: "Il campo messaggio è obbligatorio",},400,);}
 
     // FIREBASE_SERVICE_ACCOUNT_JSON
     const serviceAccountRaw = Deno.env.get("FIREBASE_SERVICE_ACCOUNT_JSON",);
     if (!serviceAccountRaw) {throw new Error("Secret FIREBASE_SERVICE_ACCOUNT_JSON non configurato", );}
     const serviceAccount = JSON.parse(serviceAccountRaw) as {project_id?: string;client_email?: string;private_key?: string;};
     if (!serviceAccount.project_id || !serviceAccount.client_email || !serviceAccount.private_key) {      
       throw new Error("FIREBASE_SERVICE_ACCOUNT_JSON incompleto",);
     }

     // autenticazione
     const auth = new GoogleAuth({credentials: serviceAccount,scopes: ["https://www.googleapis.com/auth/firebase.messaging",],});
     const accessToken = await auth.getAccessToken();
     if (!accessToken) {throw new Error("Impossibile ottenere il token OAuth di Firebase",);}

    // risposta FCM
    const rispostaFcm = await fetch(`https://fcm.googleapis.com/v1/projects/${serviceAccount.project_id}/messages:send`,
      {
        method: "POST",
        headers: {Authorization: `Bearer ${accessToken}`,"Content-Type": "application/json",},
        body: JSON.stringify({
          message: {
            token,
            notification: {title: titolo || "Notifica push",body: messaggio,},
            android: {priority: "high",notification: {sound: "default",},},
            apns: {payload: {aps: {sound: "default",},},},
          },
        }),
      },
    ); // fine di rispostaFcm

    const risposta = await rispostaFcm.json().catch(() => ({}));
    if (!rispostaFcm.ok) {
      return json({ok: false,errore: "Firebase ha rifiutato la notifica",stato_fcm: rispostaFcm.status,risposta_fcm: risposta,},rispostaFcm.status,);
    }
    return json({ok: true,messaggio: "Notifica push inviata",risposta_fcm: risposta,});
  } catch (error) {
    return json({ok: false,errore: messaggioErrore(error),},500,);
  }
});