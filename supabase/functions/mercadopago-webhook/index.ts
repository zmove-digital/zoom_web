// Supabase Edge Function: mercadopago-webhook
// Deploy: Functions → New Function → mercadopago-webhook → cole este código
// IMPORTANTE: esta função deve ser pública (verify_jwt = false) — Mercado Pago chama sem JWT
// Env required: MERCADO_PAGO_ACCESS_TOKEN, SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY
// Configurar no Mercado Pago: Webhooks → URL desta função → evento "payment"

import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const PRODUCT_ID = "zoom_mensal";

serve(async (req) => {
  try {
    const supabase = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    );
    const body = await req.json();
    const paymentId = body?.data?.id;

    if (body?.type === "payment" && paymentId) {
      const accessToken = Deno.env.get("MERCADO_PAGO_ACCESS_TOKEN")!;
      const mpResponse = await fetch(
        `https://api.mercadopago.com/v1/payments/${paymentId}`,
        { headers: { "Authorization": `Bearer ${accessToken}` } },
      );
      const payment = await mpResponse.json();

      const userId = payment.external_reference ?? payment.metadata?.user_id;
      if (payment.status === "approved" && userId) {
        // Assinatura mensal: válida por 30 dias a partir do pagamento
        const expiresAt = new Date(Date.now() + 30 * 86400000).toISOString();
        await supabase
          .from("profiles")
          .update({
            subscription_status: "active",
            product_id: PRODUCT_ID,
            purchase_token: String(payment.id),
            subscription_expires_at: expiresAt,
            updated_at: new Date().toISOString(),
          })
          .eq("id", userId);
      }
    }

    return new Response("OK", { status: 200 });
  } catch (error) {
    return new Response(JSON.stringify({ error: String(error) }), { status: 500 });
  }
});
