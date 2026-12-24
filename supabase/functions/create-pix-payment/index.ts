// Supabase Edge Function: create-pix-payment
// Deploy: Functions → New Function → create-pix-payment → cole este código
// Env required: MERCADO_PAGO_ACCESS_TOKEN, SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY
// Retorna: { pix_copia_e_cola, qr_code_base64, payment_id, expires_at }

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
    const supabase = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    );
    const token = (req.headers.get("Authorization") ?? "").replace("Bearer ", "");
    const { data: { user }, error: authError } = await supabase.auth.getUser(token);
    if (authError || !user) {
      return new Response(
        JSON.stringify({ error: "Invalid session" }),
        { status: 401, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    const accessToken = Deno.env.get("MERCADO_PAGO_ACCESS_TOKEN");
    if (!accessToken) throw new Error("MERCADO_PAGO_ACCESS_TOKEN not configured");

    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const mpResponse = await fetch("https://api.mercadopago.com/v1/payments", {
      method: "POST",
      headers: {
        "Authorization": `Bearer ${accessToken}`,
        "Content-Type": "application/json",
        "X-Idempotency-Key": `zoom_${user.id}_${Date.now()}`,
      },
      body: JSON.stringify({
        transaction_amount: PIX_PRICE_CENTS / 100,
        description: "ZOOM - Assinatura Mensal (PIX)",
        payment_method_id: "pix",
        payer: { email: user.email },
        external_reference: user.id,
        metadata: { product_id: PRODUCT_ID, user_id: user.id, plan: "mensal" },
        notification_url: `${supabaseUrl}/functions/v1/mercadopago-webhook`,
      }),
    });

    const payment = await mpResponse.json();
    if (!mpResponse.ok) {
      return new Response(
        JSON.stringify({ error: payment.message ?? "Erro ao gerar PIX", detail: payment }),
        { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    await supabase
      .from("profiles")
      .update({ purchase_token: String(payment.id), updated_at: new Date().toISOString() })
      .eq("id", user.id);

    const txData = payment.point_of_interaction?.transaction_data ?? {};
    return new Response(
      JSON.stringify({
        pix_copia_e_cola: txData.qr_code,
        qr_code_base64: txData.qr_code_base64,
        payment_id: payment.id,
        expires_at: payment.date_of_expiration,
        status: payment.status,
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
