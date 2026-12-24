# ZOOM Web MVP — Engineering Plan

**Repo:** `D:\dev\projects\ZOOM_WEB` | **HEAD:** e5082a9 | **Indexed:** 2026-12-22T21:27:52Z
**Analyzer:** gitnexus 1.6.12 (runner: `C:\Users\rodri\.local\gitnexus-cli\node_modules\gitnexus\dist\cli\index.js`)

---

## 1. Objective

Build a **Flutter Web MVP** for ZOOM that:
- Runs in browser (Chrome/Edge/Firefox/Safari)
- Keeps **all financial data local** on user's device (IndexedDB via `drift`/`sqlite3`)
- Uses **Supabase Auth** (email/senha + Google OAuth) for login + subscription status check
- **Pagamento apenas via PIX** (Mercado Pago), **assinatura mensal de R$ 9,90** (30 dias) — sem Stripe, sem Google Play Billing
- **Trial de 7 dias armazenado no Supabase** (server-side, não burlável)
- **Backup criptografado com PIN** (pointycastle/WASM) — mantido no web
- Disables/removes mobile-only features: push notifications, Google Play Billing, biometrics, native file picker, background services
- Preserves core functionality: transactions, accounts, categories, budgets, goals, reports, agenda, reminders (local), settings, backup/export (via browser download)

**Out of scope (v1):** real-time sync, multi-device, collaborative features, PWA install prompts, offline Service Worker.

---

## 2. Classification & Posture

| Category | Posture |
|----------|---------|
| Architecture change / migration | **Deep** — `depth:deep form:full freshness:strict impact_depth:3` |

**Budget:** ~45 tool calls | **Primary symbols:** 5 | **Related symbols:** 20

---

## 3. Acceptance Criteria

| ID | Criterion | Verification |
|----|-----------|--------------|
| AC1 | `flutter run -d chrome --release` loads app, shows dashboard with local data | Manual + integration test |
| AC2 | All CRUD operations (transactions, accounts, categories, budgets, goals, reminders, agenda) persist to IndexedDB | Unit + widget tests |
| AC3 | Auth flow: email/password + OAuth (Google) via Supabase; token stored securely | Manual + integration test |
| AC4 | Trial 7 dias: novo usuário → `trial_started_at` salvo no Supabase → `check-entitlement` retorna `unlocked=true` por 7 dias | Manual + unit test |
| AC5 | Paywall PIX (R$ 9,90/mês): usuário clica "Assinar" → Edge Function `create-pix-payment` → exibe QR code + copia e cola → pagamento → webhook atualiza `subscription_status='active'` + `subscription_expires_at = +30 dias` → app detecta via polling/`check-entitlement` → paywall some; após 30 dias bloqueia novamente | Manual + integration test |
| AC6 | Export backup → downloads `.json` file (criptografado se PIN); Import backup → restores from file picker | Manual + widget test |
| AC7 | PDF/CSV reports generate and download via browser | Manual |
| AC8 | No `dart:io`, `path_provider`, `in_app_purchase`, `local_auth`, `flutter_local_notifications` in web build | `flutter analyze` + grep |
| AC9 | All existing mobile/desktop tests pass; new web tests added | `flutter test` |

---

## 4. Current Architecture (Graph Summary)

### 4.1 Primary Symbols & Direct Dependents (d=1)

| Symbol | File | Direct Dependents (callers/importers) |
|--------|------|----------------------------------------|
| `LocalDatabase` | `lib/data/storage/local_database.dart` | `main.dart`, `finance_controller.dart`, `agenda_controller.dart`, `reminder_controller.dart`, `settings_controller.dart`, `entitlement_service.dart`, `backup_service.dart`, 6 test files |
| `NotificationService` | `lib/services/notification_service.dart` | `main.dart`, `overdue_reminder_service.dart`, `reminders_screen.dart`, `settings_screen.dart`, `onboarding_screen.dart` |
| `EntitlementService` | `lib/services/entitlement_service.dart` | `main.dart`, `app.dart`, `onboarding_screen.dart`, `paywall_screen.dart`, `entitlement_test.dart` |
| `PurchaseGateway` (interface) | `lib/services/purchase_gateway.dart` | `EntitlementService` (DI), `PlayBillingGateway` (impl), `FakeGateway` (test) |
| `BackupService` | `lib/services/backup_service.dart` | `main.dart`, `settings_screen.dart` |
| `MediaService` | `lib/services/media_service.dart` | `main.dart`, `reminders_screen.dart`, `settings_screen.dart` |
| `SoundService` | `lib/services/sound_service.dart` | `main.dart`, `transaction_editor_screen.dart`, `reminders_screen.dart`, `settings_screen.dart` |
| `GradientBackground` | `lib/widgets/gradient_background.dart` | `app_scaffold.dart` |

