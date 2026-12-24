/// Configuração do Supabase para login e conferência de assinatura (WEB).
///
/// Nenhum dado financeiro do usuário é enviado ao Supabase: ele fica apenas no
/// IndexedDB do dispositivo. Aqui trafegam somente sessão de auth e status da
/// assinatura/trial de 7 dias.
class SupabaseConfig {
  static const String url = 'https://taifdvcoxxutjhylenqg.supabase.co';
  static const String anonKey =
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InRhaWZkdmNveHh1dGpoeWxlbnFnIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTc5Njk0MzcsImV4cCI6MjExMzU0NTQzN30.2Gd6C2sosY0K4fQlvxncWrw23Dyj_45VHk7k0ukGJ6A';

  static const String checkEntitlementFn =
      '$url/functions/v1/check-entitlement';
  static const String createPixPaymentFn =
      '$url/functions/v1/create-pix-payment';

  static const String productId = 'zoom_mensal';
  static const int monthlyPriceCents = 990; // R$ 9,90
  static const int trialDays = 7;
}
