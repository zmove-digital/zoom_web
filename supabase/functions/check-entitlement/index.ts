// Supabase Edge Function: check-entitlement
// Deploy: Functions → New Function → check-entitlement → cole este código
// Requer JWT do usuário logado (Authorization: Bearer <access_token>)
// Retorna: { unlocked, isPurchased, trialStartedAt, trialEndsAt, daysRemaining,
//            subscriptionStatus, subscriptionExpiresAt }

import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const PRODUCT_ID = "zoom_mensal";
const TRIAL_DAYS = 7;

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const supabase = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    );

    // Pega o usuário autenticado pelo token (não confia no body)
    const authHeader = req.headers.get("Authorization") ?? "";
    const token = authHeader.replace("Bearer ", "");
    const { data: { user }, error: authError } = await supabase.auth.getUser(token);
    if (authError || !user) {
      return new Response(
        JSON.stringify({ error: "Invalid session" }),
        { status: 401, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    let { data: profile } = await supabase
      .from("profiles")
      .select(
        "trial_started_at, subscription_status, product_id, purchase_token, subscription_expires_at",
      )
      .eq("id", user.id)
      .single();

    // Primeiro acesso: inicia trial de 7 dias no servidor
    if (!profile || !profile.trial_started_at) {
      const { data: created, error: upsertError } = await supabase
        .from("profiles")
        .upsert(
          {
            id: user.id,
            email: user.email,
            trial_started_at: new Date().toISOString(),
            subscription_status: "trial",
          },
          { onConflict: "id" },
        )
        .select(
          "trial_started_at, subscription_status, product_id, purchase_token, subscription_expires_at",
        )
        .single();
      if (upsertError) throw upsertError;
      profile = created;
    }

    const now = new Date();
    const trialStart = new Date(profile.trial_started_at);
    const trialEndsAt = new Date(trialStart.getTime() + TRIAL_DAYS * 86400000);
    const trialActive = now < trialEndsAt;

    const expiresAt = profile.subscription_expires_at
      ? new Date(profile.subscription_expires_at)
      : null;
    const active =
      profile.subscription_status === "active" &&
      profile.product_id === PRODUCT_ID &&
      expiresAt != null &&
      now < expiresAt;

    const unlocked = active || trialActive;
    const ms = trialEndsAt.getTime() - now.getTime();
    const daysRemaining = ms > 0 ? Math.ceil(ms / 86400000) : 0;

    const status = active
      ? "active"
      : trialActive
        ? "trial"
        : expiresAt != null && now >= expiresAt
          ? "expired"
          : "canceled";

    return new Response(
      JSON.stringify({
        unlocked,
        isPurchased: active,
        trialStartedAt: profile.trial_started_at,
        trialEndsAt: trialEndsAt.toISOString(),
        daysRemaining: active ? 0 : daysRemaining,
        subscriptionStatus: status,
        subscriptionExpiresAt: expiresAt?.toISOString() ?? null,
        productId: PRODUCT_ID,
        purchaseToken: profile.purchase_token,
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
