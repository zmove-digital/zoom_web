// Supabase Edge Function: mercadopago-webhook
// IMPORTANTE: esta função deve ser pública (verify_jwt = false) — Mercado Pago chama sem JWT
// Env required: MERCADO_PAGO_ACCESS_TOKEN, MERCADO_PAGO_WEBHOOK_SECRET, SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY
// Configurar no Mercado Pago: Webhooks (ambiente Teste/Produção) → evento "Order (Mercado Pago)" (type=order)
// para integrações Orders API (também mantém suporte legado ao tópico "payment").
// Documentação oficial Orders Webhooks:
// https://www.mercadopago.com.br/developers/pt/docs/checkout-api-orders/additional-content/your-integrations/notifications/webhooks

import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const PRODUCT_ID = "zoom_mensal";
const EXPECTED_AMOUNT = 9.90; // R$ 9,90
const EXPECTED_CURRENCY = "BRL";
const EXPECTED_PAYMENT_METHOD = "pix";
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

serve(async (req) => {
  try {
    const signatureHeader = req.headers.get("x-signature");
    const requestIdHeader = req.headers.get("x-request-id");
    const webhookSecret = Deno.env.get("MERCADO_PAGO_WEBHOOK_SECRET");

    if (!signatureHeader || !webhookSecret) {
      return new Response(
        JSON.stringify({ error: "Header x-signature ou segredo não configurado" }),
        { status: 401, headers: { "Content-Type": "application/json" } }
      );
    }

    const url = new URL(req.url);
    const body = await req.json().catch(() => null);

    // Tópico/tipo: aceitar "order" (Orders API) e "payment" (legado).
    // Demais tópicos são ignorados com 200 para o MP não ficar reenviando.
    const topic = url.searchParams.get("type") ?? url.searchParams.get("topic") ?? body?.type;
    if (topic && topic !== "order" && topic !== "payment") {
      return new Response(
        JSON.stringify({ received: true, ignored: true, topic }),
        { status: 200, headers: { "Content-Type": "application/json" } }
      );
    }

    // Manifesto oficial usa data.id da query string (convertido para minúsculas).
    // Não usar body.data.id como fallback do manifesto.
    const queryIdRaw = url.searchParams.get("data.id") ?? url.searchParams.get("id");
    const queryId = queryIdRaw && queryIdRaw.trim() ? queryIdRaw.trim() : null;
    const bodyId = body?.data?.id != null ? String(body.data.id).trim() : null;
    const resourceId = queryId ?? bodyId;

    const signatureValid = await verifyMercadoPagoSignature(
      signatureHeader,
      requestIdHeader,
      queryId,
      webhookSecret
    );

    if (!signatureValid) {
      return new Response(
        JSON.stringify({ error: "Assinatura inválida" }),
        { status: 401, headers: { "Content-Type": "application/json" } }
      );
    }

    if (!resourceId) {
      return new Response(
        JSON.stringify({ received: true, ignored: true, reason: "sem data.id" }),
        { status: 200, headers: { "Content-Type": "application/json" } }
      );
    }

    const accessToken = Deno.env.get("MERCADO_PAGO_ACCESS_TOKEN")!;
    const supabase = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!
    );

    const isOrder = topic === "order" || resourceId.startsWith("ORD");

    if (isOrder) {
      // Fluxo Orders API: consulta GET /v1/orders/{id}
      const mpResponse = await fetch(
        `https://api.mercadopago.com/v1/orders/${encodeURIComponent(resourceId)}`,
        { headers: { "Authorization": `Bearer ${accessToken}` } }
      );

      if (mpResponse.status === 404) {
        await mpResponse.text();
        return new Response(
          JSON.stringify({ received: true, ignored: true, reason: "order_not_found" }),
          { status: 200, headers: { "Content-Type": "application/json" } }
        );
      }

      if (!mpResponse.ok) {
        const errorDetail = await mpResponse.text();
        return new Response(
          JSON.stringify({ error: "Falha ao consultar ordem na API do Mercado Pago", detail: safeParse(errorDetail) }),
          { status: 502, headers: { "Content-Type": "application/json" } }
        );
      }

      const order = await mpResponse.json();

      // Só ativa quando a ordem inteira foi processada (paga e creditada).
      if (order.status !== "processed") {
        return new Response(
          JSON.stringify({
            received: true,
            activated: false,
            status: order.status,
            status_detail: order.status_detail,
          }),
          { status: 200, headers: { "Content-Type": "application/json" } }
        );
      }

      const totalAmount = Number(order.total_amount);
      if (!Number.isFinite(totalAmount) || Math.abs(totalAmount - EXPECTED_AMOUNT) > 0.01) {
        return new Response(
          JSON.stringify({ error: `Valor inesperado: ${order.total_amount}, esperado: ${EXPECTED_AMOUNT}` }),
          { status: 400, headers: { "Content-Type": "application/json" } }
        );
      }

      if (order.currency !== EXPECTED_CURRENCY) {
        return new Response(
          JSON.stringify({ error: `Moeda inesperada: ${order.currency}, esperado: ${EXPECTED_CURRENCY}` }),
          { status: 400, headers: { "Content-Type": "application/json" } }
        );
      }

      const payments: Array<Record<string, any>> = Array.isArray(order?.transactions?.payments)
        ? order.transactions.payments
        : [];
      const pixPayment = payments.find(
        (p) => p?.payment_method?.id === EXPECTED_PAYMENT_METHOD && p?.status === "processed"
      );
      if (!pixPayment) {
        return new Response(
          JSON.stringify({ error: "Pagamento PIX processado não encontrado na ordem" }),
          { status: 400, headers: { "Content-Type": "application/json" } }
        );
      }

      const userId = typeof order.external_reference === "string"
        ? order.external_reference.trim()
        : "";
      if (!userId || !UUID_RE.test(userId)) {
        return new Response(
          JSON.stringify({ error: "user_id (external_reference) inválido ou ausente na ordem" }),
          { status: 400, headers: { "Content-Type": "application/json" } }
        );
      }

      const approvedAt = order.last_updated_date ? new Date(order.last_updated_date) : new Date();
      const expiresAt = new Date(approvedAt.getTime() + 30 * 86400000).toISOString();

      // p_payment_id = ID da ordem (ORD...): idempotente em zoom_processed_payments.
      const { data: activationResult, error: activationError } = await supabase.rpc(
        "zoom_activate_subscription",
        {
          p_user_id: userId,
          p_payment_id: String(order.id),
          p_product_id: PRODUCT_ID,
          p_expires_at: expiresAt,
        }
      );

      if (activationError) {
        return new Response(
          JSON.stringify({ error: "Falha ao ativar assinatura", detail: activationError.message }),
          { status: 500, headers: { "Content-Type": "application/json" } }
        );
      }

      return new Response(
        JSON.stringify({
          success: true,
          already_processed: activationResult?.already_processed ?? false,
          subscription_status: activationResult?.subscription_status,
          subscription_expires_at: activationResult?.subscription_expires_at,
        }),
        { status: 200, headers: { "Content-Type": "application/json" } }
      );
    }

    // Fluxo legado Payments API: GET /v1/payments/{id}
    const mpResponse = await fetch(
      `https://api.mercadopago.com/v1/payments/${encodeURIComponent(resourceId)}`,
      { headers: { "Authorization": `Bearer ${accessToken}` } }
    );

    if (mpResponse.status === 404) {
      await mpResponse.text();
      return new Response(
        JSON.stringify({ received: true, ignored: true, reason: "payment_not_found" }),
        { status: 200, headers: { "Content-Type": "application/json" } }
      );
    }

    if (!mpResponse.ok) {
      const errorDetail = await mpResponse.text();
      return new Response(
        JSON.stringify({ error: "Falha ao consultar pagamento na API do Mercado Pago", detail: safeParse(errorDetail) }),
        { status: 502, headers: { "Content-Type": "application/json" } }
      );
    }

    const payment = await mpResponse.json();

    if (payment.status !== "approved") {
      return new Response(
        JSON.stringify({ received: true, activated: false, status: payment.status }),
        { status: 200, headers: { "Content-Type": "application/json" } }
      );
    }

    const transactionAmount = payment.transaction_amount;
    const currencyId = payment.currency_id;

    if (typeof transactionAmount !== "number" || Math.abs(transactionAmount - EXPECTED_AMOUNT) > 0.01) {
      return new Response(
        JSON.stringify({ error: `Valor inesperado: ${transactionAmount}, esperado: ${EXPECTED_AMOUNT}` }),
        { status: 400, headers: { "Content-Type": "application/json" } }
      );
    }

    if (currencyId !== EXPECTED_CURRENCY) {
      return new Response(
        JSON.stringify({ error: `Moeda inesperada: ${currencyId}, esperado: ${EXPECTED_CURRENCY}` }),
        { status: 400, headers: { "Content-Type": "application/json" } }
      );
    }

    if (payment.payment_method_id !== EXPECTED_PAYMENT_METHOD) {
      return new Response(
        JSON.stringify({ error: `Método de pagamento inesperado: ${payment.payment_method_id}, esperado: ${EXPECTED_PAYMENT_METHOD}` }),
        { status: 400, headers: { "Content-Type": "application/json" } }
      );
    }

    const userId = payment.external_reference ?? payment.metadata?.user_id;
    if (!userId) {
      return new Response(
        JSON.stringify({ error: "user_id (external_reference) ausente no pagamento" }),
        { status: 400, headers: { "Content-Type": "application/json" } }
      );
    }

    const metadataProductId = payment.metadata?.product_id;
    if (metadataProductId && metadataProductId !== PRODUCT_ID) {
      return new Response(
        JSON.stringify({ error: `product_id inesperado: ${metadataProductId}, esperado: ${PRODUCT_ID}` }),
        { status: 400, headers: { "Content-Type": "application/json" } }
      );
    }

    const approvedAt = payment.date_approved ? new Date(payment.date_approved) : new Date();
    const expiresAt = new Date(approvedAt.getTime() + 30 * 86400000).toISOString();

    const { data: activationResult, error: activationError } = await supabase.rpc(
      "zoom_activate_subscription",
      {
        p_user_id: userId,
        p_payment_id: String(payment.id),
        p_product_id: PRODUCT_ID,
        p_expires_at: expiresAt,
      }
    );

    if (activationError) {
      return new Response(
        JSON.stringify({ error: "Falha ao ativar assinatura", detail: activationError.message }),
        { status: 500, headers: { "Content-Type": "application/json" } }
      );
    }

    return new Response(
      JSON.stringify({
        success: true,
        already_processed: activationResult?.already_processed ?? false,
        subscription_status: activationResult?.subscription_status,
        subscription_expires_at: activationResult?.subscription_expires_at,
      }),
      { status: 200, headers: { "Content-Type": "application/json" } }
    );

  } catch (error) {
    console.error("mercadopago-webhook error:", error);
    return new Response(
      JSON.stringify({ error: "Erro interno no processamento do webhook" }),
      { status: 500, headers: { "Content-Type": "application/json" } }
    );
  }
});

