// Supabase Edge Function: check-entitlement
// Requer JWT do usuário logado (Authorization: Bearer <access_token>)
// Retorna: { unlocked, isPurchased, trialStartedAt, trialEndsAt, daysRemaining,
//            subscriptionStatus, subscriptionExpiresAt }
//
// Além do estado salvo em profiles, faz uma sincronização complementar e
// limitada (throttled) com o Mercado Pago para assinaturas recorrentes criadas
// via create-subscription. Assim o acesso é liberado/renovado mesmo que algum
// webhook esteja atrasado ou desabilitado no painel do Mercado Pago.

import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const PRODUCT_ID = "zoom_mensal";
const TRIAL_DAYS = 7;
const EXPECTED_AMOUNT = 9.9;
const EXPECTED_CURRENCY = "BRL";
const GRACE_DAYS = 3;

const PROFILE_SELECT =
  "trial_started_at, subscription_status, product_id, purchase_token, subscription_expires_at, mp_subscription_id, mp_subscription_synced_at";

type SupabaseClient = ReturnType<typeof createClient>;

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
    const token = authHeader.replace("Bearer ", "").trim();
    const { data: { user }, error: authError } = await supabase.auth.getUser(token);
    if (authError || !user) {
      return jsonResponse({ error: "Invalid session" }, 401);
    }

    let { data: profile } = await supabase
      .from("profiles")
      .select(PROFILE_SELECT)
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
        .select(PROFILE_SELECT)
        .single();
      if (upsertError) throw upsertError;
      profile = created;
    }

    // Sincronização complementar com Mercado Pago (nunca derruba o entitlement).
    const mpToken = Deno.env.get("MERCADO_PAGO_ACCESS_TOKEN");
    if (mpToken && profile?.mp_subscription_id) {
      try {
        if (await shouldSyncMpSubscription(profile)) {
          await supabase
            .from("profiles")
            .update({ mp_subscription_synced_at: new Date().toISOString() })
            .eq("id", user.id);

          await syncUserSubscriptionWithMp(
            supabase,
            mpToken,
            user.id,
            profile.mp_subscription_id,
            profile.subscription_expires_at ?? null,
          );

          const { data: refreshed } = await supabase
            .from("profiles")
            .select(PROFILE_SELECT)
            .eq("id", user.id)
            .single();
          if (refreshed) profile = refreshed;
        }
      } catch (syncError) {
        console.error("check-entitlement MP sync error:", syncError);
      }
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

    return jsonResponse({
      unlocked,
      isPurchased: active,
      trialStartedAt: profile.trial_started_at,
      trialEndsAt: trialEndsAt.toISOString(),
      daysRemaining: active ? 0 : daysRemaining,
      subscriptionStatus: status,
      subscriptionExpiresAt: expiresAt?.toISOString() ?? null,
      productId: PRODUCT_ID,
      purchaseToken: profile.purchase_token,
      hasMpSubscription: Boolean(profile.mp_subscription_id),
    });
  } catch (error) {
    return jsonResponse({ error: String(error) }, 500);
  }
});

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

async function shouldSyncMpSubscription(profile: Record<string, any>): Promise<boolean> {
  const now = Date.now();
  const lastSyncRaw = profile.mp_subscription_synced_at;
  const lastSync = lastSyncRaw ? new Date(lastSyncRaw).getTime() : NaN;
  const msSinceSync = Number.isFinite(lastSync) ? now - lastSync : Number.POSITIVE_INFINITY;

  const expRaw = profile.subscription_expires_at;
  const expMs = expRaw ? new Date(expRaw).getTime() : NaN;
  const isActive =
    profile.subscription_status === "active" &&
    profile.product_id === PRODUCT_ID &&
    Number.isFinite(expMs) &&
    expMs > now;

  if (!isActive) {
    // Ainda aguardando a primeira ativação: confere no MP no máximo a cada 20s.
    return msSinceSync >= 20_000;
  }

  // Já ativa: apenas perto do vencimento (janela de 7 dias) confere a renovação
  // mensal no MP (no máximo a cada 6h), caso algum webhook de renovação falhe.
  const withinRenewalWindow = expMs - now <= 7 * 86400_000;
  return withinRenewalWindow && msSinceSync >= 6 * 3600_000;
}