### 4.2 Platform-Blocked APIs (require abstraction)

| Service | Blocking Imports | Web Alternative |
|---------|------------------|-----------------|
| `LocalDatabase` | `dart:io`, `path_provider`, `File` | `drift` + `sqlite3` (WASM) → IndexedDB |
| `NotificationService` | `flutter_local_notifications`, `Platform.isAndroid/iOS/macOS` | Web Notifications API (`Notification` + `ServiceWorkerRegistration.showNotification`) or stub |
| `PurchaseGateway` / `PlayBillingGateway` | `in_app_purchase` | **Remove on web** → `NullPurchaseGateway` (always `supported=false`) |
| `EntitlementService` | depends on `PurchaseGateway` | New `SupabaseEntitlementChecker` (HTTP call to edge function) |
| `BackupService` | `path_provider`, `file_picker`, `File`, `share_plus` | File System Access API / blob download + `<input type="file">` |
| `MediaService` | `path_provider`, `File`, `image_picker`/`file_picker` | `image_picker_web` / `file_picker_web` + return `Uint8List`/blob URL |
| `SoundService` | `dart:io`, `DeviceFileSource` | `audioplayers` with `UrlSource`/`AssetSource` only |
| `GradientBackground` | `dart:io`, `Image.file(File)` | `Image.memory` / `Image.network` / `Image.asset` |
| `PdfReportService` / CSV export | `path_provider`, `File` | Generate `Uint8List` → blob download |

---

## 5. Proposed Changes

### 5.1 New Abstraction Layer (Platform-Agnostic Interfaces)

| Interface | File | Methods | Mobile Impl | Web Impl |
|-----------|------|---------|-------------|----------|
| `StorageService` | `lib/core/storage/storage_service.dart` | `open()`, `getList(key)`, `getMap(key)`, `setList(key, value)`, `setMap(key, value)`, `replaceAll(data)`, `snapshot()`, `flush()` | `LocalDatabaseMobile` (wraps existing `LocalDatabase`) | `LocalDatabaseWeb` (uses `drift` + `sqlite3` WASM → IndexedDB) |
| `NotificationService` | `lib/core/notifications/notification_service.dart` | `init()`, `requestPermissions()`, `scheduleReminder(...)`, `scheduleAll(...)`, `scheduleOverdueReminder(...)`, `cancelAllAlarms()`, `showNow(...)`, `supported` getter | `NotificationServiceMobile` (wraps existing) | `NotificationServiceWeb` (Web Notifications API or no-op stub) |
| `PurchaseGateway` | `lib/services/purchase_gateway.dart` (existing) | `supported`, `updates`, `initialize()`, `isAvailable()`, `loadProducts(...)`, `buy(...)`, `restore()`, `complete(...)`, `dispose()` | `PlayBillingGateway` (existing) | `NullPurchaseGateway` (all no-ops, `supported=false`) |
| `EntitlementChecker` | `lib/core/entitlement/entitlement_checker.dart` | `initialize()`, `checkEntitlement()`, `isUnlocked`, `showPaywall`, `startTrial()`, `buy()`, `restore()` | `PlayBillingEntitlementChecker` (wraps `EntitlementService` + `PlayBillingGateway`) | `SupabaseEntitlementChecker` (calls Supabase Edge Function + Mercado Pago PIX) |
| `FileService` | `lib/core/files/file_service.dart` | `pickImage(fromCamera)`, `pickSound()`, `writeBackup(payload, pin?)`, `readBackup()`, `shareBackup(...)`, `deleteFile(path)` | `FileServiceMobile` (wraps `MediaService` + `BackupService`) | `FileServiceWeb` (File System Access API / blob download / `<input type="file">`) |
| `AudioService` | `lib/core/audio/audio_service.dart` | `playTap(...)`, `playAsset(path)`, `playUrl(url)`, `dispose()` | `AudioServiceMobile` (wraps `SoundService`) | `AudioServiceWeb` (uses `audioplayers` with `UrlSource`/`AssetSource`) |

