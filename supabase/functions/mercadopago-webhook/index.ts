// Supabase Edge Function: mercadopago-webhook
// IMPORTANTE: esta função deve ser pública (verify_jwt = false) — Mercado Pago chama sem JWT
// Env required: MERCADO_PAGO_ACCESS_TOKEN, MERCADO_PAGO_WEBHOOK_SECRET, SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY
// Eventos no Mercado Pago (Webhooks produção):
// - Order (Mercado Pago) (type=order) — PIX avulso (Orders API)
// - Pagamentos (type=payment) — PIX avulso legado e pagamentos de assinaturas
// - Planos e assinaturas: Vinculação de uma assinatura (subscription_preapproval)
// - Planos e assinaturas: Pagamento recorrente de uma assinatura (subscription_authorized_payment)

import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const PRODUCT_ID = "zoom_mensal";
const EXPECTED_AMOUNT = 9.90; // R$ 9,90
const EXPECTED_CURRENCY = "BRL";
const EXPECTED_PAYMENT_METHOD = "pix";
const SUBSCRIPTION_GRACE_DAYS = 3;
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

type SupabaseClient = ReturnType<typeof createClient>;

serve(async (req) => {
  try {
    const signatureHeader = req.headers.get("x-signature");
    const requestIdHeader = req.headers.get("x-request-id");
    const webhookSecret = Deno.env.get("MERCADO_PAGO_WEBHOOK_SECRET");

    if (!signatureHeader || !webhookSecret) {
      return jsonResponse(
        { error: "Header x-signature ou segredo não configurado" },
        401,
      );
    }

    const url = new URL(req.url);
    const body = await req.json().catch(() => null);

    let topic: string | null =
      url.searchParams.get("type") ??
      url.searchParams.get("topic") ??
      body?.type ??
      body?.topic ??
      null;
    if (typeof topic === "string") {
      topic = topic.trim().toLowerCase();
      if (topic.includes(".")) topic = topic.split(".")[0];
    }
    if (topic === "authorized_payment") topic = "subscription_authorized_payment";
    if (topic === "preapproval") topic = "subscription_preapproval";

    // Aceita Orders, Payments e Assinaturas. Demais tópicos são ignorados com 200.
    const allowedTopics = [
      "order",
      "payment",
      "subscription_preapproval",
      "subscription_authorized_payment",
    ];
    if (topic && !allowedTopics.includes(topic)) {
      return jsonResponse({ received: true, ignored: true, topic });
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
      webhookSecret,
    );

    if (!signatureValid) {
      return jsonResponse({ error: "Assinatura inválida" }, 401);
    }

    if (!resourceId) {
      return jsonResponse(
        { received: true, ignored: true, reason: "sem data.id" },
      );
    }

    const accessToken = Deno.env.get("MERCADO_PAGO_ACCESS_TOKEN")!;
    const supabase = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    );

    // -------------------------------------------------------------------------
    // ASSINATURAS RECORRENTES: cobrança mensal (invoice / authorized_payment)
    // -------------------------------------------------------------------------
    if (topic === "subscription_authorized_payment") {
      const res = await mpGet(
        `/authorized_payments/${encodeURIComponent(resourceId)}`,
        accessToken,
      );
      if (res.status === 404) {
        return jsonResponse(
          { received: true, ignored: true, reason: "invoice_not_found" },
        );
      }
      if (!res.ok || !res.data) {
        return jsonResponse(
          { error: "Falha ao consultar cobrança da assinatura no Mercado Pago" },
          502,
        );
      }

      const invoice = res.data;
      if (invoice?.payment?.status !== "approved") {
        return jsonResponse({
          received: true,
          activated: false,
          status: invoice.status,
          paymentStatus: invoice?.payment?.status ?? null,
        });
      }

      const result = await activateApprovedInvoice(
        supabase,
        accessToken,
        invoice,
        null,
      );
      if (result.retryable) {
        return jsonResponse(
          { error: "Falha temporária ao ativar assinatura", detail: result },
          500,
        );
      }
      return jsonResponse({ received: true, ...result });
    }

    // -------------------------------------------------------------------------
    // ASSINATURAS RECORRENTES: vínculo/atualização/cancelamento da assinatura
    // -------------------------------------------------------------------------
    if (topic === "subscription_preapproval") {
      const res = await mpGet(
        `/preapproval/${encodeURIComponent(resourceId)}`,
        accessToken,
      );
      if (res.status === 404) {
        return jsonResponse(
          { received: true, ignored: true, reason: "preapproval_not_found" },
        );
      }
      if (!res.ok || !res.data) {
        return jsonResponse(
          { error: "Falha ao consultar assinatura no Mercado Pago" },
          502,
        );
      }

      const preapproval = res.data;
      const resolved = await resolveSubscriptionUser(
        supabase,
        preapproval,
        null,
      );
      if (!resolved) {
        // Assinatura não pertence a um usuário ZOOM conhecido: ignora sem erro.
        return jsonResponse({
          received: true,
          ignored: true,
          reason: "user_not_found",
          status: preapproval.status,
        });
      }

      await supabase
        .from("profiles")
        .update({
          mp_subscription_id: String(preapproval.id),
          mp_subscription_synced_at: new Date().toISOString(),
        })
        .eq("id", resolved.userId);

      // Se a assinatura já está autorizada (ou pausada/cancelada após uso),
      // aproveita para sincronizar cobranças aprovadas ainda não processadas.
      let syncSummary: Record<string, unknown> = { invoicesActivated: 0 };
      if (preapproval.status !== "pending") {
        const syncRes = await syncPreapprovalApprovedInvoices(
          supabase,
          accessToken,
          preapproval,
          resolved.userId,
        );
        if (syncRes.retryable) {
          return jsonResponse(
            { error: "Falha temporária ao sincronizar cobranças da assinatura" },
            500,
          );
        }
        syncSummary = syncRes;
      }

      return jsonResponse({
        received: true,
        subscriptionStatus: preapproval.status,
        userId: resolved.userId,
        ...syncSummary,
      });
    }

    // -------------------------------------------------------------------------
    // ORDERS API (PIX avulso)
    // -------------------------------------------------------------------------
    const isOrder = topic === "order" || resourceId.startsWith("ORD");

    if (isOrder) {
      const mpResponse = await fetch(
        `https://api.mercadopago.com/v1/orders/${encodeURIComponent(resourceId)}`,
        {
          headers: { "Authorization": `Bearer ${accessToken}` },
          signal: AbortSignal.timeout(15000),
        },
      );

      if (mpResponse.status === 404) {
        await mpResponse.text();
        return jsonResponse(
          { received: true, ignored: true, reason: "order_not_found" },
        );
      }

      if (!mpResponse.ok) {
        const errorDetail = await mpResponse.text();
        return jsonResponse(
          { error: "Falha ao consultar ordem na API do Mercado Pago", detail: safeParse(errorDetail) },
          502,
        );
      }

      const order = await mpResponse.json();

      if (order.status !== "processed") {
        return jsonResponse({
          received: true,
          activated: false,
          status: order.status,
          status_detail: order.status_detail,
        });
      }

      const totalAmount = Number(order.total_amount);
      if (!Number.isFinite(totalAmount) || Math.abs(totalAmount - EXPECTED_AMOUNT) > 0.01) {
        return jsonResponse(
          { error: `Valor inesperado: ${order.total_amount}, esperado: ${EXPECTED_AMOUNT}` },
          400,
        );
      }

      if (order.currency !== EXPECTED_CURRENCY) {
        return jsonResponse(
          { error: `Moeda inesperada: ${order.currency}, esperado: ${EXPECTED_CURRENCY}` },
          400,
        );
      }

      const payments: Array<Record<string, any>> = Array.isArray(order?.transactions?.payments)
        ? order.transactions.payments
        : [];
      const pixPayment = payments.find(
        (p) => p?.payment_method?.id === EXPECTED_PAYMENT_METHOD && p?.status === "processed",
      );
      if (!pixPayment) {
        return jsonResponse(
          { error: "Pagamento PIX processado não encontrado na ordem" },
          400,
        );
      }

      const userId = typeof order.external_reference === "string"
        ? order.external_reference.trim()
        : "";
      if (!userId || !UUID_RE.test(userId)) {
        return jsonResponse(
          { error: "user_id (external_reference) inválido ou ausente na ordem" },
          400,
        );
      }

      const approvedAt = order.last_updated_date ? new Date(order.last_updated_date) : new Date();
      const expiresAt = new Date(approvedAt.getTime() + 30 * 86400000).toISOString();

      const { data: activationResult, error: activationError } = await supabase.rpc(
        "zoom_activate_subscription",
        {
          p_user_id: userId,
          p_payment_id: String(order.id),
          p_product_id: PRODUCT_ID,
          p_expires_at: expiresAt,
        },
      );

      if (activationError) {
        return jsonResponse(
          { error: "Falha ao ativar assinatura", detail: activationError.message },
          500,
        );
      }

      return jsonResponse({
        success: true,
        already_processed: activationResult?.already_processed ?? false,
        subscription_status: activationResult?.subscription_status,
        subscription_expires_at: activationResult?.subscription_expires_at,
      });
    }

    // -------------------------------------------------------------------------
    // PAYMENTS API: PIX avulso legado OU pagamento de cobrança recorrente
    // -------------------------------------------------------------------------
    const mpResponse = await fetch(
      `https://api.mercadopago.com/v1/payments/${encodeURIComponent(resourceId)}`,
      {
        headers: { "Authorization": `Bearer ${accessToken}` },
        signal: AbortSignal.timeout(15000),
      },
    );

    if (mpResponse.status === 404) {
      await mpResponse.text();
      return jsonResponse(
        { received: true, ignored: true, reason: "payment_not_found" },
      );
    }

    if (!mpResponse.ok) {
      const errorDetail = await mpResponse.text();
      return jsonResponse(
        { error: "Falha ao consultar pagamento na API do Mercado Pago", detail: safeParse(errorDetail) },
        502,
      );
    }

    const payment = await mpResponse.json();

    if (payment.status !== "approved") {
      return jsonResponse({ received: true, activated: false, status: payment.status });
    }

    // Se não for PIX com external_reference UUID, pode ser cobrança de assinatura
    // (cartão/saldo MP). Procura a cobrança (invoice) correspondente.
    const looksLikeLegacyPix =
      payment.payment_method_id === EXPECTED_PAYMENT_METHOD &&
      !payment.metadata?.preapproval_id;

    if (!looksLikeLegacyPix) {
      const invoiceSearch = await mpGet(
        `/authorized_payments/search?payment_id=${encodeURIComponent(String(payment.id))}`,
        accessToken,
      );
      if (!invoiceSearch.ok) {
        // Para cobrança de assinatura (cartão/saldo) não dá para perder o evento
        // por falha temporária de consulta: devolve 502 para o MP reenviar.
        if (payment.payment_method_id !== EXPECTED_PAYMENT_METHOD) {
          return jsonResponse(
            { error: "Falha temporária ao consultar cobrança da assinatura" },
            502,
          );
        }
      } else {
        const results = Array.isArray(invoiceSearch.data?.results)
          ? invoiceSearch.data.results
          : [];
        const matching = results.find(
          (inv: Record<string, any>) =>
            String(inv?.payment?.id ?? "") === String(payment.id),
        );

        if (matching) {
          const result = await activateApprovedInvoice(
            supabase,
            accessToken,
            matching,
            null,
          );
          if (result.retryable) {
            return jsonResponse(
              { error: "Falha temporária ao ativar assinatura a partir do pagamento", detail: result },
              500,
            );
          }
          return jsonResponse({ received: true, source: "subscription_payment", ...result });
        }

        // Pagamento avulso fora do fluxo ZOOM: ignora com 200 para o MP não reenviar.
        if (payment.payment_method_id !== EXPECTED_PAYMENT_METHOD) {
          return jsonResponse({
            received: true,
            ignored: true,
            reason: "non_subscription_payment",
            payment_method_id: payment.payment_method_id,
          });
        }
      }
    }

    // Fluxo PIX existente (mantido integralmente)
    const transactionAmount = payment.transaction_amount;
    const currencyId = payment.currency_id;

    if (typeof transactionAmount !== "number" || Math.abs(transactionAmount - EXPECTED_AMOUNT) > 0.01) {
      return jsonResponse(
        { error: `Valor inesperado: ${transactionAmount}, esperado: ${EXPECTED_AMOUNT}` },
        400,
      );
    }

    if (currencyId !== EXPECTED_CURRENCY) {
      return jsonResponse(
        { error: `Moeda inesperada: ${currencyId}, esperado: ${EXPECTED_CURRENCY}` },
        400,
      );
    }

    if (payment.payment_method_id !== EXPECTED_PAYMENT_METHOD) {
      return jsonResponse(
        { error: `Método de pagamento inesperado: ${payment.payment_method_id}, esperado: ${EXPECTED_PAYMENT_METHOD}` },
        400,
      );
    }

    const userId = payment.external_reference ?? payment.metadata?.user_id;
    if (!userId) {
      return jsonResponse(
        { error: "user_id (external_reference) ausente no pagamento" },
        400,
      );
    }

    const metadataProductId = payment.metadata?.product_id;
    if (metadataProductId && metadataProductId !== PRODUCT_ID) {
      return jsonResponse(
        { error: `product_id inesperado: ${metadataProductId}, esperado: ${PRODUCT_ID}` },
        400,
      );
    }

    const approvedAt = payment.date_approved ? new Date(payment.date_approved) : new Date();
    let expiresMs = approvedAt.getTime() + 30 * 86400000;
    if (UUID_RE.test(String(userId))) {
      const { data: prof } = await supabase
        .from("profiles")
        .select("subscription_expires_at")
        .eq("id", String(userId))
        .maybeSingle();
      const currentExp = prof?.subscription_expires_at
        ? new Date(prof.subscription_expires_at).getTime()
        : NaN;
      if (Number.isFinite(currentExp)) expiresMs = Math.max(expiresMs, currentExp);
    }
    const expiresAt = new Date(expiresMs).toISOString();

    const { data: activationResult, error: activationError } = await supabase.rpc(
      "zoom_activate_subscription",
      {
        p_user_id: userId,
        p_payment_id: String(payment.id),
        p_product_id: PRODUCT_ID,
        p_expires_at: expiresAt,
      },
    );

    if (activationError) {
      return jsonResponse(
        { error: "Falha ao ativar assinatura", detail: activationError.message },
        500,
      );
    }

    return jsonResponse({
      success: true,
      already_processed: activationResult?.already_processed ?? false,
      subscription_status: activationResult?.subscription_status,
      subscription_expires_at: activationResult?.subscription_expires_at,
    });
  } catch (error) {
    console.error("mercadopago-webhook error:", error);
    return jsonResponse(
      { error: "Erro interno no processamento do webhook" },
      500,
    );
  }
});

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