function safeParse(text: string): unknown {
  try {
    return JSON.parse(text);
  } catch {
    return text.slice(0, 500);
  }
}

/**
 * Valida a assinatura HMAC do Mercado Pago (Orders API e Payments API).
 * Header x-signature: "ts=<timestamp>,v1=<signature>"
 * Manifesto: id:{data.id_url_lowercase};request-id:{x-request-id};ts:{ts};
 * Cada parâmetro só entra se presente; ts sempre presente.
 */
async function verifyMercadoPagoSignature(
  signatureHeader: string,
  requestIdHeader: string | null,
  dataIdQuery: string | null,
  secret: string
): Promise<boolean> {
  try {
    const parts = signatureHeader.split(",");
    let ts = "";
    let v1 = "";

    for (const part of parts) {
      const eq = part.indexOf("=");
      if (eq < 0) continue;
      const key = part.slice(0, eq).trim();
      const value = part.slice(eq + 1).trim();
      if (key === "ts") ts = value;
      else if (key === "v1") v1 = value;
    }

    if (!ts || !v1) {
      return false;
    }

    const cleanRequestId = requestIdHeader?.trim() ?? "";
    const cleanDataId = dataIdQuery?.trim() ?? "";

    const manifestParts: string[] = [];
    if (cleanDataId) {
      manifestParts.push(`id:${cleanDataId.toLowerCase()}`);
    }
    if (cleanRequestId) {
      manifestParts.push(`request-id:${cleanRequestId}`);
    }
    manifestParts.push(`ts:${ts}`);

    const manifest = manifestParts.join(";") + ";";

    const encoder = new TextEncoder();
    const keyData = encoder.encode(secret.trim());
    const messageData = encoder.encode(manifest);

    const cryptoKey = await crypto.subtle.importKey(
      "raw",
      keyData,
      { name: "HMAC", hash: "SHA-256" },
      false,
      ["sign"]
    );

    const signature = await crypto.subtle.sign("HMAC", cryptoKey, messageData);
    const signatureHex = Array.from(new Uint8Array(signature))
      .map(b => b.toString(16).padStart(2, "0"))
      .join("");

    return timingSafeEqual(v1, signatureHex);
  } catch {
    return false;
  }
}

function timingSafeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let result = 0;
  for (let i = 0; i < a.length; i++) {
    result |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }
  return result === 0;
}