### 5.2 DI Configuration (main.dart)

```dart
// main.dart — platform-specific wiring
final storage = kIsWeb ? LocalDatabaseWeb() : await LocalDatabase.open();
final notifications = kIsWeb ? NotificationServiceWeb() : NotificationServiceMobile();
final purchaseGateway = kIsWeb ? NullPurchaseGateway() : PlayBillingGateway();
final entitlement = kIsWeb 
    ? SupabaseEntitlementChecker(storage, settings) 
    : PlayBillingEntitlementChecker(storage, settings, purchaseGateway);
final files = kIsWeb ? FileServiceWeb() : FileServiceMobile(storage);
final audio = kIsWeb ? AudioServiceWeb() : AudioServiceMobile();
```

### 5.3 Files to Create

| Path | Purpose |
|------|---------|
| `lib/core/storage/storage_service.dart` | Abstract interface |
| `lib/core/storage/local_database_mobile.dart` | Wrapper for existing `LocalDatabase` |
| `lib/core/storage/local_database_web.dart` | Drift + sqlite3 WASM implementation |
| `lib/core/notifications/notification_service.dart` | Abstract interface |
| `lib/core/notifications/notification_service_mobile.dart` | Wrapper for existing `NotificationService` |
| `lib/core/notifications/notification_service_web.dart` | Web Notifications API impl |
| `lib/core/entitlement/entitlement_checker.dart` | Abstract interface |
| `lib/core/entitlement/play_billing_entitlement_checker.dart` | Mobile impl |
| `lib/core/entitlement/supabase_entitlement_checker.dart` | Web impl (HTTP to Supabase) |
| `lib/core/files/file_service.dart` | Abstract interface |
| `lib/core/files/file_service_mobile.dart` | Wrapper for `MediaService` + `BackupService` |
| `lib/core/files/file_service_web.dart` | Web impl (File System Access API) |
| `lib/core/audio/audio_service.dart` | Abstract interface |
| `lib/core/audio/audio_service_mobile.dart` | Wrapper for `SoundService` |
| `lib/core/audio/audio_service_web.dart` | Web impl |
| `lib/main_web.dart` | Web entry point (or conditional in `main.dart`) |
| `web/index.html` | Generated by `flutter create --platforms=web` |

### 5.4 Files to Modify

| File | Changes |
|------|---------|
| `pubspec.yaml` | Add `drift`, `drift_dev`, `sqlite3`, `sqlite3_flutter_libs`, `web` platform deps; remove `in_app_purchase`, `local_auth`, `flutter_local_notifications` from web via `dependency_overrides` or platform-specific deps |
| `lib/main.dart` | Switch DI to `kIsWeb` branches; init Supabase client |
| `lib/app.dart` | Use `EntitlementChecker` interface instead of concrete `EntitlementService` |
| `lib/services/entitlement_service.dart` | Keep for mobile; mark `@Deprecated('Use EntitlementChecker')` |
| `lib/services/notification_service.dart` | Keep for mobile; mark `@Deprecated` |
| `lib/services/backup_service.dart` | Keep for mobile; mark `@Deprecated` |
| `lib/services/media_service.dart` | Keep for mobile; mark `@Deprecated` |
| `lib/services/sound_service.dart` | Keep for mobile; mark `@Deprecated` |
| `lib/widgets/gradient_background.dart` | Use `kIsWeb` branch for image loading |
| `lib/screens/settings/settings_screen.dart` | Inject `FileService`, `AudioService`, `NotificationService` interfaces |
| `lib/screens/reminders/reminders_screen.dart` | Same |
| `lib/screens/transactions/transaction_editor_screen.dart` | Same |
| `lib/screens/onboarding/onboarding_screen.dart` | Use `EntitlementChecker` |
| `lib/screens/paywall/paywall_screen.dart` | Use `EntitlementChecker` |
| `lib/state/*.dart` (controllers) | Inject `StorageService` instead of `LocalDatabase` |
| `test/*.dart` | Update mocks to use interfaces |

### 5.5 Files to Remove (Web Build Only — via `// ignore: deprecated_member_use` or build config)