async function mpGet(
  pathAndQuery: string,
  accessToken: string,
): Promise<{ ok: boolean; status: number; data: Record<string, any> | null }> {
  const res = await fetch(`https://api.mercadopago.com${pathAndQuery}`, {
    method: "GET",
    headers: { "Authorization": `Bearer ${accessToken}` },
    signal: AbortSignal.timeout(8000),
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

async function syncUserSubscriptionWithMp(
  supabase: SupabaseClient,
  accessToken: string,
  userId: string,
  preapprovalId: string,
  currentExpiresAt: string | null,
): Promise<void> {
  const preRes = await mpGet(
    `/preapproval/${encodeURIComponent(preapprovalId)}`,
    accessToken,
  );
  if (!preRes.ok || !preRes.data) return;

  const preapproval = preRes.data;
  const extRef = typeof preapproval.external_reference === "string"
    ? preapproval.external_reference.trim()
    : "";

  // Só aceita assinatura explicitamente vinculada a este usuário (user.id).
  if (extRef !== userId) return;

  if (preapproval.status === "pending") return;

  await syncApprovedInvoices(supabase, accessToken, preapproval, userId, currentExpiresAt);
}

async function syncApprovedInvoices(
  supabase: SupabaseClient,
  accessToken: string,
  preapproval: Record<string, any>,
  userId: string,
  currentExpiresAtIso: string | null,
): Promise<void> {
  const preapprovalId = String(preapproval.id ?? "");
  if (!preapprovalId) return;

  const search = await mpGet(
    `/authorized_payments/search?preapproval_id=${encodeURIComponent(preapprovalId)}&limit=10`,
    accessToken,
  );
  if (!search.ok || !search.data) return;

  const results = Array.isArray(search.data.results) ? search.data.results : [];
  const approved = results
    .filter((inv: Record<string, any>) =>
      inv?.payment?.status === "approved" && inv?.payment?.id != null
    )
    .sort((a: Record<string, any>, b: Record<string, any>) =>
      String(a.date_created ?? "").localeCompare(String(b.date_created ?? "")),
    );
  if (approved.length === 0) return;

  // Filtra cobranças já processadas para não repetir RPCs à toa.
  const paymentIds = approved
    .map((inv: Record<string, any>) => `sub_${String(inv.payment.id)}`);
  const { data: existing } = await supabase
    .from("zoom_processed_payments")
    .select("payment_id")
    .in("payment_id", paymentIds);
  const already = new Set<string>(
    (existing ?? []).map((r: { payment_id: string }) => String(r.payment_id)),
  );

  let runningExpiresAt: string | null = currentExpiresAtIso;
  for (const invoice of approved) {
    const dedupeId = `sub_${String(invoice.payment.id)}`;
    if (already.has(dedupeId)) continue;

    const amount = invoice?.transaction_amount != null
      ? Number(invoice.transaction_amount)
      : Number(preapproval?.auto_recurring?.transaction_amount);
    const currency = String(
      invoice?.currency_id ?? preapproval?.auto_recurring?.currency_id ?? EXPECTED_CURRENCY,
    );
    if (!Number.isFinite(amount) || Math.abs(amount - EXPECTED_AMOUNT) > 0.01) continue;
    if (currency !== EXPECTED_CURRENCY) continue;

    const expiresAt = computeSubscriptionExpiresAt(preapproval, runningExpiresAt);
    const { error: rpcError } = await supabase.rpc("zoom_activate_subscription", {
      p_user_id: userId,
      p_payment_id: dedupeId,
      p_product_id: PRODUCT_ID,
      p_expires_at: expiresAt,
    });
    if (!rpcError) runningExpiresAt = expiresAt;
  }
}

function computeSubscriptionExpiresAt(
  preapproval: Record<string, any>,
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
      nextPay + GRACE_DAYS * 86400_000,
      now + 28 * 86400_000,
      validCurrentExp,
    );
  } else {
    candidate = Math.max(now, validCurrentExp) + 30 * 86400_000;
  }
  return new Date(candidate).toISOString();
}