// ============================================================================
// Helpers de Assinaturas Recorrentes (PreApproval / Authorized Payments)
// ============================================================================

async function mpGet(
  pathAndQuery: string,
  accessToken: string,
): Promise<{ ok: boolean; status: number; data: Record<string, any> | null }> {
  const res = await fetch(`https://api.mercadopago.com${pathAndQuery}`, {
    method: "GET",
    headers: { "Authorization": `Bearer ${accessToken}` },
    signal: AbortSignal.timeout(12000),
  });
  const text = await res.text();
  let data: Record<string, any> | null = null;
  try {
    data = text ? JSON.parse(text) : null;
  } catch {
    data = null;
  }
  return { ok: res.ok, status: res.status, data };
}

interface ResolvedSubscriptionUser {
  userId: string;
  currentExpiresAt: string | null;
}

async function resolveSubscriptionUser(
  supabase: SupabaseClient,
  preapproval: Record<string, any> | null,
  invoice: Record<string, any> | null,
): Promise<ResolvedSubscriptionUser | null> {
  const candidates = [
    preapproval?.external_reference,
    invoice?.external_reference,
  ];
  for (const c of candidates) {
    const ext = typeof c === "string" ? c.trim() : "";
    if (ext && UUID_RE.test(ext)) {
      const { data: p } = await supabase
        .from("profiles")
        .select("id, subscription_expires_at")
        .eq("id", ext)
        .maybeSingle();
      if (p) {
        return { userId: String(p.id), currentExpiresAt: p.subscription_expires_at ?? null };
      }
    }
  }

  // Fallback seguro por e-mail do pagador (ex.: assinatura criada manualmente no MP
  // com o mesmo e-mail da conta ZOOM).
  const payerEmail = typeof preapproval?.payer_email === "string"
    ? preapproval.payer_email.trim()
    : "";
  if (payerEmail) {
    const { data: p } = await supabase
      .from("profiles")
      .select("id, subscription_expires_at")
      .ilike("email", payerEmail)
      .limit(1)
      .maybeSingle();
    if (p) {
      return { userId: String(p.id), currentExpiresAt: p.subscription_expires_at ?? null };
    }
  }

  return null;
}