| File | Reason |
|------|--------|
| `lib/services/purchase_gateway.dart` (PlayBillingGateway) | Not used on web; `NullPurchaseGateway` replaces |
| `lib/services/entitlement_service.dart` | Replaced by `EntitlementChecker` interface |
| `lib/services/notification_service.dart` | Replaced by `NotificationService` interface |
| `lib/services/backup_service.dart` | Replaced by `FileService` |
| `lib/services/media_service.dart` | Replaced by `FileService` |
| `lib/services/sound_service.dart` | Replaced by `AudioService` |
| `lib/services/overdue_reminder_service.dart` | Mobile-only background scheduling; web uses local reminders only |
| `lib/services/pdf_report_service.dart` | Refactor to return `Uint8List` for web download |

---

## 6. Implementation Sequence

| Step | Task | Depends On | Est. Effort |
|------|------|------------|-------------|
| 1 | `flutter create --platforms=web .` → generates `web/` | — | 5 min |
| 2 | Add `drift`, `sqlite3`, `sqlite3_flutter_libs`, `supabase_flutter`, `http`, `mercadopago_sdk` to `pubspec.yaml` | 1 | 15 min |
| 3 | Create `StorageService` interface + `LocalDatabaseMobile` wrapper | — | 30 min |
| 4 | Implement `LocalDatabaseWeb` with Drift + IndexedDB | 2, 3 | 2–3 hrs |
| 5 | Create `NotificationService` interface + mobile/web impls | — | 1–2 hrs |
| 6 | Create `EntitlementChecker` interface + `PlayBillingEntitlementChecker` (mobile) + `SupabaseEntitlementChecker` (web) | 3 | 2–3 hrs |
| 7 | Create `FileService` interface + mobile/web impls | 3 | 2 hrs |
| 8 | Create `AudioService` interface + mobile/web impls | — | 1 hr |
| 9 | Refactor `main.dart` → platform-specific DI + init Supabase client | 3–8 | 1 hr |
| 10 | Refactor `app.dart`, controllers, screens to use interfaces | 9 | 2–3 hrs |
| 11 | Refactor `GradientBackground` for web image loading | — | 30 min |
| 12 | Refactor `PdfReportService` / CSV export → return bytes for download | — | 1 hr |
| 13 | **Supabase Setup**: projeto, `profiles` table, 3 Edge Functions (`check-entitlement`, `create-pix-payment`, `mercadopago-webhook`), Mercado Pago credentials | 6 | 2 hrs |
| 14 | **Paywall Web**: `PaywallScreen` → chama `create-pix-payment` → exibe QR code PIX + copia e cola → polling de status via `check-entitlement` | 6, 13 | 2 hrs |
| 15 | Write web-specific tests (storage, auth, entitlement, PIX payment flow, file download) | 3–8 | 2 hrs |
| 16 | Run `flutter analyze`, `flutter test`, `flutter run -d chrome --release` | 1–15 | 1 hr |
| 17 | Fix issues, iterate | 16 | — |

**Total estimated effort:** ~18–22 hours

---

## 7. Risks & Mitigations

| Risk | Likelihood | Impact | Mitigation |
|------|------------|--------|------------|
| Drift + sqlite3 WASM performance on large datasets | Medium | High | Test with 10k+ transactions; use `drift` batch inserts; consider `idb` directly if needed |
| Web Notifications API requires HTTPS + user gesture | High | Medium | Only request permission on user action (settings screen); fallback to in-app toast |
| Supabase Edge Function cold start latency | Low | Low | Keep function warm; cache entitlement result for session |
| File System Access API not supported in Safari/Firefox | Medium | Medium | Fallback to blob download + `<input type="file">` for import |
| `flutter_local_notifications` web plugin incomplete | High | High | Use stub on web; document limitation |
| Existing tests break due to DI changes | High | High | Update mocks in `setUpAll`; use `Mockito`/`mocktail` for interfaces |
| Bundle size increase from Drift/WASM | Medium | Medium | Enable tree-shaking; `--wasm` compile; measure with `flutter build web --analyze-size` |
| **Mercado Pago PIX webhook falha / não dispara** | Medium | High | Idempotency key no pagamento; polling de fallback no app (cada 10s por 5min); logs no Supabase |
| **PIX expira antes do usuário pagar** (30min default) | Medium | Medium | `date_of_expiration` configurável; app mostra contador regressivo; botão "Gerar novo PIX" |
| **Usuário paga mas webhook não processa** | Low | High | Reconciliação manual via painel Mercado Pago; botão "Já paguei" no app força `check-entitlement` |
| **Mercado Pago SDK não tem suporte web oficial** | Medium | Medium | Usar `http` package direto nas Edge Functions; app web chama apenas Edge Functions (não SDK direto) |

