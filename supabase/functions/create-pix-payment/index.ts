// Supabase Edge Function: create-pix-payment
// Gera cobrança PIX via Mercado Pago Orders API (Checkout Transparente novo modelo).
// Env required: MERCADO_PAGO_ACCESS_TOKEN, SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY
// Opcional (SOMENTE staging/testes): MERCADO_PAGO_PIX_TEST_FIRST_NAME=APRO
//   (na Orders API em ambiente de teste, payer.first_name="APRO" faz o PIX ser
//    aprovado automaticamente em alguns segundos — nunca configurar em produção)
// Retorna: { pix_copia_e_cola, qr_code_base64, payment_id, expires_at, status, price_cents }

import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const PRODUCT_ID = "zoom_mensal";
const PIX_PRICE_CENTS = 990; // R$ 9,90 por mês

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    if (req.method !== "POST") {
      return new Response(
        JSON.stringify({ error: "Method not allowed" }),
        { status: 405, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    const supabase = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    );
    const token = (req.headers.get("Authorization") ?? "").replace("Bearer ", "").trim();
    const { data: { user }, error: authError } = await supabase.auth.getUser(token);
    if (authError || !user) {
      return new Response(
        JSON.stringify({ error: "Invalid session" }),
        { status: 401, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    const accessToken = Deno.env.get("MERCADO_PAGO_ACCESS_TOKEN");
    if (!accessToken) throw new Error("MERCADO_PAGO_ACCESS_TOKEN not configured");

    const amount = (PIX_PRICE_CENTS / 100).toFixed(2);
    const payer: Record<string, unknown> = { email: user.email };

    // Apenas em ambiente de teste configurado explicitamente via secret do projeto.
    const testFirstName = (Deno.env.get("MERCADO_PAGO_PIX_TEST_FIRST_NAME") ?? "").trim();
    if (testFirstName) {
      payer.first_name = testFirstName;
    }

    const mpResponse = await fetch("https://api.mercadopago.com/v1/orders", {
      method: "POST",
      headers: {
        "Authorization": `Bearer ${accessToken}`,
        "Content-Type": "application/json",
        "X-Idempotency-Key": `zoom_${user.id}_${crypto.randomUUID()}`,
      },
      body: JSON.stringify({
        type: "online",
        processing_mode: "automatic",
        total_amount: amount,
        external_reference: user.id,
        payer,
        transactions: {
          payments: [
            {
              amount: amount,
              payment_method: { id: "pix", type: "bank_transfer" },
            },
          ],
        },
      }),
    });

    const order = await mpResponse.json();
    if (!mpResponse.ok) {
      const mpMessage =
        order?.message ??
        (Array.isArray(order?.errors)
          ? order.errors.map((e: { message?: string }) => e?.message ?? "").filter(Boolean).join("; ")
          : "") ??
        "Erro ao gerar PIX";
      return new Response(
        JSON.stringify({
          error: mpMessage || "Erro ao gerar PIX",
          product_id: PRODUCT_ID,
          detail: order,
        }),
        { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    const firstPayment = Array.isArray(order?.transactions?.payments)
      ? order.transactions.payments[0]
      : undefined;
    const paymentMethod = firstPayment?.payment_method ?? {};
    const qrCode = paymentMethod.qr_code ?? "";
    const qrCodeBase64 = paymentMethod.qr_code_base64 ?? "";

    if (!order?.id || !qrCode) {
      return new Response(
        JSON.stringify({
          error: "Mercado Pago não retornou QR Code PIX",
          detail: order,
        }),
        { status: 502, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    // Não grava purchase_token antecipadamente: a ativação (e o purchase_token)
    // só acontecem via RPC zoom_activate_subscription quando o pagamento for
    // confirmado (status processed) pelo webhook.

    return new Response(
      JSON.stringify({
        pix_copia_e_cola: qrCode,
        qr_code_base64: qrCodeBase64,
        payment_id: String(order.id),
        order_id: String(order.id),
        expires_at: firstPayment?.date_of_expiration ?? null,
        status: order.status,
        status_detail: order.status_detail,
        price_cents: PIX_PRICE_CENTS,
      }),
      { headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  } catch (error) {
    return new Response(
      JSON.stringify({ error: String(error) }),
      { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  }
});