function computeSubscriptionExpiresAt(
  preapproval: Record<string, any> | null,
  currentExpiresAtIso: string | null,
): string {
  const now = Date.now();
  const currentExp = currentExpiresAtIso ? new Date(currentExpiresAtIso).getTime() : NaN;
  const validCurrentExp = Number.isFinite(currentExp) ? currentExp : 0;
  const nextPayRaw = preapproval?.next_payment_date;
  const nextPay = nextPayRaw ? new Date(nextPayRaw).getTime() : NaN;

  let candidate: number;
  if (Number.isFinite(nextPay) && nextPay > now) {
    candidate = Math.max(
      nextPay + SUBSCRIPTION_GRACE_DAYS * 86400_000,
      now + 28 * 86400_000,
      validCurrentExp,
    );
  } else {
    candidate = Math.max(now, validCurrentExp) + 30 * 86400_000;
  }
  return new Date(candidate).toISOString();
}

async function activateApprovedInvoice(
  supabase: SupabaseClient,
  accessToken: string,
  invoice: Record<string, any>,
  preapprovalHint: Record<string, any> | null,
): Promise<Record<string, any>> {
  if (invoice?.payment?.status !== "approved" || invoice?.payment?.id == null) {
    return { activated: false, reason: "payment_not_approved" };
  }

  const paymentId = String(invoice.payment.id);
  const dedupeId = `sub_${paymentId}`;

  let preapproval = preapprovalHint;
  const preapprovalId = invoice?.preapproval_id != null
    ? String(invoice.preapproval_id)
    : (preapproval?.id != null ? String(preapproval.id) : "");

  if (!preapproval || (preapprovalId && String(preapproval.id) !== preapprovalId)) {
    if (!preapprovalId) {
      return { activated: false, reason: "missing_preapproval_id" };
    }
    const res = await mpGet(
      `/preapproval/${encodeURIComponent(preapprovalId)}`,
      accessToken,
    );
    if (res.status === 404) {
      return { activated: false, reason: "preapproval_not_found" };
    }
    if (!res.ok || !res.data) {
      return { activated: false, retryable: true, reason: "preapproval_fetch_failed" };
    }
    preapproval = res.data;
  }

  const amount = invoice?.transaction_amount != null
    ? Number(invoice.transaction_amount)
    : Number(preapproval?.auto_recurring?.transaction_amount);
  const currency = String(
    invoice?.currency_id ?? preapproval?.auto_recurring?.currency_id ?? EXPECTED_CURRENCY,
  );
  if (!Number.isFinite(amount) || Math.abs(amount - EXPECTED_AMOUNT) > 0.01) {
    return { activated: false, reason: "amount_mismatch", amount };
  }
  if (currency !== EXPECTED_CURRENCY) {
    return { activated: false, reason: "currency_mismatch", currency };
  }

  const resolved = await resolveSubscriptionUser(supabase, preapproval, invoice);
  if (!resolved) {
    return { activated: false, reason: "user_not_found" };
  }

  const expiresAt = computeSubscriptionExpiresAt(
    preapproval,
    resolved.currentExpiresAt,
  );

  const { data: activationResult, error: activationError } = await supabase.rpc(
    "zoom_activate_subscription",
    {
      p_user_id: resolved.userId,
      p_payment_id: dedupeId,
      p_product_id: PRODUCT_ID,
      p_expires_at: expiresAt,
    },
  );

  if (activationError) {
    return {
      activated: false,
      retryable: true,
      reason: "rpc_error",
      detail: activationError.message,
    };
  }

  await supabase
    .from("profiles")
    .update({
      mp_subscription_id: String(preapproval.id),
      mp_subscription_synced_at: new Date().toISOString(),
    })
    .eq("id", resolved.userId);

  return {
    activated: true,
    already_processed: activationResult?.already_processed ?? false,
    userId: resolved.userId,
    subscription_status: activationResult?.subscription_status,
    subscription_expires_at: activationResult?.subscription_expires_at ?? expiresAt,
  };
}

