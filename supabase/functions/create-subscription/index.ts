// Supabase Edge Function: create-subscription
// Cria (ou reutiliza) uma assinatura mensal pendente no Mercado Pago via
// POST /preapproval (status: "pending") e devolve o `init_point` para o comprador
// concluir a contratação no checkout do Mercado Pago.
//
// Por que NÃO usamos apenas o link fixo mpago.la de um plano criado no painel?
// - Planos criados no painel não ficam associados ao application_id da aplicação:
//   o Mercado Pago NÃO envia webhooks dessas assinaturas/cobranças para nossa app.
// - Criando via API com as credenciais da aplicação (MERCADO_PAGO_ACCESS_TOKEN),
//   o Mercado Pago envia subscription_preapproval, subscription_authorized_payment
//   e payment para nossa aplicação, e `external_reference` já leva o user.id.
//
// Env required: MERCADO_PAGO_ACCESS_TOKEN, SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY
// Requer JWT do usuário logado (Authorization: Bearer <access_token>).
// Retorna: { init_point, preapproval_id, status }

import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const REASON = "ZOOM - Assinatura Mensal";
const MONTHLY_AMOUNT = 9.9; // R$ 9,90 por mês
const CURRENCY_ID = "BRL";
const BACK_URL = "https://zoom-web.zoomfinan.workers.dev/";

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    if (req.method !== "POST") {
      return jsonResponse({ error: "Method not allowed" }, 405);
    }

    const accessToken = Deno.env.get("MERCADO_PAGO_ACCESS_TOKEN");
    if (!accessToken) {
      return jsonResponse({ error: "MERCADO_PAGO_ACCESS_TOKEN not configured" }, 500);
    }

    const supabase = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    );

    const token = (req.headers.get("Authorization") ?? "").replace("Bearer ", "").trim();
    const { data: { user }, error: authError } = await supabase.auth.getUser(token);
    if (authError || !user) {
      return jsonResponse({ error: "Invalid session" }, 401);
    }

    const body = await req.json().catch(() => ({}));
    let payerEmail = typeof user.email === "string" ? user.email.trim() : "";
    if (typeof body?.payer_email === "string" && body.payer_email.trim()) {
      payerEmail = body.payer_email.trim();
    }
    if (!payerEmail || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(payerEmail)) {
      return jsonResponse(
        { error: "E-mail inválido para vincular à assinatura." },
        400,
      );
    }

    // Se já existe uma assinatura pending anterior ainda válida, reutiliza o
    // init_point para não acumular assinaturas pendentes na conta do vendedor.
    const { data: profile } = await supabase
      .from("profiles")
      .select("mp_subscription_id")
      .eq("id", user.id)
      .maybeSingle();

    if (profile?.mp_subscription_id) {
      try {
        const existingUrl = `https://api.mercadopago.com/preapproval/${encodeURIComponent(profile.mp_subscription_id)}`;
        const existingRes = await fetch(existingUrl, {
          headers: { "Authorization": `Bearer ${accessToken}` },
          signal: AbortSignal.timeout(10000),
        });
        if (existingRes.ok) {
          const existing = await existingRes.json();
          const extRef = String(existing?.external_reference ?? "");
          const belongsToUser = !extRef || extRef === user.id;
          if (existing?.status === "authorized" && extRef === user.id) {
            return jsonResponse(
              {
                error:
                  "Já existe uma assinatura automática ativa vinculada a esta conta. " +
                  "Se o pagamento já foi feito, o acesso será liberado em instantes. " +
                  "Para contratar outra, cancele a anterior no Mercado Pago.",
              },
              409,
            );
          }
          if (
            existing?.status === "pending" &&
            existing?.init_point &&
            belongsToUser
          ) {
            const existingEmail = String(existing.payer_email ?? "").trim().toLowerCase();
            if (existingEmail === payerEmail.toLowerCase()) {
              return jsonResponse({
                init_point: existing.init_point,
                preapproval_id: String(existing.id),
                status: existing.status,
                reused: true,
              });
            }
            // E-mail do pagador mudou: cancela a pendente antiga (best effort).
            await fetch(existingUrl, {
              method: "PUT",
              headers: {
                "Authorization": `Bearer ${accessToken}`,
                "Content-Type": "application/json",
              },
              body: JSON.stringify({ status: "cancelled" }),
              signal: AbortSignal.timeout(8000),
            }).catch(() => {});
          }
        }
      } catch (_) {
        // Segue para criar uma nova assinatura.
      }
    }

    const mpResponse = await fetch("https://api.mercadopago.com/preapproval", {
      method: "POST",
      headers: {
        "Authorization": `Bearer ${accessToken}`,
        "Content-Type": "application/json",
        "X-Idempotency-Key": `zoom_sub_${user.id}_${crypto.randomUUID()}`,
      },
      signal: AbortSignal.timeout(15000),
      body: JSON.stringify({
        reason: REASON,
        external_reference: user.id,
        payer_email: payerEmail,
        auto_recurring: {
          frequency: 1,
          frequency_type: "months",
          transaction_amount: MONTHLY_AMOUNT,
          currency_id: CURRENCY_ID,
        },
        back_url: BACK_URL,
        status: "pending",
      }),
    });

    const mpBody = await mpResponse.json().catch(() => null);
    if (!mpResponse.ok || !mpBody?.init_point) {
      const causeMsg = Array.isArray(mpBody?.cause)
        ? mpBody.cause.map((c: { description?: string }) => c?.description ?? "").filter(Boolean).join("; ")
        : "";
      const mpMessage =
        mpBody?.message ?? (causeMsg || "Não foi possível criar a assinatura no Mercado Pago.");
      return jsonResponse({ error: mpMessage, detail: mpBody }, 400);
    }

    const nowIso = new Date().toISOString();
    const { error: profileError } = await supabase
      .from("profiles")
      .upsert(
        {
          id: user.id,
          email: user.email,
          mp_subscription_id: String(mpBody.id),
          mp_subscription_synced_at: nowIso,
          updated_at: nowIso,
        },
        { onConflict: "id" },
      );

    if (profileError) {
      return jsonResponse(
        {
          error: "Assinatura criada, mas falha ao salvar vínculo no perfil.",
          detail: profileError.message,
          init_point: mpBody.init_point,
          preapproval_id: String(mpBody.id),
        },
        500,
      );
    }

    return jsonResponse({
      init_point: mpBody.init_point,
      preapproval_id: String(mpBody.id),
      status: mpBody.status,
      reused: false,
    });
  } catch (error) {
    return jsonResponse({ error: String(error) }, 500);
  }
});
