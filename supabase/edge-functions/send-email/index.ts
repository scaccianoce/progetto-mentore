import nodemailer from "npm:nodemailer@6";

function json(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), {status,headers: {"Content-Type": "application/json",},});
}

function messaggioErrore(error: unknown) {
  return error instanceof Error ? error.message : String(error);
}

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") {
    return json({ok: false,errore: "Metodo non consentito",},405,);
  }

  try {
    const secretConfigurato = Deno.env.get("NOTIFICHE_INTERNAL_SECRET")?.trim();
    if (!secretConfigurato) {throw new Error("Secret NOTIFICHE_INTERNAL_SECRET non configurato",);}
    const secretRicevuto = req.headers.get("x-notifiche-internal-secret")?.trim();
    if (!secretRicevuto || secretRicevuto !== secretConfigurato) {return json({ok: false,errore: "Non autorizzato",},401,);}

    const body = await req.json() as Record<string, unknown>;
    const to = String(body.to ?? "").trim();
    const subject = String(body.subject ?? "").trim();
    const html = String(body.html ?? "");
    const text = String(body.text ?? "").trim();
    if (!to || !subject || !html || !text) {return json({ok: false,errore: "I campi to, subject, html e text sono obbligatori",},400,);}

    const smtpHost = Deno.env.get("SMTP_HOST")?.trim();
    const smtpPort = Number(Deno.env.get("SMTP_PORT") ?? "465");
    const smtpUser = Deno.env.get("SMTP_USER")?.trim();
    const smtpPass = Deno.env.get("SMTP_PASS")?.trim();
    const smtpFrom = Deno.env.get("SMTP_FROM_EMAIL")?.trim();
    const smtpReplyTo = Deno.env.get("SMTP_REPLY_TO")?.trim();

    if (!smtpHost || !smtpUser || !smtpPass || !smtpFrom || !Number.isFinite(smtpPort)) {throw new Error("Configurazione SMTP incompleta",);}

    const transporter = nodemailer.createTransport({host: smtpHost,port: smtpPort,secure:Deno.env.get("SMTP_SECURE")?.toLowerCase() === "true",auth: {user: smtpUser,pass: smtpPass,},});
    const info = await transporter.sendMail({from: smtpFrom,replyTo: smtpReplyTo || undefined,to,subject,text,html,});

    return json({ok: true,messageId: info.messageId,response: info.response,});
  } catch (error) {
    return json(
      {
        ok: false,
        errore: messaggioErrore(error),
      },
      500,
    );
  }
});