async function syncPreapprovalApprovedInvoices(
  supabase: SupabaseClient,
  accessToken: string,
  preapproval: Record<string, any>,
  expectedUserId: string,
): Promise<Record<string, any>> {
  const preapprovalId = String(preapproval.id ?? "");
  if (!preapprovalId) return { invoicesActivated: 0 };

  const search = await mpGet(
    `/authorized_payments/search?preapproval_id=${encodeURIComponent(preapprovalId)}&limit=10`,
    accessToken,
  );
  if (!search.ok || !search.data) {
    return { retryable: true, reason: "invoice_search_failed" };
  }

  const results = Array.isArray(search.data.results) ? search.data.results : [];
  const approved = results
    .filter((inv: Record<string, any>) => inv?.payment?.status === "approved")
    .sort((a: Record<string, any>, b: Record<string, any>) =>
      String(a.date_created ?? "").localeCompare(String(b.date_created ?? "")),
    );

  if (approved.length === 0) return { invoicesActivated: 0 };

  const dedupeIds = approved.map((inv: Record<string, any>) =>
    `sub_${String(inv.payment.id)}`
  );
  const { data: existing } = await supabase
    .from("zoom_processed_payments")
    .select("payment_id")
    .in("payment_id", dedupeIds);
  const already = new Set<string>(
    (existing ?? []).map((r: { payment_id: string }) => String(r.payment_id)),
  );

  let activatedNew = 0;
  let lastExpiresAt: string | null = null;
  for (const invoice of approved) {
    if (already.has(`sub_${String(invoice.payment.id)}`)) continue;
    const res = await activateApprovedInvoice(
      supabase,
      accessToken,
      invoice,
      preapproval,
    );
    if (res.retryable) return { retryable: true };
    if (res.activated && !res.already_processed) {
      activatedNew++;
      lastExpiresAt = String(res.subscription_expires_at ?? "");
    }
  }

  return {
    invoicesActivated: activatedNew,
    expectedUserId,
    ...(lastExpiresAt ? { subscription_expires_at: lastExpiresAt } : {}),
  };
}

function safeParse(text: string): unknown {
  try {
    return JSON.parse(text);
  } catch {
    return text.slice(0, 500);
  }
}

/**
 * Valida a assinatura HMAC do Mercado Pago (Orders API, Payments API e Assinaturas).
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