---

## 8. Decisões Confirmadas (Open Questions → Resolved)

| # | Decisão | Implementação |
|---|---------|---------------|
| 1 | **Supabase** (não Firebase) | `SupabaseEntitlementChecker` + Edge Functions |
| 2 | **Trial 7 dias no Supabase** (server-side) | `profiles.trial_started_at` + Edge Function `check-entitlement` |
| 3 | **Assinatura mensal R$ 9,90, apenas PIX** via **Mercado Pago** | Edge Functions: `create-pix-payment` (990 centavos) + `mercadopago-webhook` (`subscription_expires_at = +30 dias`) |
| 4 | **Paywall Web**: `PaywallScreen` abre PIX (QR code + copia e cola) | Mostra QR code base64 + botão "Copiar código PIX" + polling de status |
| 5 | **Backup criptografado (PIN)** mantido | `BackupCrypto` (pointycastle) funciona no web via WASM |
| 6 | **PWA/Service Worker** → v2 | MVP online-only |

---

## 9. Definition of Done

- [ ] `flutter run -d chrome --release` loads without errors
- [ ] All 27 existing tests pass (`flutter test`)
- [ ] New web tests cover: storage CRUD, auth flow, entitlement check, **PIX payment flow**, backup export/import, report download
- [ ] `flutter analyze` → 0 errors, 0 new warnings
- [ ] Manual smoke test: 
  - create transaction → refresh → data persists
  - login (email/senha + Google) → trial 7 dias ativo → `check-entitlement` retorna `unlocked=true`
  - após 7 dias (ou alterar `trial_started_at` no Supabase) → paywall aparece
  - paywall: clica "Comprar versão vitalícia" → gera PIX (QR code + copia e cola) → paga no app do banco → webhook processa → app detecta via polling → paywall some → app desbloqueado
  - export backup (com PIN) → file downloads → import backup → data restored
  - PDF/CSV reports → download via browser
- [ ] No `dart:io`, `path_provider`, `in_app_purchase`, `local_auth`, `flutter_local_notifications` imports in web-compiled code (verify with `grep -r "dart:io" lib/ --include="*.dart" | grep -v "_mobile.dart"`)
- [ ] Bundle size < 10 MB gzipped (WASM + drift)
- [ ] **Mercado Pago webhook** configurado e testado (pagamento aprovado → `subscription_status='active'` no Supabase)

---

## 10. Supabase + Mercado Pago Setup Guide (for user)

### 1. Supabase (Auth + Database + Edge Functions)

1. **Create project** at https://supabase.com/dashboard
2. **Enable Auth providers**: Email/Password + Google OAuth
   - Auth → Providers → Enable Email, Google
   - Add redirect URLs: `http://localhost:PORT` (dev), `https://seu-dominio.com` (prod)
3. **Create `profiles` table** (extends auth.users):
   ```sql
   create table profiles (
     id uuid references auth.users primary key,
     email text,
     trial_started_at timestamptz,
     subscription_status text default 'trial', -- 'trial', 'active', 'canceled', 'expired'
     product_id text, -- 'zoom_lifetime'
     purchase_token text, -- Mercado Pago payment_id
     mercadopago_customer_id text,
     updated_at timestamptz default now()
   );
   alter table profiles enable row level security;
   create policy "Users can read own profile" on profiles for select using (auth.uid() = id);
   create policy "Users can update own profile" on profiles for update using (auth.uid() = id);
   ```
