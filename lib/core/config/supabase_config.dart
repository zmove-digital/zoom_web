/// Configuração do Supabase (fonte oficial de dados e autenticação).
///
/// Os dados financeiros do usuário ficam no Supabase (PostgreSQL) com RLS por
/// auth.uid(). Não usar service_role no app cliente.
///
/// Por padrão aponta para produção. Para testes locais contra staging, passe:
/// `--dart-define=SUPABASE_URL=...` e `--dart-define=SUPABASE_ANON_KEY=...`.
class SupabaseConfig {
  static const String url = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://taifdvcoxxutjhylenqg.supabase.co',
  );
  static const String anonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue:
        'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InRhaWZkdmNveHh1dGpoeWxlbnFnIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTc5Njk0MzcsImV4cCI6MjExMzU0NTQzN30.2Gd6C2sosY0K4fQlvxncWrw23Dyj_45VHk7k0ukGJ6A',
  );

  static const String checkEntitlementFn =
      '$url/functions/v1/check-entitlement';
  static const String createPixPaymentFn =
      '$url/functions/v1/create-pix-payment';
  static const String createSubscriptionFn =
      '$url/functions/v1/create-subscription';

  static const String productId = 'zoom_mensal';
  static const int monthlyPriceCents = 990; // R$ 9,90
  static const int trialDays = 7;
}