4. **Create Edge Function** `check-entitlement`:
   - Functions → New Function → `check-entitlement`
   - Code (Deno):
     ```typescript
     import { serve } from "https://deno.land/std@0.168.0/http/server.ts"
     import { createClient } from "https://esm.sh/@supabase/supabase-js@2"

     const supabase = createClient(
       Deno.env.get("SUPABASE_URL")!,
       Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!
     )

     serve(async (req) => {
       const { user_id, product_id } = await req.json()
       const { data: profile } = await supabase
         .from('profiles')
         .select('trial_started_at, subscription_status, product_id, purchase_token')
         .eq('id', user_id)
         .single()

       const now = new Date()
       const trialDays = 7
       let unlocked = false
       let trialEndsAt: string | null = null

       if (profile) {
         if (profile.subscription_status === 'active' && profile.product_id === product_id) {
           unlocked = true
         } else if (profile.trial_started_at) {
           const trialStart = new Date(profile.trial_started_at)
           trialEndsAt = new Date(trialStart.getTime() + trialDays * 86400000).toISOString()
           unlocked = now < new Date(trialEndsAt)
         }
       }

       return new Response(JSON.stringify({ unlocked, trialEndsAt, subscriptionStatus: profile?.subscription_status }), {
         headers: { "Content-Type": "application/json" }
       })
     })
     ```
   - Deploy → copy Function URL
5. **Create Edge Function** `create-pix-payment` (Mercado Pago):
   - Functions → New Function → `create-pix-payment`
   - Code (Deno):
     ```typescript
     import { serve } from "https://deno.land/std@0.168.0/http/server.ts"
     import { createClient } from "https://esm.sh/@supabase/supabase-js@2"

     const supabase = createClient(
       Deno.env.get("SUPABASE_URL")!,
       Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!
     )
     const MERCADO_PAGO_ACCESS_TOKEN = Deno.env.get("MERCADO_PAGO_ACCESS_TOKEN")!

     serve(async (req) => {
       const { user_id, product_id, payer_email } = await req.json()
       
       // Criar pagamento PIX no Mercado Pago
       const mpResponse = await fetch("https://api.mercadopago.com/v1/payments", {
         method: "POST",
         headers: {
           "Authorization": `Bearer ${MERCADO_PAGO_ACCESS_TOKEN}`,
           "Content-Type": "application/json",
           "X-Idempotency-Key": `${user_id}-${Date.now()}`
         },
         body: JSON.stringify({
           transaction_amount: 2990, // R$ 29,90 em centavos (ajuste conforme preço)
           description: "ZOOM - Versão Vitalícia",
           payment_method_id: "pix",
           payer: { email: payer_email },
           external_reference: user_id,
           notification_url: `${Deno.env.get("SUPABASE_URL")}/functions/v1/mercadopago-webhook`
         })
       })
       
       const payment = await mpResponse.json()
       
       // Salvar payment_id no profile
       await supabase
         .from('profiles')
         .update({ purchase_token: payment.id.toString() })
         .eq('id', user_id)

       return new Response(JSON.stringify({
         pix_copia_e_cola: payment.point_of_interaction.transaction_data.qr_code,
         qr_code_base64: payment.point_of_interaction.transaction_data.qr_code_base64,
         payment_id: payment.id,
         expires_at: payment.date_of_expiration
       }), {
         headers: { "Content-Type": "application/json" }
       })
     })
     ```
   - Deploy → copy Function URL
6. **Create Edge Function** `mercadopago-webhook` (confirma pagamento):
   - Functions → New Function → `mercadopago-webhook`
   - Code (Deno):
     ```typescript
     import { serve } from "https://deno.land/std@0.168.0/http/server.ts"
     import { createClient } from "https://esm.sh/@supabase/supabase-js@2"

     const supabase = createClient(
       Deno.env.get("SUPABASE_URL")!,
       Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!
     )

     serve(async (req) => {
       const { data, type } = await req.json()
       
       if (type === "payment" && data.id) {
         // Buscar detalhes do pagamento
         const mpResponse = await fetch(`https://api.mercadopago.com/v1/payments/${data.id}`, {
           headers: { "Authorization": `Bearer ${Deno.env.get("MERCADO_PAGO_ACCESS_TOKEN")}` }
         })
         const payment = await mpResponse.json()
         
         if (payment.status === "approved" && payment.external_reference) {
           const userId = payment.external_reference
           await supabase
             .from('profiles')
             .update({ 
               subscription_status: 'active',
               product_id: 'zoom_lifetime',
               purchase_token: payment.id.toString(),
               updated_at: new Date().toISOString()
             })
             .eq('id', userId)
         }
       }
       
       return new Response("OK", { status: 200 })
     })
     ```
   - Deploy → copy Function URL
   - Configure webhook no Mercado Pago: `https://SEU_PROJETO.supabase.co/functions/v1/mercadopago-webhook`
7. **Get credentials** for Flutter:
   - Settings → API → `Project URL` + `anon public` key
   - Add to `lib/core/config/supabase_config.dart`:
     ```dart
     const supabaseUrl = 'https://YOUR_PROJECT.supabase.co';
     const supabaseAnonKey = 'YOUR_ANON_KEY';
     const entitlementFunctionUrl = 'https://YOUR_PROJECT.supabase.co/functions/v1/check-entitlement';
     const createPixPaymentUrl = 'https://YOUR_PROJECT.supabase.co/functions/v1/create-pix-payment';
     ```
8. **Mercado Pago Setup**:
   - Conta em https://www.mercadopago.com.br/developers
   - Credenciais → Access Token (produção)
   - Adicionar `MERCADO_PAGO_ACCESS_TOKEN` nas variáveis de ambiente do Supabase (Settings → Edge Functions → Environment Variables)
   - Configurar webhook: `https://SEU_PROJETO.supabase.co/functions/v1/mercadopago-webhook`
9. **Google OAuth** (recomendado):
   - Google Cloud Console → APIs & Services → Credentials → OAuth 2.0 Client ID
   - Authorized redirect: `https://YOUR_PROJECT.supabase.co/auth/v1/callback`
   - Add Client ID/Secret to Supabase Auth → Providers → Google

---

## 11. Implementation Context Pack

```json
{
  "primary_symbols": [
    "Class:lib/data/storage/local_database.dart:LocalDatabase",
    "Class:lib/services/notification_service.dart:NotificationService",
    "Class:lib/services/entitlement_service.dart:EntitlementService",
    "Class:lib/services/purchase_gateway.dart:PurchaseGateway",
    "Class:lib/services/backup_service.dart:BackupService",
    "Class:lib/services/media_service.dart:MediaService",
    "Class:lib/services/sound_service.dart:SoundService",
    "Class:lib/widgets/gradient_background.dart:GradientBackground"
  ],
  "direct_dependents": {
    "LocalDatabase": 13,
    "NotificationService": 5,
    "EntitlementService": 5,
    "PurchaseGateway": 2,
    "BackupService": 2,
    "MediaService": 3,
    "SoundService": 4,
    "GradientBackground": 1
  },
  "platform_blocked_imports": [
    "dart:io",
    "package:path_provider/path_provider.dart",
    "package:in_app_purchase/in_app_purchase.dart",
    "package:local_auth/local_auth.dart",
    "package:flutter_local_notifications/flutter_local_notifications.dart"
  ],
  "web_ready_packages": [
    "provider", "intl", "uuid", "fl_chart", "pdf", "pointycastle",
    "image_picker", "file_picker", "share_plus", "audioplayers",
    "flutter_timezone", "timezone", "flutter_colorpicker"
  ],
  "new_dependencies": [
    "drift", "drift_dev", "sqlite3", "sqlite3_flutter_libs", "supabase_flutter", "http", "mercadopago_sdk"
  ],
  "evidence_provenance": {
    "indexed_commit": "e5082a9",
    "analyzer_runner": "gitnexus 1.6.12 (dist sha256:e2c96d62b26a1898e536457377f7b73c539b080c7e8c316869ffc6a790003eb4)",
    "cited_paths": [
      "lib/data/storage/local_database.dart",
      "lib/services/notification_service.dart",
      "lib/services/entitlement_service.dart",
      "lib/services/purchase_gateway.dart",
      "lib/services/backup_service.dart",
      "lib/services/media_service.dart",
      "lib/services/sound_service.dart",
      "lib/widgets/gradient_background.dart",
      "lib/main.dart",
      "lib/app.dart",
      "pubspec.yaml"
    ]
  }
}
```

---

## 12. Deferred Follow-Ups (Not in MVP)

| Item | Reason |
|------|--------|
| PWA manifest + Service Worker for offline | v2 |
| Real-time sync (Supabase Realtime) | v2 |
| Multi-device data merge | v2 |
| Biometric auth on web (WebAuthn) | v2 |
| Stripe Billing Portal integration | v2 |
| Push notifications via Firebase Cloud Messaging / Supabase | v2 |
| Automated backup scheduling (cron) | v2 |
| Analytics / crash reporting (Sentry) | v2 |